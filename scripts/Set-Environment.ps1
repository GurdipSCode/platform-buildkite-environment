#Requires -Version 7.0
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '../config/urls.json'),
    [switch]$ValidateOnly
)
$ErrorActionPreference = 'Stop'
$allowed = @('VAULT_ADDR','NETBOX_SERVER_URL','OCTOPUS_URL','ARTIFACTORY_URL','SONAR_HOST_URL')
$config = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json -AsHashtable
if ($config.Count -eq 0) { throw 'Configuration is empty.' }
foreach ($name in $config.Keys) {
    if ($name -cnotin $allowed) { throw "Unexpected variable: $name" }
    $value = $config[$name]
    $uri = $null
    if ($value -isnot [string] -or -not [Uri]::TryCreate($value, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -ne 'https' -or -not $uri.Host -or $uri.UserInfo -or $uri.Query -or $uri.Fragment) {
        throw "Invalid HTTPS service URL for $name"
    }
    if (-not $ValidateOnly -and ($uri.Host -eq 'example.com' -or $uri.Host.EndsWith('.example.com'))) { throw "Replace placeholder URL for $name before applying." }
}
if ($ValidateOnly) { Write-Host 'URL configuration validated.'; return }
foreach ($name in $config.Keys) {
    if ($PSCmdlet.ShouldProcess($name, 'Set machine environment variable')) {
        [Environment]::SetEnvironmentVariable($name, $config[$name], 'Machine')
        Write-Host "Configured $name"
    }
}
