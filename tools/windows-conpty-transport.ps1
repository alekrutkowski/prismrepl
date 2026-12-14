# Independent two-way transport test, before exercising R or prismrepl.
# Run with redirected host streams (as in Actions) to detect stdio leakage.
[CmdletBinding()]
param([int] $TimeoutSeconds = 45)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-screen-state.ps1')
$screenFile = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'prism-screen-' + [Guid]::NewGuid() + '.bin')
if (-not ('PrismRepl.Tests.ConptyHost' -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot 'native/ConptyHost.cs')
}
# The raw VT pipe test below is deliberately separate from native-record
# injection. A second real console checks each delivered record, not merely
# the encoding of a private protocol.
$esc = [char]27
$powershell = (Get-Process -Id $PID).Path
$session = $null
function Wait-Transport([string] $marker) {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        $snapshot = $session.Snapshot()
        $plain = [regex]::Replace($snapshot, '\x1b\[[0-?]*[ -/]*[@-~]', '')
        if ($plain.Contains($marker)) { return }
        if ($session.HasExited) { break }
        Start-Sleep -Milliseconds 50
    }
    $state = if ($session.HasExited) { "exited with code $($session.ExitCode)" } else { 'still running' }
    throw "ConPTY transport missing '$marker' (child $state, captured $($session.Snapshot().Length) characters): $($session.Snapshot())"
}
try {
    $cmd = Join-Path $env:SystemRoot 'System32/cmd.exe'
    $session = [PrismRepl.Tests.ConptyHost]::new($cmd,
        '/d /q /k echo PRISM_TRANSPORT_READY', $PSScriptRoot, 100, 24)
    Wait-Transport 'PRISM_TRANSPORT_READY'
    # The expected expanded text is not present verbatim in the input echo.
    $session.Send('set "PRISM_TRANSPORT_VALUE=42"' + "`r")
    $session.Send('echo PRISM_TRANSPORT_%PRISM_TRANSPORT_VALUE%' + "`r")
    Wait-Transport 'PRISM_TRANSPORT_42'
    $session.Send('exit /b 0' + "`r")
    if (-not $session.WaitForExit(10000) -or $session.ExitCode -ne 0) {
        throw 'ConPTY transport child did not exit successfully.'
    }
    Write-Output 'PASS: ConPTY captures startup output, receives input, captures generated output and exits normally.'
    $session.Dispose()
    $session = $null
    $roundtrip = Join-Path $PSScriptRoot 'native/windows-input-roundtrip.ps1'
    $session = [PrismRepl.Tests.ConptyHost]::new($powershell,
        ('-NoLogo -NoProfile -NonInteractive -File "' + $roundtrip + '"'), $PSScriptRoot, 100, 24)
    $session.StartNativeInput($powershell, (Join-Path $PSScriptRoot 'native/windows-input-worker.ps1'))
    Wait-Transport 'NATIVE_RECORDS_READY'
    Initialize-PrismScreen 24 100 $screenFile
    Wait-PrismDraft
    $view = Get-PrismScreen
    if ($view.row.Trim() -ne '[42] r>') { throw "Native screen-row round trip failed: $($view.row)" }
    $session.SendLiteral("$esc[200~aa`n" + [char]0x6f22 + [char]::ConvertFromUtf32(0x1f9ea) + "$esc[201~")
    $session.SendKey(74, 10, 8)
    $session.SendKey(13, 13, 0)
    Wait-Transport 'NATIVE_RECORDS_OK'
    if (-not $session.WaitForExit(10000) -or $session.ExitCode -ne 0) {
        throw 'Native record round-trip child did not exit successfully.'
    }
    Write-Output 'PASS: real native records, repeated characters, LF, UTF-16, Ctrl+J and Enter.'
} finally {
    try { if ($session) { $session.Dispose() } }
    finally { [IO.File]::Delete($screenFile) }
}
