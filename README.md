# How to ask Claude questions about your Intune devices

"Which Windows laptops are not compliant and have not checked in for 30 days?" You can answer that in the Intune admin center with a few filters and an export. You can also ask Claude Code and get a table back.

This guide shows how to set that up with three small parts:

1. An **Entra app registration** that can only read Intune devices.
2. A **PowerShell script**, `get-intunedata.ps1`, that downloads the device list.
3. A **Claude skill**, a short text file that tells Claude when and how to run the script.

Claude never connects to Intune by itself. It runs the script on your computer, reads the output and answers your question.

**Files in this repository:** [get-intunedata.ps1](get-intunedata.ps1) (the script), [intune-data/SKILL.md](intune-data/SKILL.md) (the skill), [prompt.txt](prompt.txt) (the prompt that asks Claude to write the script).

## What you can get from it

The script returns one row per managed device:

| Data | Columns |
|---|---|
| Device | `DeviceName`, `Manufacturer`, `Model` |
| System | `OS`, `OSVersion`, `SecurityPatchLevel` (Android) |
| Management | `ManagedBy`, `Ownership`, `Compliance` |
| User | `PrimaryUser` |
| Dates | `LastCheckIn`, `EnrolledDate` |

It does not return installed apps, configuration profiles or the reason a device is not compliant. You can add those later, but some need extra permissions.

## Before you start

You need:

- Claude Code on a Windows computer
- PowerShell 7
- a Microsoft Intune tenant
- an Entra administrator who can grant admin consent
- approval from your organization to process device data with Claude

The last point matters. The device list contains names, user addresses and possibly personal phones, and any script output Claude reads is sent to the Claude service.

## Step 1: Create a read-only app in Entra

1. In the Microsoft Entra admin center, open **App registrations** and select **New registration**.
2. Name it, for example, `intune-reader`, and choose accounts in this organization only.
3. Open **API permissions > Add a permission > Microsoft Graph > Application permissions**.
4. Add `DeviceManagementManagedDevices.Read.All`.
5. Select **Grant admin consent**.
6. Remove any other permission you do not need.
7. From the **Overview** page, note the **Application (client) ID** and the **Directory (tenant) ID**.

This is the most important security step. A skill can *tell* Claude to only read, but the app permission is what actually prevents changes.

## Step 2: Create a certificate

Use a certificate instead of a client secret, so there is no password to store in a script. If your organization has its own certificate authority, use that. For a test, a self-signed certificate is enough:

```powershell
$cert = New-SelfSignedCertificate -Subject 'CN=intune-reader' `
    -CertStoreLocation 'Cert:\CurrentUser\My' `
    -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 `
    -KeySpec Signature -KeyExportPolicy NonExportable `
    -NotAfter (Get-Date).AddYears(1)

Export-Certificate -Cert $cert -FilePath "$HOME\intune-reader.cer"
$cert.Thumbprint
```

In the app registration, open **Certificates & secrets > Certificates** and upload `intune-reader.cer`. This file holds only the public part. The private key stays on your computer.

Note the thumbprint for the next step. If several people will use the script, give each person their own certificate, so you can revoke one without affecting the others.

## Step 3: Get the script

You can ask Claude to write the script or use the finished version below.

### Option A: Ask Claude to write it

Good results come from saying exactly what the script may do, which data it returns and how it signs in. Paste this into Claude Code:

```text
Write a PowerShell 7 script called get-intunedata.ps1 that lists Microsoft
Intune managed devices.

Sign-in:
- Use the Microsoft.Graph.Authentication module, app-only, with a certificate
  from the Windows certificate store.
- Take TenantId, ClientId and CertThumbprint as mandatory parameters.
- Do not use a client secret and do not write any token to the screen or a file.

Data:
- Read /v1.0/deviceManagement/managedDevices and follow @odata.nextLink until
  all pages are read.
- Request only the fields you need with $select.
- Return one object per device with: DeviceName, Manufacturer, Model, OS,
  OSVersion, SecurityPatchLevel, ManagedBy, Ownership, Compliance,
  PrimaryUser, LastCheckIn, EnrolledDate.
- Convert dates to local time. Return an empty value for dates in year 0001.

Parameter:
- Platform: All (default), Windows, Apple, Android, Mac, Linux.

Rules:
- Read-only: GET requests only.
- The only Graph permission available is DeviceManagementManagedDevices.Read.All.
- Return objects, not formatted text, so I can filter and export them.
- Stop with a clear error if sign-in or a request fails.

Explain how the script works. Do not run it until I have reviewed it.
```

Do not paste private keys, passwords or secrets into the prompt. Claude does not need them to write the script.

Before the first run, check that:

- every request uses `GET`
- requests go only to Microsoft Graph
- there is no secret or token in the file or the output
- all pages are read, not just the first one

