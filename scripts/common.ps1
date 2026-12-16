
#requires -Version 7.4

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Read-JsonFile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "File not found: $Path"
    }

    Get-Content -LiteralPath $Path -Raw |
            ConvertFrom-Json -AsHashtable
}

function Assert-JsonSchema {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$SchemaPath
    )

    $json = Get-Content -LiteralPath $Path -Raw

    if (-not (Test-Json -Json $json -SchemaFile $SchemaPath)) {
        throw "Schema validation failed: $Path"
    }
}

function Get-EnvironmentConfigurationFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$RepositoryRoot
    )

    Get-ChildItem `
        -LiteralPath (Join-Path $RepositoryRoot 'environments') `
        -Filter '*.json' `
        -File `
        -Recurse |
            Sort-Object FullName
}

function Assert-ProviderConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Definition,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Configuration
    )

    $provider = $Definition.provider
    $environment = $Configuration.environment

    if ($Configuration.provider -cne $provider) {
        throw 'Provider mismatch.'
    }

    if ($environment -cnotin $Definition.environments) {
        throw "Unsupported environment: $environment"
    }

    $expectedNamespace = "DevOps/opentofu-services/$provider/$environment"

    if ($Configuration.vault.namespace -cne $expectedNamespace) {
        throw 'Vault namespace mismatch.'
    }

    if (
    $Configuration.vault.mount -cne 'kv' -or
            $Configuration.vault.path -cne 'config'
    ) {
        throw 'Invalid Vault configuration path.'
    }

    $variables = $Configuration.variables

    if ($variables.DEPLOY_ENV -cne $environment) {
        throw 'DEPLOY_ENV mismatch.'
    }

    if ($variables.TF_VAR_FILE -cne "environments/$environment.tfvars") {
        throw 'Invalid TF_VAR_FILE.'
    }

    $allowedFields = @('DEPLOY_ENV', 'TF_VAR_FILE')

    foreach ($mapping in $Definition.configuration) {
        $allowedFields += $mapping.field
    }

    foreach ($field in $variables.Keys) {
        if ($field -cnotin $allowedFields) {
            throw "Unsupported configuration field: $field"
        }
    }

    foreach ($mapping in $Definition.configuration) {
        $field = $mapping.field

        if (-not $variables.Contains($field)) {
            if ($mapping.required) {
                throw "Missing required configuration field: $field"
            }

            continue
        }

        $value = $variables[$field]

        switch ($mapping.type) {
            'uri' {
                $uri = $null

                if (
                $value -isnot [string] -or
                        -not [uri]::TryCreate(
                                $value,
                                [UriKind]::Absolute,
                                [ref]$uri
                        ) -or
                        $uri.Scheme -notin @('http', 'https') -or
                        -not $uri.Host -or
                        $uri.UserInfo -or
                        $uri.Query -or
                        $uri.Fragment
                ) {
                    throw "Invalid URI: $field"
                }
            }

            'string' {
                if (
                $value -isnot [string] -or
                        [string]::IsNullOrWhiteSpace($value)
                ) {
                    throw "Invalid string: $field"
                }
            }

            'boolean' {
                if ($value -isnot [bool]) {
                    throw "Invalid boolean: $field"
                }
            }

            'integer' {
                if (
                $value -isnot [int] -and
                        $value -isnot [long]
                ) {
                    throw "Invalid integer: $field"
                }
            }

            default {
                throw "Unsupported configuration type: $($mapping.type)"
            }
        }
    }
}
