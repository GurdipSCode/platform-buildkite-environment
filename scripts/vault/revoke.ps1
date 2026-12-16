
#requires -Version 7.4

function Disconnect-Vault {
    [CmdletBinding()]
    param(
        [AllowNull()]
        [System.Collections.IDictionary]$Session,

        [ValidateRange(1, 300)]
        [int]$TimeoutSec = 30
    )

    if ($null -eq $Session) {
        return
    }

    if ([string]::IsNullOrWhiteSpace($Session.Token)) {
        return
    }

    try {
        $headers = @{
            'X-Vault-Token'     = $Session.Token
            'X-Vault-Namespace' = $Session.Namespace
        }

        $uri = "$($Session.Address.TrimEnd('/'))/v1/auth/token/revoke-self"

        Invoke-RestMethod `
            -Uri $uri `
            -Method Post `
            -Headers $headers `
            -MaximumRedirection 0 `
            -TimeoutSec $TimeoutSec `
            -ErrorAction Stop |
                Out-Null

        Write-Verbose 'Vault session revoked successfully.'
    }
    catch {
        Write-Warning (
        'Unable to revoke Vault session. ' +
                'The token will expire according to its configured TTL.'
        )
    }
    finally {
        $Session.Token = $null
        $headers = $null
    }
}
