#requires -Version 7.2

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-ManagedVariableName {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $allowed = @(
        'DEPLOY_ENV'
        'DEPLOY_QUEUE'
        'QUALITY_QUEUE'
        'SEMGREP_QUEUE'
        'VAULT_ADDR'
        'VAULT_NAMESPACE'
        'VAULT_BACKEND_PATH'
        'VAULT_PROVIDER_PATH'
        'VAULT_APPROLE_SECRET_KEY'
        'TF_VAR_FILE'
        'OCTOPUS_URL'
        'NETBOX_URL'
        'NETBOX_SERVER_URL'
        'NETLIFY_URL'
        'GITHUB_BASE_URL'
        'GITHUB_OWNER'
        'ARM_SUBSCRIPTION_ID'
        'ARM_TENANT_ID'
        'ARM_CLIENT_ID'
        'MONDOO_API_URL'
    )

    if ($Name -cnotin $allowed) {
        throw "Environment variable is not allowlisted: $Name"
    }
}

function Get-EnvironmentConfigurations {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ConfigDirectory,

        [Parameter(Mandatory)]
        [string]$SchemaPath
    )

    $files = @(
        Get-ChildItem `
            -LiteralPath $ConfigDirectory `
            -Filter '*.json' `
            -File `
            -Recurse
    )

    if ($files.Count -eq 0) {
        throw 'No environment configuration files found'
    }

    $targets = @{}

    foreach ($file in $files) {

        $content = Get-Content `
            -LiteralPath $file.FullName `
            -Raw

        if (-not (
            Test-Json `
                -Json $content `
                -SchemaFile $SchemaPath
        )) {
            throw "Schema validation failed: $($file.Name)"
        }

        $config = $content | ConvertFrom-Json -AsHashtable

        if (
            $config.variables.DEPLOY_ENV -cne
            $config.environment
        ) {
            throw "DEPLOY_ENV mismatch: $($file.Name)"
        }

        if ($config.buildkite.organisation -ne 'gurdipdevops') {
            throw 'Unapproved Buildkite organisation'
        }

        $expectedPipeline = (
            "terraform-deploy-{0}-{1}" -f
            $config.provider,
            $config.environment
        )

        if ($config.buildkite.pipeline -cne $expectedPipeline) {
            throw "Unexpected pipeline target: $($file.Name)"
        }

        $target = $config.buildkite.pipeline

        if ($targets.ContainsKey($target)) {
            throw "Duplicate pipeline configuration: $target"
        }

        $targets[$target] = $true

        foreach ($name in $config.variables.Keys) {
            Assert-ManagedVariableName -Name $name
        }

        foreach ($name in $config.remove_variables) {

            Assert-ManagedVariableName -Name $name

            if ($config.variables.Contains($name)) {
                throw "Variable cannot be set and removed: $name"
            }
        }

        foreach ($name in $config.variables.Keys) {

            if ($name -match '(_URL|_ADDR)$') {

                $uri = $null

                if (
                    -not [uri]::TryCreate(
                        $config.variables[$name],
                        [UriKind]::Absolute,
                        [ref]$uri
                    ) -or
                    $uri.Scheme -ne 'https' -or
                    $uri.UserInfo -or
                    $uri.Query -or
                    $uri.Fragment
                ) {
                    throw "Invalid HTTPS endpoint: $name"
                }
            }
        }

        Write-Output $config
    }
}

function Invoke-BuildkiteApi {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('GET', 'PATCH')]
        [string]$Method,

        [Parameter(Mandatory)]
        [string]$Organisation,

        [Parameter(Mandatory)]
        [string]$Pipeline,

        [hashtable]$Body
    )

    if (-not $env:BUILDKITE_API_TOKEN) {
        throw 'BUILDKITE_API_TOKEN is not configured'
    }

    $uri = (
        'https://api.buildkite.com/v2/organizations/{0}/pipelines/{1}' -f
        $Organisation,
        $Pipeline
    )

    $arguments = @{
        Method = $Method
        Uri = $uri
        Headers = @{
            Authorization = "Bearer $env:BUILDKITE_API_TOKEN"
            Accept = 'application/json'
        }
        ErrorAction = 'Stop'
    }

    if ($Body) {
        $arguments.ContentType = 'application/json'
        $arguments.Body = $Body | ConvertTo-Json -Depth 100
    }

    Invoke-RestMethod @arguments
}

function Get-ConfigurationHash {
    param(
        [Parameter(Mandatory)]
        [string]$Content
    )

    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Content)

    $hash = [System.Security.Cryptography.SHA256]::HashData(
        $bytes
    )

    [Convert]::ToHexString($hash)
}

function Get-PipelineChange {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Config
    )

    Import-Module powershell-yaml -ErrorAction Stop

    $pipeline = Invoke-BuildkiteApi `
        -Method GET `
        -Organisation $Config.buildkite.organisation `
        -Pipeline $Config.buildkite.pipeline

    if ([string]::IsNullOrWhiteSpace($pipeline.configuration)) {
        throw 'Expected a YAML-based Buildkite pipeline'
    }

    $document = ConvertFrom-Yaml `
        -Yaml $pipeline.configuration `
        -Ordered

    if (-not $document.Contains('env')) {
        $document['env'] = [ordered]@{}
    }

    if ($null -eq $document['env']) {
        $document['env'] = [ordered]@{}
    }

    if ($document['env'] -isnot [System.Collections.IDictionary]) {
        throw 'Invalid pipeline environment configuration'
    }

    $changes = @()

    foreach ($name in $Config.variables.Keys) {

        $desired = [string]$Config.variables[$name]

        $exists = $document.env.Contains($name)

        $current = if ($exists) {
            [string]$document.env[$name]
        }
        else {
            $null
        }

        if (-not $exists -or $current -cne $desired) {

            $action = if ($exists) {
                'Update'
            }
            else {
                'Create'
            }

            $changes += [pscustomobject]@{
                Variable = $name
                Action = $action
                Desired = $desired
            }

            $document.env[$name] = $desired
        }
    }

    foreach ($name in $Config.remove_variables) {

        if ($document.env.Contains($name)) {

            $changes += [pscustomobject]@{
                Variable = $name
                Action = 'Remove'
                Desired = $null
            }

            $document.env.Remove($name)
        }
    }

    $updatedConfiguration = if ($changes.Count -gt 0) {
        ConvertTo-Yaml -Data $document
    }
    else {
        $pipeline.configuration
    }

    [pscustomobject]@{
        Organisation = $Config.buildkite.organisation
        Pipeline = $Config.buildkite.pipeline
        OriginalHash = Get-ConfigurationHash `
            -Content $pipeline.configuration
        UpdatedConfiguration = $updatedConfiguration
        Changes = @($changes)
        HasChanges = $changes.Count -gt 0
    }
}
