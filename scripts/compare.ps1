#requires -Version 7.2

[CmdletBinding()]
param(
    [string]$ConfigDirectory = (
        Join-Path $PSScriptRoot '../environments'
    ),

    [string]$SchemaPath = (
        Join-Path $PSScriptRoot '../schemas/environment.schema.json'
    ),

    [string]$OutputPath = 'reports/configuration-plan.json'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'common.ps1')

$configurations = @(
    Get-EnvironmentConfigurations `
        -ConfigDirectory $ConfigDirectory `
        -SchemaPath $SchemaPath
)

$plan = @()

foreach ($config in $configurations) {

    $result = Get-PipelineChange -Config $config

    Write-Host ''
    Write-Host "Pipeline: $($result.Pipeline)"

    if (-not $result.HasChanges) {
        Write-Host 'No changes required'
    }
    else {
        $result.Changes | Format-Table -AutoSize
    }

    $plan += [pscustomobject]@{
        Organisation = $result.Organisation
        Pipeline = $result.Pipeline
        OriginalHash = $result.OriginalHash
        Changes = @($result.Changes)
    }
}

$output = [System.IO.Path]::GetFullPath($OutputPath)

New-Item `
    -ItemType Directory `
    -Path (Split-Path -Parent $output) `
    -Force | Out-Null

$report = @{
    Commit = $env:BUILDKITE_COMMIT
    CreatedAt = [DateTime]::UtcNow.ToString('o')
    Pipelines = $plan
}

$report |
    ConvertTo-Json -Depth 100 |
    Set-Content -LiteralPath $output -Encoding utf8NoBOM

Write-Host ''
Write-Host "Configuration plan generated: $output"
