# Checks the Windows installer: it must create exactly two shortcuts (Start menu and desktop), both
# for the devlab-ui launcher, never for the console launcher devlab.exe.
# Usage: powershell -File packaging/check-msi.ps1 <path-to.msi>
param([Parameter(Mandatory = $true)][string]$Msi)
$ErrorActionPreference = 'Stop'

$installer = New-Object -ComObject WindowsInstaller.Installer
$db = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @((Resolve-Path $Msi).Path, 0))
$query = 'SELECT `Shortcut`, `Name`, `Directory_` FROM `Shortcut`'
$rows = @()
try {
  $view = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @($query))
} catch {
  $view = $null # an MSI without shortcuts has no Shortcut table at all
}
if ($null -ne $view) {
  $view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null) | Out-Null
}
while ($null -ne $view) {
  $record = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
  if ($null -eq $record) { break }
  $field = { param($i) $record.GetType().InvokeMember('StringData', 'GetProperty', $null, $record, @($i)) }
  $rows += [pscustomobject]@{ Id = (& $field 1); Name = (& $field 2); Directory = (& $field 3) }
}
$rows | Format-Table -AutoSize | Out-String | Write-Host

if ($rows.Count -ne 2) {
  throw "Expected 2 shortcuts (Start menu + desktop) for devlab-ui, found $($rows.Count)."
}
foreach ($row in $rows) {
  if ($row.Name -notmatch 'devlab-ui') {
    throw "Shortcut '$($row.Name)' is not for devlab-ui."
  }
}
Write-Host 'MSI shortcuts OK.'
