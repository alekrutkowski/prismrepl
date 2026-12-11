# Independent two-way transport test, before exercising R or prismrepl.
# Run with redirected host streams (as in Actions) to detect stdio leakage.
[CmdletBinding()]
param([int] $TimeoutSeconds = 15)
$ErrorActionPreference = 'Stop'
if (-not ('PrismRepl.Tests.ConptyHost' -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot 'native/ConptyHost.cs')
}
# Check the actual encoder independently of R and the console transport.
$esc = [char]27
$encoded = [PrismRepl.Tests.ConptyHost]::EncodeLiteral("aa`n" + [char]::ConvertFromUtf32(0x1f9ea))
$expected = "$esc[0;0;97;1;0;2_$esc[0;0;10;1;0;1_$esc[0;0;55358;1;0;1_$esc[0;0;56810;1;0;1_"
if ($encoded -cne $expected) { throw 'Win32 input encoding lost repeated characters, LF or UTF-16 units.' }
if ([PrismRepl.Tests.ConptyHost]::EncodeKey(74, 10, 8) -cne "$esc[74;0;10;1;8;1_" -or
    [PrismRepl.Tests.ConptyHost]::EncodeKey(13, 13, 0) -cne "$esc[13;0;13;1;0;1_") {
    throw 'Win32 input encoding lost Ctrl+J or Enter semantics.'
}
Write-Output 'PASS: native input record encoding.'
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
    throw "ConPTY transport missing '$marker' (cmd $state, captured $($session.Snapshot().Length) characters): $($session.Snapshot())"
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
} finally {
    if ($session) { $session.Dispose() }
}
