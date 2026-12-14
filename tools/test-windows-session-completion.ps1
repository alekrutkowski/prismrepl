# Deterministic completion tests. Requires PowerShell 7, but neither Windows,
# Pester, R nor the ConPTY API. The fake child can exit before its final output
# becomes visible, reproducing the ordering that caused the launcher failure.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-session-completion.ps1')

class PrismCompletionFixture {
    [bool] $WillExit = $true
    [uint32] $ExitCode = 0
    [string] $BeforeDrain = ''
    [string] $AfterDrain = ''
    [bool] $Drained = $false
    [bool] $FailDrain = $false
    [System.Collections.Generic.List[string]] $Trace = [System.Collections.Generic.List[string]]::new()

    [bool] WaitForExit([uint32] $milliseconds) {
        $this.Trace.Add("WaitForExit:$milliseconds")
        return $this.WillExit
    }
    [void] FinishOutput() {
        $this.Trace.Add('FinishOutput')
        if ($this.FailDrain) { throw 'fixture drain failure' }
        $this.Drained = $true
    }
    [string] Snapshot() {
        $this.Trace.Add('Snapshot')
        if ($this.Drained) { return $this.AfterDrain }
        return $this.BeforeDrain
    }
}

function New-CompletionFixture([string] $Before = '', [string] $After = '') {
    $fixture = [PrismCompletionFixture]::new()
    $fixture.BeforeDrain = $Before
    $fixture.AfterDrain = $After
    return $fixture
}

function Assert-CompletionTrace($Fixture, [string[]] $Expected) {
    $actual = $Fixture.Trace -join ', '
    $wanted = $Expected -join ', '
    if ($actual -cne $wanted) {
        throw "Expected call order '$wanted'; received '$actual'."
    }
}

function Assert-CompletionFailure([scriptblock] $Action, [string] $Pattern) {
    $failure = $null
    try { & $Action | Out-Null }
    catch { $failure = $_ }
    if ($null -eq $failure) { throw 'The completion assertion unexpectedly succeeded.' }
    if ($failure.Exception.Message -notmatch $Pattern) {
        throw "Wrong completion failure: $($failure.Exception.Message)"
    }
}

$script:passed = 0
function Invoke-CompletionCase([string] $Name, [scriptblock] $Action) {
    try { & $Action }
    catch { throw "${Name}: $($_.Exception.Message)" }
    $script:passed += 1
    Write-Output "PASS: $Name"
}

try {
    Invoke-CompletionCase 'final output arriving after process exit is accepted after drain' {
        $session = New-CompletionFixture -Before 'BASE_RETURN_' -After "BASE_RETURN_21`r`n"
        Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21'
        Assert-CompletionTrace $session @('WaitForExit:10000', 'FinishOutput', 'Snapshot')
        if (-not $session.Drained) { throw 'The final stream was not drained.' }
    }

    Invoke-CompletionCase 'an empty completed stream cannot pass' {
        $session = New-CompletionFixture
        Assert-CompletionFailure {
            Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21'
        } 'missing.*BASE_RETURN_21'
        Assert-CompletionTrace $session @('WaitForExit:10000', 'FinishOutput', 'Snapshot')
    }

    Invoke-CompletionCase 'a genuinely missing generated marker cannot pass' {
        $session = New-CompletionFixture -After "BASE_RETURN_20`r`n"
        Assert-CompletionFailure {
            Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21'
        } 'missing.*BASE_RETURN_21'
        Assert-CompletionTrace $session @('WaitForExit:10000', 'FinishOutput', 'Snapshot')
    }

    Invoke-CompletionCase 'nonzero exit fails even when the expected marker is present' {
        $session = New-CompletionFixture -After "BASE_RETURN_21`r`n"
        $session.ExitCode = 7
        Assert-CompletionFailure {
            Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21'
        } 'exited with code 7'
        Assert-CompletionTrace $session @('WaitForExit:10000', 'FinishOutput', 'Snapshot')
    }

    Invoke-CompletionCase 'process timeout does not drain or inspect a still-running child' {
        $session = New-CompletionFixture -Before 'BASE_RETURN_21' -After 'BASE_RETURN_21'
        $session.WillExit = $false
        Assert-CompletionFailure {
            Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21' -TimeoutMilliseconds 17
        } 'did not exit within 17 milliseconds'
        Assert-CompletionTrace $session @('WaitForExit:17')
        if ($session.Drained) { throw 'A still-running child was drained.' }
    }

    Invoke-CompletionCase 'drain failure prevents reading a possibly incomplete snapshot' {
        $session = New-CompletionFixture -Before 'BASE_RETURN_21' -After 'BASE_RETURN_21'
        $session.FailDrain = $true
        Assert-CompletionFailure {
            Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21'
        } 'fixture drain failure'
        Assert-CompletionTrace $session @('WaitForExit:10000', 'FinishOutput')
    }

    Invoke-CompletionCase 'a marker before the requested offset cannot satisfy completion' {
        $prefix = "BASE_RETURN_21 from an earlier command`r`n"
        $session = New-CompletionFixture -After ($prefix + "current command produced no marker`r`n")
        Assert-CompletionFailure {
            Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21' -After $prefix.Length
        } 'missing.*BASE_RETURN_21'
        Assert-CompletionTrace $session @('WaitForExit:10000', 'FinishOutput', 'Snapshot')
    }

    Invoke-CompletionCase 'a generated marker after the requested offset is accepted' {
        $prefix = "unrelated earlier output`r`n"
        $session = New-CompletionFixture -After ($prefix + "BASE_RETURN_21`r`n")
        Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21' -After $prefix.Length
        Assert-CompletionTrace $session @('WaitForExit:10000', 'FinishOutput', 'Snapshot')
    }

    Invoke-CompletionCase 'terminal controls and carriage returns do not hide generated output' {
        $esc = [string][char]27
        $decorated = $esc + ']0;fixture title' + [char]7 +
            $esc + '[32mBASE_' + $esc + '[0m' + $esc + '7RETURN_' + $esc + '8' +
            $esc + ']0;another title' + $esc + '\' + "2`r1`r`n"
        $session = New-CompletionFixture -After $decorated
        Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21'
        Assert-CompletionTrace $session @('WaitForExit:10000', 'FinishOutput', 'Snapshot')
    }

    Invoke-CompletionCase 'an echoed source expression is not evidence that R evaluated it' {
        $echo = '> cat(paste0("BASE_RETURN_", profile_probe, "\n")); q("no")'
        $session = New-CompletionFixture -After $echo
        Assert-CompletionFailure {
            Assert-PrismSessionExit -Session $session -Marker 'BASE_RETURN_21'
        } 'missing.*BASE_RETURN_21'
        Assert-CompletionTrace $session @('WaitForExit:10000', 'FinishOutput', 'Snapshot')
    }

    Write-Output "PASS: $script:passed session completion tests."
} catch {
    [Console]::Error.WriteLine("FAIL: $($_.Exception.Message)")
    # Throw so the workflows' aggregate probe runner records this failure.
    # An unhandled exception also gives standalone pwsh -File a failing exit.
    throw
}
