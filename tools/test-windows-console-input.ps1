# Exercise the actual C# attachment retry loop with controlled API results and
# time. Requires PowerShell 7, but neither Windows, R nor native console calls.
$ErrorActionPreference = 'Stop'
try {
    if (-not ('PrismRepl.Tests.ConsoleInputAttachmentTests' -as [type])) {
        Add-Type -Path @(
            (Join-Path $PSScriptRoot 'native/ConsoleInput.cs'),
            (Join-Path $PSScriptRoot 'native/ConsoleInputAttachmentTests.cs')
        )
    }
    $passed = [PrismRepl.Tests.ConsoleInputAttachmentTests]::Run()
    foreach ($name in $passed) { Write-Output "PASS: $name" }
    Write-Output "PASS: $($passed.Count) native console attachment tests."
} catch {
    [Console]::Error.WriteLine("FAIL: $($_.Exception.Message)")
    throw
}
