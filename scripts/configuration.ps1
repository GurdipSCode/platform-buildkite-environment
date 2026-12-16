
#requires -Version 7.4

function ConvertTo-CanonicalConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Data
    )

    $ordered = [ordered]@{}

    foreach ($key in ($Data.Keys | Sort-Object -CaseSensitive)) {
        $ordered[$key] = $Data[$key]
    }

    ConvertTo-Json `
        -InputObject $ordered `
        -Depth 20 `
        -Compress
}

function Sync-VaultConfiguration {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Session,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Configuration
    )

    if ($Session.Namespace -cne $Configuration.vault.namespace) {
        throw 'Vault session namespace mismatch.'
    }

    if (
    $Configuration.vault.mount -cne 'kv' -or
            $Configuration.vault.path -cne 'config'
    ) {
        throw 'Only kv/config can be synchronised.'
    }

    $headers = @{
        'X-Vault-Token'     = $Session.Token
        'X-Vault-Namespace' = $Session.Namespace
    }

    $uri = "$($Session.Address)/v1/kv/data/config"

    try {
        $existing = Invoke-RestMethod `
            -Uri $uri `
            -Method Get `
            -Headers $headers `
            -MaximumRedirection 0 `
            -TimeoutSec 30 `
            -ErrorAction Stop
    }
    catch {
        throw (
        "Unable to read existing configuration in " +
                "$($Session.Namespace). Verify onboarding and permissions."
        )
    }

    $currentData = @{}

    foreach ($property in $existing.data.data.PSObject.Properties) {
        $currentData[$property.Name] = $property.Value
    }

    $desiredData = $Configuration.variables

    $currentJson = ConvertTo-CanonicalConfiguration `
        -Data $currentData

    $desiredJson = ConvertTo-CanonicalConfiguration `
        -Data $desiredData

    if ($currentJson -ceq $desiredJson) {
        Write-Verbose "Configuration unchanged: $($Session.Namespace)"
        return
    }

    $version = [int]$existing.data.metadata.version

    if ($version -lt 1) {
        throw 'Invalid Vault KV version.'
    }

    $body = @{
        options = @{
            cas = $version
        }
        data = $desiredData
    } | ConvertTo-Json -Depth 20 -Compress

    if (
    $PSCmdlet.ShouldProcess(
            "$($Session.Namespace)/kv/config",
            "Synchronise configuration at version $version"
    )
    ) {
        try {
            Invoke-RestMethod `
                -Uri $uri `
                -Method Post `
                -Headers $headers `
                -ContentType 'application/json' `
                -Body $body `
                -MaximumRedirection 0 `
                -TimeoutSec 30 `
                -ErrorAction Stop |
                    Out-Null
        }
        catch {
            throw (
            "Vault configuration update failed for " +
                    "$($Session.Namespace). Check permissions and CAS version."
            )
        }

        Write-Output "Synchronised: $($Session.Namespace)"
    }
}
