#requires -Version 7.2

[CmdletBinding()]
param(
    [string]$ConfigDirectory = (
        Join-Path $PSScriptRoot '../environments'
    ),

    [string]$SchemaPath = (
        Join-Path $PSScriptRoot '../schemas/environment.schema.json'
    )
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'common.ps1')

$configurations = @(
    Get-EnvironmentConfigurations `
        -ConfigDirectory $ConfigDirectory `
        -SchemaPath $SchemaPath
)

foreach ($config in $configurations) {

    Write-Host (
        "Validated: {0}/{1}" -f
        $config.provider,
        $config.environment
    )
}

Write-Host ''
Write-Host "Validated $($configurations.Count) configurations"
