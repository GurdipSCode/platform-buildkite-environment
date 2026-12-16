#requires -Version 7.4

[CmdletBinding()]
param(
    [string]$RepositoryRoot = (
Join-Path $PSScriptRoot '..'
),

    [string]$Queue = 'OpenTofu',

    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. "$PSScriptRoot/common.ps1"

$RepositoryRoot = (
Resolve-Path -LiteralPath $RepositoryRoot
).Path

if (-not $DryRun) {
    if (
    $env:BUILDKITE -ne 'true' -or
            $env:BUILDKITE_BRANCH -cne 'main' -or
            $env:BUILDKITE_PULL_REQUEST -ne 'false'
    ) {
        throw 'Pipeline generation requires a main branch Buildkite build.'
    }

    if (-not (Get-Command buildkite-agent -ErrorAction SilentlyContinue)) {
        throw 'Buildkite agent CLI was not found.'
    }
}

# Validate the repository before generating any steps.

& "$PSScriptRoot/validate.ps1" `
    -RepositoryRoot $RepositoryRoot |
        Out-Host

$steps = [System.Collections.Generic.List[object]]::new()

$files = @(
    Get-EnvironmentConfigurationFiles `
        -RepositoryRoot $RepositoryRoot
)

if ($files.Count -eq 0) {
    throw 'No environment configuration files found.'
}

foreach ($file in $files) {

    $configuration = Read-JsonFile -Path $file.FullName

    $provider = $configuration.provider
    $environment = $configuration.environment

    if ($provider -cnotmatch '^[a-z][a-z0-9-]{0,62}$') {
        throw "Invalid provider name: $provider"
    }

    if ($environment -cnotin @('dev', 'prd')) {
        throw "Invalid environment: $environment"
    }

    $key = "$provider-$environment"

    # Buildkite cluster secret naming convention.

    $secretProvider = $provider.Replace('-', '_')

    $prefix = (
    "devops_terraform_services_" +
            "${secretProvider}_${environment}_config"
    )

    $dependencies = @('generate-sync-pipeline')

    # Production configuration changes require approval.

    if ($environment -eq 'prd') {

        $approvalKey = "approve-$key"

        $steps.Add(@{
            block = "Approve $provider PRD configuration"
            key = $approvalKey

            depends_on = @(
                'generate-sync-pipeline'
            )
        })

        $dependencies = @($approvalKey)
    }

    # Generate the environment-specific synchronisation job.

    $steps.Add(@{
        label = ":vault: Sync $provider $environment"

        key = "sync-$key"

        depends_on = $dependencies

        agents = @{
            queue = $Queue
        }

        command = (
        'pwsh -NoProfile -NonInteractive ' +
                '-File scripts/sync.ps1 ' +
                "-Provider $provider " +
                "-Environment $environment"
        )

        secrets = @{
            VAULT_APPROLE_ROLE_ID = "${prefix}_roleid"
            VAULT_APPROLE_SECRET_ID = "${prefix}_secretid"
        }

        concurrency = 1

        concurrency_group = "configuration-sync/$key"

        timeout_in_minutes = 10
    })
}

$pipeline = @{
    steps = $steps.ToArray()
}

$json = ConvertTo-Json `
    -InputObject $pipeline `
    -Depth 20

# Dry run: display the generated pipeline without uploading it.

if ($DryRun) {
    Write-Output $json
    return
}

# Write the generated pipeline to a temporary file.

$tempFile = Join-Path `
    ([IO.Path]::GetTempPath()) `
    "configuration-sync-$([guid]::NewGuid()).json"

try {
    Set-Content `
        -LiteralPath $tempFile `
        -Value $json `
        -Encoding utf8NoBOM

    & buildkite-agent pipeline upload `
        --no-interpolation `
        $tempFile

    if ($LASTEXITCODE -ne 0) {
        throw 'Buildkite pipeline upload failed.'
    }

    Write-Verbose (
    "Successfully uploaded $($steps.Count) pipeline steps."
    )
}
finally {
    Remove-Item `
        -LiteralPath $tempFile `
        -Force `
        -ErrorAction SilentlyContinue
}