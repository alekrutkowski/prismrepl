# Explicit launcher integration on a real Windows ConPTY. No network access.
[CmdletBinding()]
param([string] $Rterm = '', [int] $TimeoutSeconds = 45, [string] $LogPath = 'windows-launch-smoke.log')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-probe-cleanup.ps1')
$primaryFailure = $null
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    throw 'Windows ConPTY is required.'
}
$root = Split-Path -Parent $PSScriptRoot
$directory = Join-Path ([IO.Path]::GetTempPath()) ('prism-launch-' + [Guid]::NewGuid())
$session = $null
$esc = [char]27
$oldEnvironment = @{}
$settings = @{
    TERM = 'xterm-256color'; COLORTERM = 'truecolor'; NO_COLOR = $null
    R_PROFILE_USER = (Join-Path $root 'inst/launch/prismr.R')
    PRISMREPL_PREVIOUS_PROFILE = $null; R_DEFAULT_PACKAGES = $null; R_TESTS = $null
    PRISMREPL_CONFIG_FILE = (Join-Path $directory 'preferences.dcf')
    PRISMREPL_COMMANDS_FILE = (Join-Path $directory 'commands.rds')
}
function Plain([string] $text) {
    $text = [regex]::Replace($text, '\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)', '')
    return [regex]::Replace($text, '\x1b\[[0-?]*[ -/]*[@-~]', '')
}
function Wait-Text([string] $marker, [int] $After = 0, [switch] $Raw) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $text = $session.Snapshot()
        $text = $text.Substring([Math]::Min($After, $text.Length))
        if (-not $Raw) { $text = Plain $text }
        if ($text.Contains($marker)) { return }
        if (-not $Raw -and $marker.EndsWith('> ') -and $text.Contains($marker.TrimEnd())) { return }
        if ($session.HasExited) { break }
        Start-Sleep -Milliseconds 50
    }
    $state = if ($session.HasExited) { "exited with code $($session.ExitCode)" } else { 'still running' }
    throw "Missing '$marker' in launcher output (Rterm $state, captured $($session.Snapshot().Length) characters): $(Plain $session.Snapshot())"
}
function Send-Prism([string] $text) {
    $session.SendLiteral("$esc[200~" + $text + "$esc[201~")
    Start-Sleep -Milliseconds 100
    $session.SendKey(13, 13, 0)
}
try {
    New-Item -ItemType Directory -Path $directory | Out-Null
    . (Join-Path $PSScriptRoot 'windows-r-tools.ps1')
    $rTools = Get-PrismRTools $Rterm
    $rscript = $rTools.Rscript
    $Rterm = $rTools.Rterm
    Write-Host "Launcher probe Rterm: $Rterm"
    if (-not ('PrismRepl.Tests.ConptyHost' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'native/ConptyHost.cs')
    }
    Set-Content -LiteralPath (Join-Path $directory '.Rprofile') -Encoding ascii -Value @(
        'profile_probe <- 21L',
        '.First <- function() assign("first_probe", 100L, envir=globalenv())'
    )
    Push-Location $directory
    try {
        $fixture = Join-Path $directory 'fixture.R'
        Set-Content -LiteralPath $fixture -Encoding ascii -Value @(
            'restored_probe <- 22L',
            '.First <- function() assign("first_probe", 23L, envir=globalenv())',
            'save(restored_probe, .First, file=".RData")'
        )
        & $rscript --vanilla $fixture
        if ($LASTEXITCODE -ne 0) { throw 'Workspace fixture creation failed.' }
    } finally { Pop-Location }
    foreach ($name in $settings.Keys) {
        $oldEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        [Environment]::SetEnvironmentVariable($name, $settings[$name], 'Process')
    }
    foreach ($restore in @($true, $false)) {
        $arguments = '--quiet --no-save --no-environ --no-site-file'
        if (-not $restore) { $arguments += ' --no-restore' }
        $session = [PrismRepl.Tests.ConptyHost]::new($Rterm, $arguments, $directory, 120, 30)
        $session.StartNativeInput((Get-Process -Id $PID).Path, (Join-Path $PSScriptRoot 'native/windows-input-worker.ps1'))
        Wait-Text 'Prism launcher: type 0 and press Enter to start Prism.'
        Wait-Text '> '
        if ($session.Snapshot().Contains("$esc[?1049h")) {
            throw 'Prism launched before the ordinary top-level task.'
        }
        $offset = $session.Snapshot().Length
        $session.SendOrdinaryKey(48, 48, 0)
        $session.SendOrdinaryKey(13, 13, 0)
        Wait-Text '[1] r> ' $offset
        Start-Sleep -Milliseconds 150
        $offset = $session.Snapshot().Length
        Send-Prism 'cat(paste("LAUNCH", profile_probe, get0("restored_probe", ifnotfound=0L), first_probe, is.function(install.packages), is.function(lm), sep="_"), "\n")'
        $expected = if ($restore) { 'LAUNCH_21_22_23_TRUE_TRUE' } else { 'LAUNCH_21_0_100_TRUE_TRUE' }
        Wait-Text $expected $offset
        Wait-Text '[2] r> ' $offset
        Start-Sleep -Milliseconds 150
        $offset = $session.Snapshot().Length
        Send-Prism ':quit'
        Wait-Text "$esc[?1049l" $offset -Raw
        Start-Sleep -Milliseconds 150
        $session.SendOrdinaryLiteral('stopifnot(!"prismrepl-launch" %in% getTaskCallbackNames()); cat(paste0("BASE_RETURN_", profile_probe, "\n")); q("no")')
        $session.SendOrdinaryKey(13, 13, 0)
        Wait-Text 'BASE_RETURN_21' $offset
        if (-not $session.WaitForExit(10000) -or $session.ExitCode -ne 0) {
            throw 'The ordinary R session did not exit successfully.'
        }
        $session.FinishOutput()
        Write-Output "PASS: top-level Windows startup, restored=$restore, ordinary R return."
        [IO.File]::AppendAllText([IO.Path]::GetFullPath($LogPath), $session.Snapshot(), [Text.UTF8Encoding]::new($false))
        $session.Dispose()
        $session = $null
    }
} catch {
    $primaryFailure = $_
    throw
} finally {
    $cleanupFailure = $null
    try {
        if ($session) {
            try {
                [IO.File]::AppendAllText([IO.Path]::GetFullPath($LogPath), $session.Snapshot(), [Text.UTF8Encoding]::new($false))
            } finally { $session.Dispose() }
        }
    } catch { $cleanupFailure = $_ }
    finally {
        foreach ($name in $oldEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $oldEnvironment[$name], 'Process')
        }
        try { Remove-PrismProbeDirectory $directory }
        catch { if (-not $cleanupFailure) { $cleanupFailure = $_ } }
    }
    if ($cleanupFailure) {
        if ($primaryFailure) { Write-Warning "Additional launcher cleanup failure: $cleanupFailure" }
        else { throw $cleanupFailure }
    }
}
