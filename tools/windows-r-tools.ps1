# Resolve every console-test executable from the Rscript selected by setup-r.
# A caller may explicitly choose an Rterm.exe for local testing.
$script:PrismWindowsToolsRoot = $PSScriptRoot
function Get-PrismRTools([string] $Rterm = '') {
    if ($Rterm) {
        $Rterm = (Resolve-Path -LiteralPath $Rterm -ErrorAction Stop).Path
        $query = Join-Path (Split-Path -Parent $Rterm) 'Rscript.exe'
        if (-not (Test-Path -LiteralPath $query -PathType Leaf)) {
            throw "Rscript.exe must accompany the requested Rterm.exe: $Rterm"
        }
    } else {
        $query = (Get-Command Rscript.exe -CommandType Application -TotalCount 1 -ErrorAction Stop).Source
    }
    $binOutput = & $query --vanilla (Join-Path $script:PrismWindowsToolsRoot 'windows-r-bin.R')
    if ($LASTEXITCODE -ne 0) { throw 'Could not query the active R installation.' }
    $bin = ($binOutput -join "`n").Trim()
    if (-not $bin -or -not (Test-Path -LiteralPath $bin -PathType Container)) {
        throw "Rscript returned an invalid R bin directory: $bin"
    }
    $tools = [pscustomobject]@{
        R = (Join-Path $bin 'R.exe')
        Rterm = (Join-Path $bin 'Rterm.exe')
        Rscript = (Join-Path $bin 'Rscript.exe')
    }
    foreach ($path in @($tools.R, $tools.Rterm, $tools.Rscript)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing R executable: $path" }
    }
    if ($Rterm -and (Resolve-Path -LiteralPath $tools.Rterm).Path -ne $Rterm) {
        throw "Requested Rterm.exe does not match the queried R installation: $Rterm"
    }
    return $tools
}
