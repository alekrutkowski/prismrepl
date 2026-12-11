# Exercise the installed package in a real Windows ConPTY session.
# Requires Windows 10 1809 or newer, PowerShell, R, and the matching Rtools.
# Production prismrepl does not require PowerShell, .NET, or this test probe.
[CmdletBinding()]
param(
    [string] $Rterm = "",
    [int] $TimeoutSeconds = 45,
    [string] $LogPath = "windows-console-smoke.log"
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-probe-cleanup.ps1')
$primaryFailure = $null
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    throw 'This integration test requires Windows and the ConPTY API.'
}
$packageRoot = Split-Path -Parent $PSScriptRoot
$nativeRoot = Join-Path $PSScriptRoot 'native'
$temporary = Join-Path ([IO.Path]::GetTempPath()) ('prismrepl-conpty-' + [Guid]::NewGuid())
$session = $null
$esc = [char]27
$oldEnvironment = @{}
foreach ($name in @('TERM', 'COLORTERM', 'NO_COLOR', 'PRISM_CONSOLE_PROBE')) {
    $oldEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}

function Get-PrismPlainText([string] $text) {
    $text = [regex]::Replace($text, '\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)', '')
    $text = [regex]::Replace($text, '\x1b\[[0-?]*[ -/]*[@-~]', '')
    $text = [regex]::Replace($text, '\x1b[78]', '')
    return $text.Replace("`r", '')
}

function Wait-PrismText([string] $marker, [int] $After = 0) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $snapshot = $session.Snapshot()
        $plain = Get-PrismPlainText $snapshot.Substring([Math]::Min($After, $snapshot.Length))
        if ($plain.Contains($marker)) { return }
        if ($marker.EndsWith('> ') -and $plain.Contains($marker.TrimEnd())) { return }
        if ($session.HasExited) { break }
        Start-Sleep -Milliseconds 50
    }
    $plain = Get-PrismPlainText $session.Snapshot()
    $tail = $plain.Substring([Math]::Max(0, $plain.Length - 10000))
    $state = if ($session.HasExited) { "exited with code $($session.ExitCode)" } else { 'still running' }
    throw "Missing console output '$marker' (Rterm $state, captured $($session.Snapshot().Length) characters).`n$tail"
}

# Read the actual cursor row from CONOUT$, with native input mode verified.
# ConPTY's differential output may omit unchanged prompt text; an old
# transcript marker alone cannot prove a new editor has opened.
function Wait-PrismDraft([string] $draft = '') {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $pattern = '^\s*\[\d+\] r>\s*' + [regex]::Escape($draft.TrimEnd()) + '\s*(?:[\u2502|].*)?$'
    $row = ''
    while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        if ($session.HasExited) { break }
        $row = $session.CurrentRow()
        if ($row -match $pattern) { return }
        Start-Sleep -Milliseconds 50
    }
    throw "Native editor did not reach draft '$draft'; last cursor row: $row"
}

function Send-PrismExpression([string] $code, [string] $Staged = '') {
    Wait-PrismDraft $Staged
    $session.SendLiteral("$esc[200~" + $code + "$esc[201~")
    Start-Sleep -Milliseconds 100
    $session.SendKey(13, 13, 0)
}

function Convert-PrismCursorColor([string] $value) {
    if ($value -match '^#[0-9a-fA-F]{6}$') { return $value.ToUpperInvariant() }
    if ($value -match '^rgb:([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})/([0-9a-fA-F]{1,4})$') {
        $channels = @($Matches[1], $Matches[2], $Matches[3])
        $rgb = foreach ($channel in $channels) {
            $maximum = [Math]::Pow(16, $channel.Length) - 1
            '{0:X2}' -f [int][Math]::Round(255 * [Convert]::ToInt32($channel, 16) / $maximum)
        }
        return '#' + ($rgb -join '')
    }
    return ''
}

function Wait-PrismCursorColor([string] $color, [int] $after = 0) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $raw = $session.Snapshot()
        if ($raw.Length -gt $after) {
            foreach ($match in [regex]::Matches($raw.Substring($after),
                     '\x1b\]12;([^\x07\x1b]*)(?:\x07|\x1b\\)')) {
                if ((Convert-PrismCursorColor $match.Groups[1].Value) -eq $color) { return }
            }
        }
        if ($session.HasExited) { break }
        Start-Sleep -Milliseconds 50
    }
    throw "Cursor color $color did not reach the ConPTY output stream."
}

