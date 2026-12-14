# Shared completion assertion for the Windows test host. Process exit and
# output completion are separate events: ConPTY may still have a final frame
# to send after the child has exited. FinishOutput keeps the reader alive
# while closing ConPTY, then joins it before any final output is inspected.
# https://learn.microsoft.com/en-us/windows/console/creating-a-pseudoconsole-session
function Assert-PrismSessionExit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Session,
        [Parameter(Mandatory)] [ValidateNotNullOrEmpty()] [string] $Marker,
        [ValidateRange(0, 2147483647)] [int] $After = 0,
        [ValidateRange(1, 2147483647)] [int] $TimeoutMilliseconds = 10000
    )
    if (-not $Session.WaitForExit($TimeoutMilliseconds)) {
        throw "ConPTY child did not exit within $TimeoutMilliseconds milliseconds."
    }
    $Session.FinishOutput()
    $snapshot = $Session.Snapshot()
    $text = $snapshot.Substring([Math]::Min($After, $snapshot.Length))
    $text = [regex]::Replace($text, '\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)', '')
    $text = [regex]::Replace($text, '\x1b\[[0-?]*[ -/]*[@-~]', '')
    $text = [regex]::Replace($text, '\x1b[78]', '').Replace("`r", '')
    $tail = $text.Substring([Math]::Max(0, $text.Length - 10000))
    $exitCode = $Session.ExitCode
    if ($exitCode -ne 0) {
        throw "ConPTY child exited with code $exitCode after draining $($snapshot.Length) characters.`n$tail"
    }
    if (-not $text.Contains($Marker)) {
        throw "Exited ConPTY child missing '$Marker' after final output drain ($($snapshot.Length) characters).`n$tail"
    }
}
