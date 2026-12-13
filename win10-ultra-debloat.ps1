#Requires -RunAsAdministrator
# Ultra-Lightweight Windows 10 22H2 Debloat for Phone Servicing VM
# Cuts processes dramatically (~50-65) & strips built-in bloatware
# while keeping USB PnP, Driver Store, VirtIO, .NET, VC++, and Odin/MiFlash/SP Flash Tool 100% intact.

$ErrorActionPreference = "SilentlyContinue"
Write-Host "=== Ultra-Lightweight Windows 10 Debloat (Phone Service VM) ===" -ForegroundColor Cyan

# 1. Strip ALL non-essential UWP apps (keep only core runtimes, Calculator, Notepad, Settings)
Write-Host "[1/7] Removing built-in Windows bloatware apps..." -ForegroundColor Yellow
$keepPatterns = @(
  "Microsoft.VCLibs",
  "Microsoft.NET.Native",
  "Microsoft.UI.Xaml",
  "Microsoft.Services.Store.Engagement",
  "Microsoft.WindowsCalculator",
  "Microsoft.WindowsNotepad",
  "Microsoft.DesktopAppInstaller",
  "Microsoft.VP9VideoExtensions",
  "Microsoft.WebMediaExtensions"
)

Get-AppxPackage -AllUsers | Where-Object {
  $name = $_.Name
  $_.IsFramework -eq $false -and
  $_.NonRemovable -eq $false -and
  -not ($keepPatterns | Where-Object { $name -like "*$_*" })
} | ForEach-Object {
  Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction SilentlyContinue
}

Get-AppxProvisionedPackage -Online | Where-Object {
  $name = $_.DisplayName
  -not ($keepPatterns | Where-Object { $name -like "*$_*" })
} | ForEach-Object {
  Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction SilentlyContinue | Out-Null
}

# Remove Windows Store & Cortana explicitly
Get-AppxPackage -AllUsers *WindowsStore* | Remove-AppxPackage -AllUsers
Get-AppxPackage -AllUsers *549981C3F5F10* | Remove-AppxPackage -AllUsers

# 2. Completely uninstall OneDrive
Write-Host "[2/7] Uninstalling OneDrive..." -ForegroundColor Yellow
taskkill /f /im OneDrive.exe 2>$null | Out-Null
if (Test-Path "$env:SystemRoot\SysWOW64\OneDriveSetup.exe") {
  Start-Process "$env:SystemRoot\SysWOW64\OneDriveSetup.exe" "/uninstall" -Wait
} elseif (Test-Path "$env:SystemRoot\System32\OneDriveSetup.exe") {
  Start-Process "$env:SystemRoot\System32\OneDriveSetup.exe" "/uninstall" -Wait
}
Remove-Item -Path "$env:USERPROFILE\OneDrive","$env:LOCALAPPDATA\Microsoft\OneDrive","$env:PROGRAMDATA\Microsoft OneDrive" -Recurse -Force
Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" -Name "OneDrive"

# 3. Merge svchost.exe processes (cuts ~40-50 Task Manager processes on 6GB+ RAM!)
Write-Host "[3/7] Merging svchost.exe (reducing Task Manager process count)..." -ForegroundColor Yellow
Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control" -Name "SvcHostSplitThresholdInKB" -Value 67108864 -Type DWord -Force

# 4. Disable unnecessary background services (keeps PlugPlay, DeviceInstall, USB, Network, Audio, VirtIO, msiserver)
Write-Host "[4/7] Disabling heavy & unused background services..." -ForegroundColor Yellow
$services = @(
  "DiagTrack","dmwappushservice","diagsvc","DPS","WdiServiceHost","WdiSystemHost",
  "WerSvc","PcaSvc","WSearch","SysMain","Spooler","Fax","bthserv","BTAGService",
  "PhoneSvc","WbioSrvc","MapsBroker","lfsvc","SEMgrSvc","WalletService",
  "TabletInputService","SensorService","SensrSvc","SensorDataService",
  "XblAuthManager","XblGameSave","XboxGipSvc","XboxNetApiSvc",
  "CDPSvc","WpnService","RetailDemo","wisvc","RemoteRegistry","TrkWks",
  "DoSvc","wuauserv","UsoSvc","BITS","edgeupdate","edgeupdatem","MicrosoftEdgeElevationService",
  "OneSyncSvc","CDPUserSvc","WpnUserService","UnistoreSvc","UserDataSvc",
  "MessagingService","PimIndexMaintenanceSvc","DevicesFlowUserSvc","PrintWorkflowUserSvc",
  "BcastDVRUserService","CaptureService","cbdhsvc","ConsentUxUserSvc"
)
foreach ($svc in $services) {
  Stop-Service -Name $svc -Force
  Set-Service -Name $svc -StartupType Disabled
  $regPath = "HKLM:\SYSTEM\CurrentControlSet\Services\$svc"
  if (Test-Path $regPath) {
    Set-ItemProperty -Path $regPath -Name "Start" -Value 4 -Type DWord -Force
  }
}

