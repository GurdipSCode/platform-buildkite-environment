
#requires -Version 7.4

[CmdletBinding()]
param(
    [string]$RepositoryRoot = (
Join-Path $PSScriptRoot '..'
)
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$excludedDirectories = @(
    '.git'
    '.runtime'
    'node_modules'
    'reports'
    'coverage'
    'artifacts'
)

$files = @(
Get-ChildItem `
        -Path $RepositoryRoot `
        -Recurse `
        -File `
        -Include '*.ps1', '*.psm1', '*.psd1' |
        Where-Object {
            $segments = $_.FullName -split '[\\/]'

            -not (
            $segments |
                    Where-Object {
                        $_ -in $excludedDirectories
                    }
            )
        }
)

$failed = $false

foreach ($file in $files) {
    $tokens = $null
    $parseErrors = $null

    [System.Management.Automation.Language.Parser]::ParseFile(
            $file.FullName,
            [ref]$tokens,
            [ref]$parseErrors
    ) | Out-Null

    foreach ($parseError in $parseErrors) {
        $failed = $true

        Write-Warning (
        '{0}:{1}: {2}' -f
        $file.FullName,
        $parseError.Extent.StartLineNumber,
        $parseError.Message
        )
    }
}

if ($failed) {
    throw 'PowerShell syntax validation failed.'
}

Write-Output "Validated $($files.Count) PowerShell files."