try {
    New-Item -ItemType Directory -Path $temporary | Out-Null
    . (Join-Path $PSScriptRoot 'windows-r-tools.ps1')
    $rTools = Get-PrismRTools $Rterm
    $Rterm = $rTools.Rterm
    $rExecutable = $rTools.R
    Write-Host "Console probe Rterm: $Rterm"
    # The probe deliberately starts from VT disabled and an OEM output page.
    # This makes the output-mode lifetime regression observable in CI.
    Copy-Item (Join-Path $nativeRoot 'windows-console-probe.c') $temporary
    Push-Location $temporary
    try {
        & $rExecutable CMD SHLIB --preclean -o prismprobe.dll windows-console-probe.c
        if ($LASTEXITCODE -ne 0) { throw 'The Windows console test probe did not compile.' }
    } finally { Pop-Location }
    if (-not ('PrismRepl.Tests.ConptyHost' -as [type])) {
        Add-Type -Path (Join-Path $nativeRoot 'ConptyHost.cs')
    }
    [Environment]::SetEnvironmentVariable('TERM', 'xterm-256color', 'Process')
    [Environment]::SetEnvironmentVariable('COLORTERM', 'truecolor', 'Process')
    [Environment]::SetEnvironmentVariable('NO_COLOR', $null, 'Process')
    [Environment]::SetEnvironmentVariable('PRISM_CONSOLE_PROBE',
        (Join-Path $temporary 'prismprobe.dll'), 'Process')
    $session = [PrismRepl.Tests.ConptyHost]::new($Rterm,
        '--vanilla --quiet', $packageRoot, 110, 34)
    $session.StartNativeInput((Get-Process -Id $PID).Path, (Join-Path $nativeRoot 'windows-input-worker.ps1'))
    Wait-PrismText '>'
    $bootstrap = (Join-Path $nativeRoot 'windows-console-session.R').Replace('\', '/')
    $quoted = ConvertTo-Json -InputObject $bootstrap -Compress
    $session.Send('source(' + $quoted + ");`r")
    Wait-PrismText 'NATIVE_PASTE_READY'
    $session.SendLiteral("$esc[200~first`nsecond " + [char]0x6f22 + [char]::ConvertFromUtf32(0x1f9ea) + "$esc[201~")
    $session.SendKey(74, 10, 8)
    $session.SendKey(13, 13, 0)
    Wait-PrismText 'NATIVE_PASTE_OK'
    Write-Host 'PASS: native ConPTY paste, Unicode and Ctrl+J/Enter records.'
    Wait-PrismText 'NATIVE_OUTPUT_GUARD_OK'
    Wait-PrismText ('NATIVE_FRAME_' + [char]0x6f22 + [char]0x5b57 + ' ' + [char]::ConvertFromUtf32(0x1f9ea))
    Wait-PrismText '[1] r> '
    Wait-PrismCursorColor '#FFFFFF'
    Wait-PrismText 'R RAM:'
    # The first command must open a paste-ready import draft even if the
    # desktop clipboard is busy. Inject bracketed paste, not clipboard data.
    $firstData = Join-Path $temporary '2026 first data.txt'
    $secondData = Join-Path $temporary 'second-file.txt'
    [IO.File]::WriteAllText($firstData, "first`n", [Text.ASCIIEncoding]::new())
    [IO.File]::WriteAllText($secondData, "second`n", [Text.ASCIIEncoding]::new())
    $importOffset = $session.Snapshot().Length
    Send-PrismExpression '/im'
    Wait-PrismText '[2] r> /import' $importOffset
    $paths = (ConvertTo-Json -InputObject ($firstData.Replace('\', '/')) -Compress) + "`n" +
        (ConvertTo-Json -InputObject ($secondData.Replace('\', '/')) -Compress)
    $importOffset = $session.Snapshot().Length
    Send-PrismExpression $paths -Staged "/import"
    Wait-PrismText '[3] r> ' $importOffset
    Send-PrismExpression 'stopifnot(identical(`2026 first data.txt`, "first"), identical(`second-file.txt`, "second")); cat(paste0("FIRST_", "IMPORT_OK\n"))'
    Wait-PrismText 'FIRST_IMPORT_OK'
    Write-Host 'PASS: first-command multiline import with literal filenames.'
    Wait-PrismText '[4] r> '
    Send-PrismExpression 'numbered_probe <- 1L'
    Wait-PrismText '[5] r> '
    Send-PrismExpression ':recall 4'
    Wait-PrismText '[6] r> numbered_probe <- 1L'
    $resumeOffset = $session.Snapshot().Length
    $session.SendKey(13, 13, 0)
    Wait-PrismText '[7] r> ' $resumeOffset

    # Verify a real multidimensional array view and its independent axes.
    $arrayOffset = $session.Snapshot().Length
    Send-PrismExpression 'cube_probe <- array(rep(c("plane_A1","plane_A2","plane_B1","plane_B2"),each=4L),c(2L,2L,2L,2L))'
    Wait-PrismText '[8] r> ' $arrayOffset
    $arrayOffset = $session.Snapshot().Length
    Send-PrismExpression ':view cube_probe'
    Wait-PrismText 'Slice: *d3 1/2' $arrayOffset
    Wait-PrismText 'plane_A1' $arrayOffset
    $arrayOffset = $session.Snapshot().Length
    $session.SendLiteral('.')
    Wait-PrismText 'Slice: *d3 2/2' $arrayOffset
    Wait-PrismText 'plane_A2' $arrayOffset
    $arrayOffset = $session.Snapshot().Length
    $session.SendLiteral('d.')
    Wait-PrismText 'Slice: *d4 2/2' $arrayOffset
    Wait-PrismText 'plane_B2' $arrayOffset
    $arrayOffset = $session.Snapshot().Length
    $session.SendLiteral('q')
    Wait-PrismText '[9] r> ' $arrayOffset
    Write-Host 'PASS: numbered recall and multidimensional array slices.'

    # A shell program receives the ordinary terminal and quoted paths stay
    # intact. Generated output differs from the typed command to avoid an echo
    # being mistaken for execution. The fixtures belong to this test only.
    $shellScript = Join-Path $temporary 'shell program.cmd'
    [IO.File]::WriteAllText($shellScript,
        "@echo off`r`necho SHELL_ARGS_%~1_%~2`r`nexit /b 0`r`n", [Text.ASCIIEncoding]::new())
    $shellOffset = $session.Snapshot().Length
    Send-PrismExpression (':sh "' + $shellScript + '" "one two" "three four"')
    Wait-PrismText 'SHELL_ARGS_one two_three four' $shellOffset
    Wait-PrismText 'Press Enter to return to Prism' $shellOffset
    $resumeOffset = $session.Snapshot().Length
    $session.SendOrdinaryKey(13, 13, 0)
    Wait-PrismDraft

    $shellOffset = $session.Snapshot().Length
    Send-PrismExpression ':shell exit /b 7'
    Wait-PrismText 'Shell exited with status 7.' $shellOffset
    Wait-PrismText 'Press Enter to return to Prism' $shellOffset
    $resumeOffset = $session.Snapshot().Length
    $session.SendOrdinaryKey(67, 3, 8)
    Wait-PrismDraft
    Send-PrismExpression 'stopifnot(identical(.Last.value,7L)); cat(paste0("SHELL_", "RECOVERED\n"))'
    Wait-PrismText 'SHELL_RECOVERED' $resumeOffset
    Write-Host 'PASS: shell arguments, status and recovery.'

    # Both theme changes use an empty input prompt at the same terminal size.
    # These assertions verify the real Rterm -> ConPTY output path; the R model
    # tests separately verify cursor geometry and contrast against the surface.
    $whiteOffset = $session.Snapshot().Length
    Send-PrismExpression ':theme white'
    Wait-PrismCursorColor '#000000' $whiteOffset
    $blackOffset = $session.Snapshot().Length
    Send-PrismExpression ':theme black'
    Wait-PrismCursorColor '#FFFFFF' $blackOffset

    Send-PrismExpression ':ai'
    Wait-PrismText 'AI provider (current:'
    $session.SendLiteral('/ChatGPT')
    $session.SendKey(13, 13, 0)
    Start-Sleep -Milliseconds 150
    $session.SendKey(13, 13, 0)
    Wait-PrismText 'AI provider: ChatGPT'
    Send-PrismExpression ':ai mistral'
    Wait-PrismText 'AI provider: Mistral'

    # Real submitted output, not a marker that already appears in the input.
    Send-PrismExpression 'cat(paste0("EVAL_", 6 * 7, "\n"))'
    Wait-PrismText 'EVAL_42'
    Send-PrismExpression 'warning("ConPTY warning"); message("ConPTY message")'
    Wait-PrismText '[WARNING]'
    Wait-PrismText '[MESSAGE]'
    Send-PrismExpression 'stop("ConPTY error")'
    Wait-PrismText '[ERROR]'
    Send-PrismExpression 'cat(paste0("RECOVERY_", 2 + 3, "\n"))'
    Wait-PrismText 'RECOVERY_5'

    # Both input identifiers and output contain non-ASCII characters.
    $objectName = 'caf' + [string][char]0xe9
    $objectValue = [string][char]0x6f22 + [string][char]0x5b57 + ' ' +
        [char]::ConvertFromUtf32(0x1f9ea)
    $unicodeCode = $objectName + ' <- "' + $objectValue + '"; cat(paste0("UNICODE_", ' +
        $objectName + ', "\n"))'
    Send-PrismExpression $unicodeCode
    Wait-PrismText ('UNICODE_' + $objectValue)

    # Enter inside bracketed paste cannot submit the buffer.
    Wait-PrismDraft
    $session.SendLiteral("$esc[200~cat(paste0(`"PASTE_`", 99, `"\n`"))`n$esc[201~")
    Start-Sleep -Milliseconds 250
    if ((Get-PrismPlainText $session.Snapshot()).Contains('PASTE_99')) {
        throw 'Bracketed paste executed before an explicit Enter.'
    }
    $session.SendKey(13, 13, 0)
    Wait-PrismText 'PASTE_99'

    # A complete expression followed by Ctrl+J stays in the multiline editor.
    Wait-PrismDraft
    $session.SendLiteral('cat(paste0("CTRLJ_", 40, "\n"))')
    $session.SendKey(74, 10, 8)
    Start-Sleep -Milliseconds 250
    if ((Get-PrismPlainText $session.Snapshot()).Contains('CTRLJ_40')) {
        throw 'Ctrl+J submitted the expression instead of inserting a newline.'
    }
    $session.SendLiteral('cat(paste0("CTRLJ_SECOND_", 2, "\n"))')
    $session.SendKey(13, 13, 0)
    Wait-PrismText 'CTRLJ_40'
    Wait-PrismText 'CTRLJ_SECOND_2'

    # Undo a deliberately invalid second paste and verify actual evaluation.
    Wait-PrismDraft
    $journalOffset = $session.Snapshot().Length
    $session.SendLiteral("$esc[200~" + 'cat(paste0("JOURNAL_", 6 * 7, "\n"))' + "$esc[201~")
    Start-Sleep -Milliseconds 100
    $session.SendLiteral("$esc[200~" + ' unexpected_token' + "$esc[201~")
    Start-Sleep -Milliseconds 100
    $session.SendKey(90, 26, 8)
    Start-Sleep -Milliseconds 100
    $session.SendKey(13, 13, 0)
    Wait-PrismText 'JOURNAL_42' $journalOffset
    # Redo a removed expression via the native Ctrl+Y key path.
    Wait-PrismDraft
    $journalOffset = $session.Snapshot().Length
    $session.SendLiteral("$esc[200~" + 'cat(paste0("REDO_", 21 * 2, "\n"))' + "$esc[201~")
    Start-Sleep -Milliseconds 100
    $session.SendKey(90, 26, 8)
    Start-Sleep -Milliseconds 100
    $session.SendKey(89, 25, 8)
    Start-Sleep -Milliseconds 100
    $session.SendKey(13, 13, 0)
    Wait-PrismText 'REDO_42' $journalOffset

    # Verify a long single logical line really reaches R, including its tail.
    Wait-PrismDraft
    $longOffset = $session.Snapshot().Length
    $longCode = 'cat(paste0("LONG_", nchar("' + ('a' * 12000) + 'TAIL"), "\n"))'
    $session.SendLiteral("$esc[200~" + $longCode + "$esc[201~")
    Start-Sleep -Milliseconds 250
    $session.SendKey(13, 13, 0)
    Wait-PrismText 'LONG_12004' $longOffset

    # Clear all logical lines with Alt+U, then type a fresh expression.
    Wait-PrismDraft
    $session.SendLiteral("$esc[200~" + "stop('must not run')`ninvalid(" + "$esc[201~")
    Start-Sleep -Milliseconds 100
    $session.SendKey(85, 117, 2)
    Start-Sleep -Milliseconds 100
    Send-PrismExpression 'cat(paste0("CLEAR_", 42, "\n"))'
    Wait-PrismText 'CLEAR_42'

    # Cancel an incomplete expression, then confirm the console remains usable.
    Wait-PrismDraft
    $session.SendLiteral("$esc[200~" + 'this_must_not_run(' + "$esc[201~")
    Wait-PrismDraft 'this_must_not_run('
    $session.SendKey(67, 3, 8)
    Wait-PrismDraft
    Send-PrismExpression 'cat(paste0("CANCEL_", 21 * 2, "\n"))'
    Wait-PrismText 'CANCEL_42'

    Send-PrismExpression 'prism_completion_object <- 17L; cat(paste0("READY_", "COMPLETION", "\n"))'
    Wait-PrismText 'READY_COMPLETION'
    Wait-PrismDraft
    $session.SendLiteral('cat(paste0("COMPLETION_", prism_completion_o')
    $session.SendKey(9, 9, 0)
    Start-Sleep -Milliseconds 100
    $session.SendLiteral(', "\n"))')
    $session.SendKey(13, 13, 0)
    Wait-PrismText 'COMPLETION_17'
    Wait-PrismDraft
    $session.SendLiteral('cat(paste0("PIPE_", 1:3')
    $session.SendKey(77, 109, 2)
    Start-Sleep -Milliseconds 100
    $session.SendLiteral(' sum(), "\n"))')
    $session.SendKey(13, 13, 0)
    Wait-PrismText 'PIPE_6'
    Write-Host 'PASS: evaluation, clipboard, Unicode, undo/redo, long input and completion.'

    $session.Resize(90, 32)
    Start-Sleep -Milliseconds 250
    $resizeOffset = $session.Snapshot().Length
    Send-PrismExpression 'cat(paste0("SIZE_", paste(prismrepl:::term_size(), collapse="x"), "\n"))'
    Wait-PrismText 'SIZE_90x32'
    $resized = $session.Snapshot().Substring($resizeOffset)
    foreach ($match in [regex]::Matches($resized, '\x1b\[(\d+);(\d+)H')) {
        if ([int]$match.Groups[1].Value -gt 32 -or [int]$match.Groups[2].Value -gt 90) {
            throw ('Cursor paint exceeded the resized viewport: ' + $match.Value)
        }
    }
    $raw = $session.Snapshot()
    if ($raw -notmatch '\x1b\[[0-9;]*38;2;') {
        throw 'No truecolor foreground sequence reached the ConPTY output stream.'
    }
    if (-not $raw.Contains("$esc[?1049h")) {
        throw 'The fullscreen console did not enter the alternate screen.'
    }
    Send-PrismExpression ':quit'
    Wait-PrismText 'WINDOWS_SESSION_RESTORE_OK'
    if (-not $session.WaitForExit(10000) -or $session.ExitCode -ne 0) {
        throw 'The R process did not exit successfully.'
    }
    $session.FinishOutput()
    $cursorControls = [regex]::Matches($session.Snapshot(),
        '\x1b\](12;[^\x07\x1b]*|112)(?:\x07|\x1b\\)')
    if (-not $cursorControls.Count -or $cursorControls[$cursorControls.Count - 1].Groups[1].Value -ne '112') {
        $observed = ($cursorControls | ForEach-Object { $_.Groups[1].Value }) -join ', '
        throw "Leaving the REPL did not forward the cursor-color reset through ConPTY. Observed OSC controls: $observed"
    }
    Write-Output 'PASS: Windows ConPTY process RAM, shell quoting/status/pause recovery, theme-aware cursor contrast and reset, buffered Unicode frames, mouse input, Ctrl+J, output lifetime, restoration, conditions, paste, completion, pipe, and resize.'
} catch {
    $primaryFailure = $_
    throw
} finally {
    $cleanupFailure = $null
    try {
        if ($session) {
            try {
                [IO.File]::WriteAllText([IO.Path]::GetFullPath($LogPath),
                    $session.Snapshot(), [Text.UTF8Encoding]::new($false))
            } finally { $session.Dispose() }
        }
    } catch { $cleanupFailure = $_ }
    finally {
        foreach ($name in $oldEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $oldEnvironment[$name], 'Process')
        }
        try { Remove-PrismProbeDirectory $temporary }
        catch { if (-not $cleanupFailure) { $cleanupFailure = $_ } }
    }
    if ($cleanupFailure) {
        if ($primaryFailure) { Write-Warning "Additional console cleanup failure: $cleanupFailure" }
        else { throw $cleanupFailure }
    }
}
