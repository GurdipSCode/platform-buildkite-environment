#requires -Version 7.2

[CmdletBinding()]
param(
    [string]$ConfigDirectory = (
        Join-Path $PSScriptRoot '../environments'
    ),

    [string]$SchemaPath = (
        Join-Path $PSScriptRoot '../schemas/environment.schema.json'
    ),

    [string]$PlanPath = 'reports/configuration-plan.json',

    [switch]$Apply
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'common.ps1')

if ($Apply -and $env:BUILDKITE -eq 'true') {

    if (
        $env:BUILDKITE_BRANCH -ne 'main' -or
        $env:BUILDKITE_PULL_REQUEST -ne 'false'
    ) {
        throw 'Configuration changes require a main branch build'
    }
}

if (-not (Test-Path -LiteralPath $PlanPath)) {
    throw 'Approved configuration plan not found'
}

$approved = Get-Content `
    -LiteralPath $PlanPath `
    -Raw |
    ConvertFrom-Json

if (
    $env:BUILDKITE -eq 'true' -and
    $approved.Commit -ne $env:BUILDKITE_COMMIT
) {
    throw 'Configuration plan commit mismatch'
}

$configurations = @(
    Get-EnvironmentConfigurations `
        -ConfigDirectory $ConfigDirectory `
        -SchemaPath $SchemaPath
)

if ($configurations.Count -ne @($approved.Pipelines).Count) {
    throw 'Configuration plan target count mismatch'
}

$pending = @()

# Validate every target before making any changes.

foreach ($config in $configurations) {

    $result = Get-PipelineChange -Config $config

    $matches = @(
        $approved.Pipelines | Where-Object {
            $_.Pipeline -eq $result.Pipeline -and
            $_.Organisation -eq $result.Organisation
        }
    )

    if ($matches.Count -ne 1) {
        throw "Missing or duplicate approval: $($result.Pipeline)"
    }

    $previous = $matches[0]

    if ($previous.OriginalHash -ne $result.OriginalHash) {
        throw "Pipeline configuration drift: $($result.Pipeline)"
    }

    $expectedChanges = ConvertTo-Json `
        -InputObject @($previous.Changes) `
        -Depth 20 `
        -Compress

    $actualChanges = ConvertTo-Json `
        -InputObject @($result.Changes) `
        -Depth 20 `
        -Compress

    if ($expectedChanges -cne $actualChanges) {
        throw "Approved changes mismatch: $($result.Pipeline)"
    }

    if ($result.HasChanges) {
        $pending += $result
    }
}

foreach ($result in $pending) {

    Write-Host ''
    Write-Host "Pipeline: $($result.Pipeline)"

    $result.Changes | Format-Table -AutoSize

    if (-not $Apply) {
        Write-Host 'Dry run: no changes applied'
        continue
    }

    # Recheck immediately before the PATCH.

    $current = Invoke-BuildkiteApi `
        -Method GET `
        -Organisation $result.Organisation `
        -Pipeline $result.Pipeline

    $currentHash = Get-ConfigurationHash `
        -Content $current.configuration

    if ($currentHash -ne $result.OriginalHash) {
        throw "Concurrent modification: $($result.Pipeline)"
    }

    Invoke-BuildkiteApi `
        -Method PATCH `
        -Organisation $result.Organisation `
        -Pipeline $result.Pipeline `
        -Body @{
            configuration = $result.UpdatedConfiguration
        } | Out-Null

    Write-Host "Successfully updated: $($result.Pipeline)"
}

Write-Host ''
Write-Host "Pipelines requiring changes: $($pending.Count)"
