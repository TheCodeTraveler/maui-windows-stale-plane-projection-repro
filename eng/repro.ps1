<#
.SYNOPSIS
    One command: publishes the app, runs it for a leg and asserts the result against eng/expected.json.
    Needs Windows x64, PowerShell 7, the .NET SDK from global.json and the MAUI Windows workload (dotnet workload install maui-windows).
.DESCRIPTION
    -Phase splits the work so CI can report a build failure, a run failure and a mismatch as separate steps.
    Build is shared by the legs: the leg is chosen at run time through REPRO_LEG.
#>
param(
    [Parameter(Mandatory)][ValidateSet('bug', 'control', 'fix')][string]$Leg,
    [ValidateSet('Debug', 'Release')][string]$Configuration = 'Release',
    [ValidateSet('All', 'Build', 'Run', 'Assert')][string]$Phase = 'All',
    [int]$TimeoutSeconds = 120
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$appDirectory = Join-Path $root "out/app-$Configuration"
$resultsDirectory = Join-Path $root "results/$Leg-$Configuration"
New-Item -ItemType Directory -Force -Path $resultsDirectory | Out-Null

if ($Phase -in 'All', 'Build') {
    if (-not (Test-Path (Join-Path $appDirectory 'StalePlaneProjectionRepro.exe'))) {
        dotnet publish (Join-Path $root 'StalePlaneProjectionRepro.csproj') -c $Configuration -o $appDirectory 2>&1 | Tee-Object -FilePath (Join-Path $resultsDirectory 'build.log')
        if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE" }
    }

    $assets = Get-Content (Join-Path $root 'obj/project.assets.json') -Raw | ConvertFrom-Json
    $resolved = $assets.libraries.PSObject.Properties.Name | Where-Object { $_ -match '^(Microsoft\.Maui\.Controls|Microsoft\.Maui\.Core|Microsoft\.WindowsAppSDK|Microsoft\.NETCore\.App\.Runtime\.win-x64)/' }
    $versions = @("Runner OS: $env:ImageOS / $env:ImageVersion") + $resolved + @('', 'dotnet workload list:') + (dotnet workload list)
    $versions | Set-Content (Join-Path $resultsDirectory 'versions.txt')
    $versions | ForEach-Object { Write-Host $_ }
    if ($env:GITHUB_STEP_SUMMARY) { (@("### Versions ($Leg, $Configuration)", '', '```') + $versions + '```') | Add-Content -Path $env:GITHUB_STEP_SUMMARY }
}

if ($Phase -in 'All', 'Run') {
    $exe = Join-Path $appDirectory 'StalePlaneProjectionRepro.exe'
    if (-not (Test-Path $exe)) { throw "The app was not built: $exe is missing." }
    $env:REPRO_LEG = $Leg
    $env:REPRO_OUT_DIR = $resultsDirectory
    Remove-Item (Join-Path $resultsDirectory 'results.json'), (Join-Path $resultsDirectory 'started.txt') -ErrorAction SilentlyContinue
    $process = Start-Process -FilePath $exe -PassThru
    # Reading Handle keeps the process handle so ExitCode stays readable after exit.
    $null = $process.Handle
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        Write-Host "Timed out after $TimeoutSeconds s; killing the app."
        $process.Kill($true)
        $process.WaitForExit()
    }
    $hex = if ($null -ne $process.ExitCode) { '0x{0:X8}' -f ([int64]$process.ExitCode -band 0xFFFFFFFFL) } else { 'unknown' }
    Write-Host "App exit code $hex"
    Set-Content (Join-Path $resultsDirectory 'exit-code.txt') $hex
}

if ($Phase -in 'All', 'Assert') {
    & (Join-Path $PSScriptRoot 'assert-results.ps1') -Leg $Leg -ResultsDirectory $resultsDirectory -Configuration $Configuration
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
