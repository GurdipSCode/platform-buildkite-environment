
#requires -Version 7.4

[CmdletBinding()]
param(
    [string]$RepositoryRoot = (
Join-Path $PSScriptRoot '..'
)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module PSScriptAnalyzer -ErrorAction Stop

$settings = Join-Path `
    $RepositoryRoot `
    'config/PSScriptAnalyzerSettings.psd1'

$reportDirectory = Join-Path `
    $RepositoryRoot `
    'reports/psscriptanalyzer'

New-Item `
    -Path $reportDirectory `
    -ItemType Directory `
    -Force |
        Out-Null

$results = @(
    Invoke-ScriptAnalyzer `
        -Path (Join-Path $RepositoryRoot 'scripts') `
        -Settings $settings `
        -Recurse
)

ConvertTo-Json `
    -InputObject $results `
    -Depth 10 |
        Set-Content `
        -Path (Join-Path $reportDirectory 'results.json') `
        -Encoding utf8

if ($results.Count -gt 0) {
    $results | Format-Table -AutoSize
    exit 1
}

Write-Output 'PSScriptAnalyzer completed successfully.'
