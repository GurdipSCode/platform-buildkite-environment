
#requires -Version 7.4

function Connect-Vault {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Address,

        [Parameter(Mandatory)]
        [string]$Namespace,

        [Parameter(Mandatory)]
        [string]$RoleId,

        [Parameter(Mandatory)]
        [string]$SecretId
    )

    $uri = [uri]$Address

    if (
    -not $uri.IsAbsoluteUri -or
            $uri.Scheme -notin @('http', 'https') -or
            $uri.UserInfo -or
            $uri.Query -or
            $uri.Fragment -or
            $uri.AbsolutePath -ne '/'
    ) {
        throw 'Invalid Vault address.'
    }

    if (
    $uri.Scheme -eq 'http' -and
            $uri.Host -ne 'vaultdev.gssira.com'
    ) {
        throw 'HTTP is permitted only for the approved development Vault.'
    }

    if (
    $Namespace -cnotmatch
            '^DevOps/opentofu-services/[a-z][a-z0-9-]{0,62}/(dev|prd)$'
    ) {
        throw 'Invalid Vault namespace.'
    }

    $body = @{
        role_id   = $RoleId
        secret_id = $SecretId
    } | ConvertTo-Json -Compress

    $headers = @{
        'X-Vault-Namespace' = $Namespace
    }

    try {
        $response = Invoke-RestMethod `
            -Uri "$($Address.TrimEnd('/'))/v1/auth/approle/login" `
            -Method Post `
            -Headers $headers `
            -ContentType 'application/json' `
            -Body $body `
            -MaximumRedirection 0 `
            -TimeoutSec 30 `
            -ErrorAction Stop
    }
    catch {
        throw 'Vault configuration-sync authentication failed.'
    }
    finally {
        $body = $null
        $RoleId = $null
        $SecretId = $null
    }

    if (-not $response.auth.client_token) {
        throw 'Vault did not return a client token.'
    }

    return @{
        Address   = $Address.TrimEnd('/')
        Namespace = $Namespace
        Token     = $response.auth.client_token
    }
}