# Also disable per-user suffixed instances
Get-Service | Where-Object {
  $_.Name -match "^(OneSyncSvc|CDPUserSvc|WpnUserService|UnistoreSvc|UserDataSvc|MessagingService|PimIndexMaintenanceSvc|BcastDVRUserService|CaptureService)_"
} | ForEach-Object {
  Stop-Service -Name $_.Name -Force
  $p = "HKLM:\SYSTEM\CurrentControlSet\Services\$($_.Name)"
  if (Test-Path $p) { Set-ItemProperty -Path $p -Name "Start" -Value 4 -Type DWord -Force }
}

# 5. Disable telemetry, feedback & updater scheduled tasks
Write-Host "[5/7] Disabling telemetry & background scheduled tasks..." -ForegroundColor Yellow
$taskPaths = @(
  "\Microsoft\Windows\Application Experience\",
  "\Microsoft\Windows\Customer Experience Improvement Program\",
  "\Microsoft\Windows\Feedback\Siuf\",
  "\Microsoft\Windows\Maps\",
  "\Microsoft\Windows\Windows Error Reporting\",
  "\Microsoft\Windows\WindowsUpdate\",
  "\Microsoft\Windows\UpdateOrchestrator\"
)
foreach ($tp in $taskPaths) {
  Get-ScheduledTask -TaskPath $tp | Disable-ScheduledTask | Out-Null
}

# 6. Disable Windows Defender / Security overhead + Registry debloat + clean Taskbar
Write-Host "[6/7] Applying Defender, Telemetry, Edge, Visual FX & Taskbar tweaks..." -ForegroundColor Yellow
try {
  Set-MpPreference -DisableRealtimeMonitoring $true
  Set-MpPreference -DisableBehaviorMonitoring $true
  Set-MpPreference -DisableBlockAtFirstSeen $true
  Set-MpPreference -DisableIOAVProtection $true
  Set-MpPreference -DisableScriptScanning $true
  Set-MpPreference -SubmitSamplesConsent 2
  Set-MpPreference -MAPSReporting 0
  Add-MpPreference -ExclusionPath "C:\"
} catch {}

$regTweaks = @(
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender"; Name="DisableAntiSpyware"; Val=1 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection"; Name="DisableRealtimeMonitoring"; Val=1 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection"; Name="DisableBehaviorMonitoring"; Val=1 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection"; Name="DisableOnAccessProtection"; Val=1 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection"; Name="DisableScanOnRealtimeEnable"; Val=1 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet"; Name="SpynetReporting"; Val=0 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet"; Name="SubmitSamplesConsent"; Val=2 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\System"; Name="EnableSmartScreen"; Val=0 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"; Name="AllowTelemetry"; Val=0 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search"; Name="AllowCortana"; Val=0 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds"; Name="EnableFeeds"; Val=0 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent"; Name="DisableWindowsConsumerFeatures"; Val=1 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent"; Name="DisableSoftLanding"; Val=1 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"; Name="NoAutoUpdate"; Val=1 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Edge"; Name="StartupBoostEnabled"; Val=0 },
  @{ Path="HKLM:\SOFTWARE\Policies\Microsoft\Edge"; Name="BackgroundModeEnabled"; Val=0 },
  @{ Path="HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer"; Name="HideSCAMeetNow"; Val=1 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Feeds"; Name="ShellFeedsTaskbarViewMode"; Val=2 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search"; Name="SearchboxTaskbarMode"; Val=0 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="ShowTaskViewButton"; Val=0 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="ShowCortanaButton"; Val=0 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name="HideFileExt"; Val=0 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced\People"; Name="PeopleBand"; Val=0 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize"; Name="EnableTransparency"; Val=0 },
  @{ Path="HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects"; Name="VisualFXSetting"; Val=2 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications"; Name="GlobalUserDisabled"; Val=1 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SubscribedContent-338388Enabled"; Val=0 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SubscribedContent-338389Enabled"; Val=0 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name="SystemPaneSuggestionsEnabled"; Val=0 },
  @{ Path="HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR"; Name="AppCaptureEnabled"; Val=0 },
  @{ Path="HKCU:\System\GameConfigStore"; Name="GameDVR_Enabled"; Val=0 }
)
foreach ($t in $regTweaks) {
  if (!(Test-Path $t.Path)) { New-Item -Path $t.Path -Force | Out-Null }
  Set-ItemProperty -Path $t.Path -Name $t.Name -Value $t.Val -Type DWord -Force
}

Remove-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" -Name "SecurityHealth"

# 7. Power & Disk cleanup
Write-Host "[7/7] Turning off Hibernation & setting High Performance..." -ForegroundColor Yellow
powercfg -h off
powercfg -setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c

Write-Host ""
Write-Host "=== BERES! Restart Windows 10 VM sekarang, lalu cek Task Manager! ===" -ForegroundColor Green
