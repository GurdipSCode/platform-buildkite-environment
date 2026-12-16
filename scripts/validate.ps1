
#requires -Version 7.4

[CmdletBinding()]
param(
    [string]$RepositoryRoot = (
Join-Path $PSScriptRoot '..'
)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. "$PSScriptRoot/common.ps1"

$RepositoryRoot = (
Resolve-Path -LiteralPath $RepositoryRoot
).Path

$providerSchema = Join-Path `
    $RepositoryRoot 'schemas/provider.schema.json'

$environmentSchema = Join-Path `
    $RepositoryRoot 'schemas/environment.schema.json'

$providerFiles = @(
    Get-ChildItem `
        -LiteralPath (Join-Path $RepositoryRoot 'providers') `
        -Filter '*.json' `
        -File
)

if ($providerFiles.Count -eq 0) {
    throw 'No provider definitions found.'
}

$definitions = @{}

foreach ($file in $providerFiles) {

    Assert-JsonSchema `
        -Path $file.FullName `
        -SchemaPath $providerSchema

    $definition = Read-JsonFile -Path $file.FullName

    $provider = $definition.provider

    if ($provider -cne $file.BaseName) {
        throw "Provider filename mismatch: $($file.Name)"
    }

    $expectedRepository = (
    "git@github.com:GurdipSCode/" +
            "devops-terraform-services-$provider.git"
    )

    if ($definition.repository -cne $expectedRepository) {
        throw "Invalid repository URL for $provider"
    }

    $mappedVariables = @{}

    foreach ($section in @('credentials', 'configuration')) {
        $fields = @{}

        foreach ($mapping in $definition[$section]) {
            $name = $mapping.environmentVariable

            if ($mappedVariables.ContainsKey($name)) {
                throw "Duplicate environment variable: $name"
            }

            if ($fields.ContainsKey($mapping.field)) {
                throw "Duplicate field: $($mapping.field)"
            }

            $allowed = (
            '^(TF_VAR_[a-zA-Z0-9_]+|' +
                    'OCTOPUS_[A-Z0-9_]+|' +
                    'NETBOX_[A-Z0-9_]+|' +
                    'NETLIFY_[A-Z0-9_]+|' +
                    'GITHUB_[A-Z0-9_]+|' +
                    'ARM_[A-Z0-9_]+|' +
                    'MONDOO_[A-Z0-9_]+|' +
                    'PROXMOX_VE_[A-Z0-9_]+)$'
            )

            if ($name -cnotmatch $allowed) {
                throw "Unapproved environment variable: $name"
            }

            $mappedVariables[$name] = $true
            $fields[$mapping.field] = $true
        }
    }

    $definitions[$provider] = $definition

    foreach ($environment in $definition.environments) {
        $path = Join-Path `
            $RepositoryRoot `
            "environments/$provider/$environment.json"

        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Missing environment configuration: $path"
        }
    }
}

$configurationFiles = @(
    Get-EnvironmentConfigurationFiles `
        -RepositoryRoot $RepositoryRoot
)

foreach ($file in $configurationFiles) {

    Assert-JsonSchema `
        -Path $file.FullName `
        -SchemaPath $environmentSchema

    $configuration = Read-JsonFile -Path $file.FullName

    $provider = $configuration.provider
    $environment = $configuration.environment

    if (-not $definitions.ContainsKey($provider)) {
        throw "Unknown provider: $provider"
    }

    $expectedPath = Join-Path `
        $RepositoryRoot `
        "environments/$provider/$environment.json"

    if ($file.FullName -cne [IO.Path]::GetFullPath($expectedPath)) {
        throw "Configuration path mismatch: $($file.FullName)"
    }

    Assert-ProviderConfiguration `
        -Definition $definitions[$provider] `
        -Configuration $configuration
}

Write-Output (
"Validated $($providerFiles.Count) providers and " +
        "$($configurationFiles.Count) environment configurations."
)
