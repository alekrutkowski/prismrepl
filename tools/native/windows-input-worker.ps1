# Private, test-only worker. Control messages travel on redirected pipes,
# not on the target pseudoconsole. Acknowledgment means records were queued.
param([Parameter(Mandatory=$true)][uint32] $TargetProcessId)
$ErrorActionPreference = 'Stop'
$reader = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.Encoding]::ASCII)
$writer = [IO.StreamWriter]::new([Console]::OpenStandardOutput(), [Text.Encoding]::ASCII)
$writer.AutoFlush = $true
try {
    Add-Type -Path (Join-Path $PSScriptRoot 'ConsoleInput.cs')
    $writer.WriteLine('READY')
    while ($null -ne ($line = $reader.ReadLine())) {
        try {
            if ($line.StartsWith('P ')) {
                $text = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($line.Substring(2)))
                [PrismRepl.Tests.ConsoleInput]::WriteLiteral($TargetProcessId, $text)
            } elseif ($line -match '^K ([0-9]+) ([0-9]+) ([0-9]+)$') {
                [PrismRepl.Tests.ConsoleInput]::WriteKey($TargetProcessId, [int]$Matches[1], [int]$Matches[2], [int]$Matches[3])
            } elseif ($line.StartsWith('L ')) {
                $text = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($line.Substring(2)))
                [PrismRepl.Tests.ConsoleInput]::WriteOrdinaryLiteral($TargetProcessId, $text)
            } elseif ($line -match '^O ([0-9]+) ([0-9]+) ([0-9]+)$') {
                [PrismRepl.Tests.ConsoleInput]::WriteOrdinaryKey($TargetProcessId, [int]$Matches[1], [int]$Matches[2], [int]$Matches[3])
            } elseif ($line -eq 'ROW') {
                $row = [PrismRepl.Tests.ConsoleInput]::CurrentRow($TargetProcessId)
                $writer.WriteLine('ROW ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($row)))
                continue
            } else { throw 'Invalid native-input request.' }
            $writer.WriteLine('OK')
        } catch {
            $writer.WriteLine('ERROR ' + $_.Exception.Message.Replace("`r", ' ').Replace("`n", ' '))
        }
    }
} catch {
    $writer.WriteLine('ERROR ' + $_.Exception.Message.Replace("`r", ' ').Replace("`n", ' '))
    exit 1
} finally { $reader.Dispose(); $writer.Dispose() }
