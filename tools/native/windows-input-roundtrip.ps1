# A real native-record transport probe independent of R and Prism.
$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'ConsoleInput.cs')
[PrismRepl.Tests.ConsoleInput]::VerifyRoundTrip()
