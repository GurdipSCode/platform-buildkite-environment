
#requires -Version 7.4

[CmdletBinding()]
param(
    [string]$RepositoryRoot = (
Join-Path $PSScriptRoot '..'
),

    [ValidateRange(0, 100)]
    [int]$MinimumCoverage = 80
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module Pester `
    -MinimumVersion 5.5 `
    -ErrorAction Stop

$reportDirectory = Join-Path `
    $RepositoryRoot `
    'reports/pester'

New-Item `
    -Path $reportDirectory `
    -ItemType Directory `
    -Force |
        Out-Null

$config = New-PesterConfiguration

$config.Run.Path = Join-Path $RepositoryRoot 'tests'
$config.Run.PassThru = $true
$config.Run.Exit = $false

$config.Output.Verbosity = 'Detailed'

$config.Filter.ExcludeTag = @(
    'Integration'
    'Live'
    'Destructive'
)

$config.TestResult.Enabled = $true
$config.TestResult.OutputFormat = 'NUnitXml'
$config.TestResult.OutputPath = Join-Path `
    $reportDirectory 'results.xml'

$config.CodeCoverage.Enabled = $true
$config.CodeCoverage.Path = Join-Path `
    $RepositoryRoot 'scripts'

$config.CodeCoverage.CoveragePercentTarget = $MinimumCoverage
$config.CodeCoverage.OutputFormat = 'JaCoCo'
$config.CodeCoverage.OutputPath = Join-Path `
    $reportDirectory 'coverage.xml'

$result = Invoke-Pester -Configuration $config

if ($result.TotalCount -eq 0) {
    throw 'No Pester tests were discovered.'
}

if ($result.Result -ne 'Passed') {
    throw 'Pester tests failed.'
}

if ($null -eq $result.CodeCoverage) {
    throw 'No code coverage results were generated.'
}

$coverage = $result.CodeCoverage.CoveragePercent

if ($coverage -lt $MinimumCoverage) {
    throw "Code coverage $coverage% is below $MinimumCoverage%."
}

Write-Output "Pester passed with $coverage% code coverage."