You can also ask Claude to check its own work: *"Review this script. List every network request it makes and confirm that none of them changes data."* Treat that as a second look, not a replacement for your own.

### Option B: Use this script

Install the Microsoft module it needs:

```powershell
Install-Module Microsoft.Graph.Authentication -Scope CurrentUser
```

Save this as `C:\Scripts\get-intunedata.ps1`:

```powershell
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
```

If your organization controls which scripts may run, sign the script and store it in an approved folder. In any case, only administrators should be able to change it.

## Step 4: Test the script without Claude

Replace the three values with your own:

```powershell
$settings = @{
    TenantId       = '<your-tenant-id>'
    ClientId       = '<your-client-id>'
    CertThumbprint = '<your-certificate-thumbprint>'
}
& 'C:\Scripts\get-intunedata.ps1' @settings | Group-Object OS -NoElement
```

You should see a count for each operating system. Compare the total with the Intune admin center. Continue only when this works, because it is much easier to fix sign-in problems here than through Claude.

## Step 5: Create the Claude skill

A skill is a folder with a file named `SKILL.md`. The `description` tells Claude when to use it, and the rest tells Claude how.

Save this as `C:\Users\<you>\.claude\skills\intune-data\SKILL.md` and fill in your three values:

````markdown
---
name: intune-data
description: Read Microsoft Intune managed devices - compliance, ownership, OS version, Android patch level, model, primary user, last check-in and enrollment date. Use whenever the user asks about Intune, managed devices, phones, device compliance or who uses a device.
---

# Intune data (read-only)

Get the data only with this script:

```powershell
$settings = @{
    TenantId       = '<your-tenant-id>'
    ClientId       = '<your-client-id>'
    CertThumbprint = '<your-certificate-thumbprint>'
}
$d = & 'C:\Scripts\get-intunedata.ps1' @settings
```

Optional: `-Platform` All, Windows, Apple, Android, Mac or Linux.

## Rules
- Only read. Never try to change, sync, wipe, retire or delete a device.
- Do not write other Graph calls with this certificate.
- If the script does not return the requested data, say so.
- Run the script once per question, then filter `$d` in the same command.
- Show `PrimaryUser` only when the question needs it.

## Notes
- `LastCheckIn` and `EnrolledDate` are already in local time.
- `ManagedBy` value `configurationManagerClientMdm` means co-managed.
- `Compliance` value `configManager` means Configuration Manager evaluates it.
- A re-enrolled device can appear twice. Use the row with the latest check-in.

## Answers
- Start with a short summary, then show the device list.
- Mark devices with no check-in for more than 30 days as stale.
- Save long lists as CSV and show only the first rows.
````

You can ask Claude to write this file too: *"Create a skill called intune-data that uses C:\Scripts\get-intunedata.ps1 to answer questions about Intune devices. It must be read-only."*

## Step 6: Start asking

Start a new Claude Code session and try:

- "How many devices do we have in Intune, by operating system?"
- "Show Windows devices that are not compliant."
- "Which devices have not checked in for 30 days?"
- "Which devices were enrolled in the last 7 days?"
- "List Android phones with a security patch older than six months."
- "Who is the primary user of LAPTOP-001?"
- "Save all personal devices to a CSV file, without user names."

You can also type `/intune-data` to use the skill directly. Check the first few answers against the Intune admin center before you rely on them.

## Why it is worth doing

- **Quick answers.** You ask a question instead of building filters and exports.
- **Follow-up questions.** "Only laptops", "group by model" and "now as CSV" all work.
- **Combined data.** Claude can compare the device list with another file, such as an asset register.
- **Repeatable results.** The script and the rules stay the same each time.
- **Limited access.** The app can read devices and cannot change them.

## Security checklist

- [ ] The app has only `DeviceManagementManagedDevices.Read.All`.
- [ ] It uses a certificate, not a client secret.
- [ ] The private key cannot be exported and is not shared.
- [ ] Only administrators can change the script.
- [ ] Your organization has approved processing this data with Claude.
- [ ] Someone is responsible for renewing the certificate.

Remember that the app has its own access. Anyone who can use its private key can read the **whole** device list, whatever their own Intune role is.

## Troubleshooting

| Problem | What to check |
|---|---|
| Certificate not found | Is it installed for the same Windows user, with its private key? |
| Sign-in fails | Are the IDs correct, and is the `.cer` file uploaded to the app? |
| 403 Forbidden | Was admin consent granted for the application permission? |
| `Connect-MgGraph` is not recognized | Is the `Microsoft.Graph.Authentication` module installed? |
| Script is blocked | Does your execution or application control policy require a signature? |
| Claude does not use the skill | Is the file named `SKILL.md` in the right folder, and did you start a new session? |

## Where to go next

Start with the device list and use it for a while. When you need more, such as installed apps or compliance policy details, extend the script one step at a time and add only the permission that step requires. The same pattern of a read-only app, a small script and a skill also works for other systems with an API.
