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
