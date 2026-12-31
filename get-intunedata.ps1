#Requires -Version 7.0
<#
.SYNOPSIS
    Lists Microsoft Intune managed devices. Read-only.
.DESCRIPTION
    Signs in to Microsoft Graph as an app with a certificate.
    Needs the application permission DeviceManagementManagedDevices.Read.All
    and the module Microsoft.Graph.Authentication.
.EXAMPLE
    .\get-intunedata.ps1 -TenantId $t -ClientId $c -CertThumbprint $p -Platform Windows
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$TenantId,
    [Parameter(Mandatory)] [string]$ClientId,
    [Parameter(Mandatory)] [string]$CertThumbprint,
    [ValidateSet('All', 'Windows', 'Apple', 'Android', 'Mac', 'Linux')]
    [string]$Platform = 'All'
)

$ErrorActionPreference = 'Stop'

$platformPattern = @{
    All     = '.*'
    Windows = '^Windows'
    Apple   = '^(iOS|iPadOS)$'
    Android = '^Android'
    Mac     = '^macOS$'
    Linux   = '^Linux'
}

function ConvertTo-LocalDate($Value) {
    # Intune uses the year 0001 for "never".
    if (-not $Value) { return $null }
    $date = [datetime]$Value
    if ($date.Year -lt 1900) { return $null }
    return $date.ToLocalTime()
}

$fields = @(
    'deviceName', 'manufacturer', 'model', 'operatingSystem', 'osVersion'
    'androidSecurityPatchLevel', 'managementAgent', 'managedDeviceOwnerType'
    'complianceState', 'userPrincipalName', 'lastSyncDateTime', 'enrolledDateTime'
) -join ','

Connect-MgGraph -TenantId $TenantId -ClientId $ClientId `
    -CertificateThumbprint $CertThumbprint -ContextScope Process -NoWelcome

try {
    $uri = "https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?`$select=$fields"
    $devices = while ($uri) {
        $page = Invoke-MgGraphRequest -Method GET -Uri $uri -OutputType PSObject
        $page.value
        $uri = $page.'@odata.nextLink'
    }
}
finally {
    Disconnect-MgGraph | Out-Null
}

$devices |
    Where-Object { $_.operatingSystem -match $platformPattern[$Platform] } |
    Select-Object @(
        @{ n = 'DeviceName';         e = { $_.deviceName } }
        @{ n = 'Manufacturer';       e = { $_.manufacturer } }
        @{ n = 'Model';              e = { $_.model } }
        @{ n = 'OS';                 e = { $_.operatingSystem } }
        @{ n = 'OSVersion';          e = { $_.osVersion } }
        @{ n = 'SecurityPatchLevel'; e = { $_.androidSecurityPatchLevel } }
        @{ n = 'ManagedBy';          e = { $_.managementAgent } }
        @{ n = 'Ownership';          e = { $_.managedDeviceOwnerType } }
        @{ n = 'Compliance';         e = { $_.complianceState } }
        @{ n = 'PrimaryUser';        e = { $_.userPrincipalName } }
        @{ n = 'LastCheckIn';        e = { ConvertTo-LocalDate $_.lastSyncDateTime } }
        @{ n = 'EnrolledDate';       e = { ConvertTo-LocalDate $_.enrolledDateTime } }
    ) |
    Sort-Object DeviceName
