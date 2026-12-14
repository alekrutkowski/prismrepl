# Dot-source in each Windows probe. A private binary snapshot avoids encoding
# and command-line length limits; the Python model replays the host's actual VT
# output rather than asking a second console client to read screen cells.
function Initialize-PrismScreen([int] $Rows, [int] $Columns, [string] $CapturePath) {
    $script:prismScreenPython = (Get-Command python.exe -CommandType Application -TotalCount 1 -ErrorAction Stop).Source
    $script:prismScreenRows = $Rows
    $script:prismScreenColumns = $Columns
    $script:prismScreenCapture = $CapturePath
    $script:prismScreenResize = @()
}
function Resize-PrismScreen([int] $Rows, [int] $Columns) {
    $script:prismScreenResize = @('--resize', $session.SnapshotBytes().Length, $Rows, $Columns)
    $session.Resize($Columns, $Rows)
}
function Get-PrismScreen {
    [IO.File]::WriteAllBytes($script:prismScreenCapture, $session.SnapshotBytes())
    $arguments = @((Join-Path $PSScriptRoot 'windows-screen-state.py'),
        $script:prismScreenCapture, $script:prismScreenRows, $script:prismScreenColumns) + $script:prismScreenResize
    $json = & $script:prismScreenPython @arguments
    if ($LASTEXITCODE -ne 0) { throw 'ConPTY VT screen replay failed.' }
    return ($json | ConvertFrom-Json)
}
function Wait-PrismDraft([string] $draft = '') {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $pattern = '^\s*\[\d+\] r>\s*' + [regex]::Escape($draft.TrimEnd()) + '\s*$'
    $row = ''
    while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        if ($session.HasExited) { break }
        $view = Get-PrismScreen
        $row = ($view.row -split '[\u2502|]', 2)[0]
        if ($view.complete -and $view.visible -and $row -match $pattern -and $session.NativeInputReady()) { return }
        Start-Sleep -Milliseconds 50
    }
    throw "Native editor did not reach draft '$draft'; last cursor row: $row"
}
function Wait-PrismOrdinaryPrompt {
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $row = ''
    while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        if ($session.HasExited) { break }
        $view = Get-PrismScreen
        $row = $view.row.Trim()
        # ConPTY may redraw the restored primary buffer rather than forward
        # the original DECSET/DECRST sequence. Test actual ordinary input and
        # the ordinary prompt, followed by a real R expression and exit.
        if ($view.complete -and $view.visible -and $row -eq '>' -and -not $session.NativeInputReady()) { return }
        Start-Sleep -Milliseconds 50
    }
    throw "Ordinary R prompt did not return; last cursor row: $row"
}
