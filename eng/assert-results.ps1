<#
.SYNOPSIS
    Compares results.json of a leg with eng/expected.json, writes a verdict and a table to the step summary and
    exits 1 on any mismatch. A missing results.json (the app did not run or crashed) is a mismatch, never a pass.
#>
param(
    [Parameter(Mandatory)][ValidateSet('bug', 'control', 'fix')][string]$Leg,
    [Parameter(Mandatory)][string]$ResultsDirectory,
    [Parameter(Mandatory)][string]$Configuration
)

$ErrorActionPreference = 'Stop'
$expected = (Get-Content (Join-Path $PSScriptRoot 'expected.json') -Raw | ConvertFrom-Json).$Leg
$resultsPath = Join-Path $ResultsDirectory 'results.json'
if (Test-Path $resultsPath) { Write-Host "REPRO-RESULT leg=$Leg configuration=$Configuration file=$resultsPath" }
$rows = @('| Subject | Check | Expected | Observed | Result |', '| --- | --- | --- | --- | --- |')
$failures = 0

if (-not (Test-Path $resultsPath)) {
    $started = Test-Path (Join-Path $ResultsDirectory 'started.txt')
    $verdict = "MISMATCH on leg $Leg ($Configuration): no results.json ($(if ($started) { 'the app started but did not finish' } else { 'the app never started' }))."
    $failures = 1
} else {
    $results = Get-Content $resultsPath -Raw | ConvertFrom-Json
    if ($results.leg -ne $Leg) { $failures++; $rows += "| - | leg | $Leg | $($results.leg) | FAIL |" }
    if ($results.error) { $failures++; $rows += "| - | app error | none | $($results.error.Split("`n")[0]) | FAIL |" }
    $unexpected = @($results.subjects | Where-Object { $_.name -notin $expected.PSObject.Properties.Name })
    if ($unexpected.Count -gt 0) { $failures++; $rows += "| - | unexpected subjects | none | $($unexpected.name -join ', ') | FAIL |" }
    foreach ($subject in $expected.PSObject.Properties) {
        $observed = @($results.subjects | Where-Object { $_.name -eq $subject.Name })
        if ($observed.Count -ne 1) { $failures++; $rows += "| $($subject.Name) | present | yes | no | FAIL |"; continue }
        $actual = $observed[0]
        foreach ($check in $subject.Value.PSObject.Properties) {
            $ok = "$($actual.$($check.Name))" -eq "$($check.Value)"
            if (-not $ok) { $failures++ }
            $rows += "| $($subject.Name) | $($check.Name) | $($check.Value) | $($actual.$($check.Name)) | $(if ($ok) { 'PASS' } else { 'FAIL' }) |"
        }
        # A view that never rendered would otherwise look like it has no projection.
        $rendered = [double]$actual.actualWidth -gt 0
        if (-not $rendered) { $failures++ }
        $rows += "| $($subject.Name) | rendered | True | $rendered | $(if ($rendered) { 'PASS' } else { 'FAIL' }) |"
    }

    $verdict = if ($failures -gt 0) {
        "MISMATCH on leg $Leg ($Configuration): $failures check(s) did not match eng/expected.json."
    } elseif ($Leg -eq 'bug') {
        "BUG REPRODUCED on leg bug ($Configuration): after RotationX or RotationY returns to 0 while Scale or TranslationX is set, the platform view keeps the old PlaneProjection (and a translation is applied twice)."
    } elseif ($Leg -eq 'control') {
        "CONTROL CLEAN on leg control ($Configuration): the same final values on a fresh view, and a rotation returning to 0 with no other transform, leave no PlaneProjection."
    } else {
        "FIX VERIFIED on leg fix ($Configuration): clearing Projection once both rotations are 0 leaves no PlaneProjection and a single translation."
    }
}

$summary = @("### Leg $Leg ($Configuration)", '', "**$verdict**", '') + $rows
$summary | ForEach-Object { Write-Host $_ }
if ($env:GITHUB_STEP_SUMMARY) { $summary | Add-Content -Path $env:GITHUB_STEP_SUMMARY; '' | Add-Content -Path $env:GITHUB_STEP_SUMMARY }
if ($failures -gt 0) { Write-Error $verdict; exit 1 }
Write-Host $verdict
