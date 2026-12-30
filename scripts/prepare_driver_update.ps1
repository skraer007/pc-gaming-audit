param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [Parameter(Mandatory=$true)][string]$Name,
    [Parameter(Mandatory=$true)][string]$Url,
    [string]$Provider = '',
    [string]$Device = '',
    [string]$SilentArgs = '',
    [int]$TimeoutMinutes = 20,
    [switch]$Install,
    [switch]$Silent,
    [switch]$CreateRestorePoint
)
# Downloads a driver installer from an official vendor URL into _pc_audit/drivers/,
# writes simple installation instructions, and (only with -Install) runs it.
# Default behavior is download only: nothing is executed.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

function W([string]$s) { Write-Output $s }
function Get-SafeName([string]$s) {
    $r = ($s -replace '[\\/:*?"<>|\s]+', '_').Trim('_')
    if (-not $r) { $r = 'driver' }
    if ($r.Length -gt 60) { $r = $r.Substring(0, 60) }
    return $r
}
function Test-Elevated {
    try { return (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { return $false }
}
function Test-OfficialHost([string]$hostName) {
    $h = $hostName.ToLowerInvariant()
    $ok = @('nvidia.com','www.nvidia.com','download.nvidia.com','international.download.nvidia.com','amd.com','www.amd.com','drivers.amd.com','intel.com','www.intel.com','downloadmirror.intel.com','microsoft.com','www.microsoft.com','catalog.update.microsoft.com','realtek.com','www.realtek.com','msi.com','www.msi.com','asus.com','www.asus.com','gigabyte.com','www.gigabyte.com','asrock.com','www.asrock.com','lenovo.com','pcsupport.lenovo.com','hp.com','support.hp.com','dell.com','www.dell.com','acer.com','www.acer.com')
    foreach ($d in $ok) {
        if ($h -eq $d -or $h.EndsWith('.' + $d)) { return $true }
    }
    return $false
}
function Test-RebootPending {
    try {
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { return $true }
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { return $true }
        $sm = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction SilentlyContinue
        if ($sm -and $sm.PSObject.Properties['PendingFileRenameOperations'] -and $sm.PendingFileRenameOperations) { return $true }
    } catch { }
    return $false
}

$u = $null
try { $u = [Uri]$Url } catch { throw ('Invalid URL: ' + $Url) }
if ($u.Scheme -notin @('http', 'https')) { throw ('Only http/https URLs are allowed: ' + $Url) }

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$folder = Join-Path (Join-Path $OutDir 'drivers') ($stamp + '_' + (Get-SafeName $Name))
New-Item -ItemType Directory -Path $folder -Force | Out-Null

$fileName = [IO.Path]::GetFileName($u.AbsolutePath)
if (-not $fileName) { $fileName = 'installer.exe' }
$fileName = ($fileName -replace '[\\/:*?"<>|]', '_')
$dest = Join-Path $folder $fileName

W ('driver=' + $Name)
if ($Device) { W ('device=' + $Device) }
if ($Provider) { W ('provider=' + $Provider) }
W ('url=' + $Url)
if (-not (Test-OfficialHost $u.Host)) {
    W ('WARNING: host ' + $u.Host + ' is not in the built-in official vendor list. Verify the link is official before installing.')
}

W ('downloading to ' + $dest)
$ProgressPreference = 'SilentlyContinue'
Invoke-WebRequest -Uri $Url -OutFile $dest -UseBasicParsing -UserAgent 'Mozilla/5.0' -TimeoutSec 300
if (-not (Test-Path -LiteralPath $dest)) { throw ('Download failed: file not found after download: ' + $dest) }
$fi = Get-Item -LiteralPath $dest
if ($fi.Length -lt 1024) { throw ('Downloaded file is suspiciously small (' + $fi.Length + ' bytes): ' + $dest) }
$hash = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
$sigStatus = 'UNVERIFIED'
$signer = ''
try {
    $sig = Get-AuthenticodeSignature -LiteralPath $dest
    $sigStatus = [string]$sig.Status
    if ($sig.SignerCertificate) { $signer = [string]$sig.SignerCertificate.Subject }
} catch { }
W ('downloaded=' + $dest + ' | bytes=' + $fi.Length + ' | sha256=' + $hash)
W ('signature=' + $sigStatus + ' | signer=' + $signer)

$isMsi = ($fi.Extension -match '(?i)^\.msi$')
$manualCmd = ''
if ($isMsi) { $manualCmd = 'msiexec /i "' + $dest + '"' }
else { $manualCmd = '"' + $dest + '"' }

$silentCmd = ''
if ($SilentArgs) {
    if ($isMsi) { $silentCmd = 'msiexec /i "' + $dest + '" ' + $SilentArgs }
    else { $silentCmd = '"' + $dest + '" ' + $SilentArgs }
}

$readme = New-Object 'System.Collections.Generic.List[string]'
$readme.Add('DRIVER UPDATE - SIMPLE INSTRUCTIONS')
$readme.Add('=====================================')
$readme.Add('')
$readme.Add('What this is: ' + $Name)
if ($Device) { $readme.Add('For device: ' + $Device) }
if ($Provider) { $readme.Add('Publisher: ' + $Provider) }
$readme.Add('Downloaded file: ' + $dest)
$readme.Add('File size: ' + [math]::Round($fi.Length / 1MB, 2) + ' MB')
$readme.Add('Digital signature: ' + $sigStatus + $(if ($signer) { ' (' + $signer + ')' } else { '' }))
$readme.Add('')
$readme.Add('BEFORE YOU START')
$readme.Add('- Save your work and close games/apps. The PC will likely need a restart.')
$readme.Add('- Laptop: keep it plugged in. Desktop: do not turn off the power.')
$readme.Add('- Close any program that shows the old driver version (for example a GPU control panel).')
$readme.Add('')
$readme.Add('OPTION 1 - INSTALL YOURSELF (recommended for beginners)')
$readme.Add('1. Open this folder: ' + $folder)
$readme.Add('2. Double-click: ' + $fileName)
if ($isMsi) { $readme.Add('   If it does not open by double-click: right-click the file and choose Install, or run: ' + $manualCmd) }
$readme.Add('3. Follow the windows on screen and click Next / Install / Agree where asked.')
$readme.Add('4. If the screen blinks, turns black for a few seconds, or the resolution changes during a graphics driver install - this is normal. Wait, do not press the power button.')
$readme.Add('5. Restart the PC when the installer asks (or right after it finishes).')
$readme.Add('6. After restart, the skill will run the driver check again to confirm the new version.')
$readme.Add('')
$readme.Add('OPTION 2 - SILENT INSTALL (advanced; only if the vendor supports it)')
if ($silentCmd) {
    $readme.Add('Command: ' + $silentCmd)
    $readme.Add('Note: some installers still show a window or ask a question. If a window appears, finish it manually.')
    $readme.Add('The skill can run this for you only after your explicit confirmation.')
} else {
    $readme.Add('No silent arguments are configured for this installer. Run it manually using Option 1.')
    $readme.Add('Some vendor installers do not support silent mode or still pop up a window.')
}
$readme.Add('')
$readme.Add('IF SOMETHING GOES WRONG (ROLLBACK)')
$readme.Add('- Open Device Manager (right-click the Start button > Device Manager).')
$readme.Add('- Find the device, right-click it > Properties > Driver tab > Roll back driver (if available).')
$readme.Add('- If rollback is unavailable, install the previous driver version from the vendor site.')
$readme.Add('- Restart the PC after rollback.')
$readme.Add('')
$readme.Add('Downloaded at: ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
$readme.Add('SHA256: ' + $hash)
$readme.Add('Source URL: ' + $Url)
$readmePath = Join-Path $folder 'README_INSTALL.txt'
Set-Content -LiteralPath $readmePath -Value $readme -Encoding UTF8
W ('readme=' + $readmePath)

if (-not $Install) {
    W 'mode=download_only | nothing was installed'
    W ('next: open the folder, double-click ' + $fileName + ', follow README_INSTALL.txt, then restart the PC')
    W ('manual_command=' + $manualCmd)
    if ($silentCmd) { W ('silent_command=' + $silentCmd) }
    exit 0
}

# ---- install mode (explicit -Install) ----
if (-not (Test-Elevated)) {
    throw 'Administrator rights are required to install a driver. Run this script from an elevated PowerShell, or install manually by double-clicking the file.'
}
if ($Silent -and -not $SilentArgs) {
    W 'WARNING: -Silent was requested but no -SilentArgs were provided; the installer may show a window. Continuing.'
}
$backupDir = Join-Path $OutDir ('backup_' + (Get-Date -Format 'yyyyMMdd'))
New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
$beforeCsv = Join-Path $backupDir ('drivers_before_' + $stamp + '.csv')
try {
    Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceName -and $_.DriverVersion } |
        Select-Object DeviceClass, DeviceName, DriverVersion, DriverDate, DriverProviderName, InfName, DeviceID |
        Export-Csv -LiteralPath $beforeCsv -NoTypeInformation -Encoding UTF8
    W ('backup=' + $beforeCsv)
} catch { W 'WARNING: could not save driver list backup' }

if ($CreateRestorePoint) {
    try {
        Checkpoint-Computer -Description ('pc-gaming-audit driver: ' + $Name) -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        W 'restore_point=created'
    } catch {
        W ('WARNING: restore point was not created: ' + $_.Exception.Message)
    }
}

$startFile = $dest
$startArgs = ''
$mode = 'manual_gui'
if ($isMsi) {
    $startFile = 'msiexec.exe'
    $startArgs = '/i "' + $dest + '"'
    if ($Silent -and $SilentArgs) { $startArgs += ' ' + $SilentArgs; $mode = 'silent' }
} elseif ($Silent) {
    $startArgs = $SilentArgs
    if ($SilentArgs) { $mode = 'silent' } else { $mode = 'manual_gui_no_args' }
}

W ('mode=' + $mode + ' | launching=' + $startFile + ' ' + $startArgs)
$sw = [Diagnostics.Stopwatch]::StartNew()
$p = Start-Process -FilePath $startFile -ArgumentList $startArgs -PassThru
$exitCode = 'RUNNING_TIMEOUT'
while (-not $p.HasExited -and $sw.Elapsed.TotalMinutes -lt $TimeoutMinutes) {
    Start-Sleep -Seconds 2
}
if ($p.HasExited) { $exitCode = [string]$p.ExitCode }
$reboot = Test-RebootPending
$log = New-Object 'System.Collections.Generic.List[string]'
$log.Add('installed_at=' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
$log.Add('driver=' + $Name + ' | version_source=' + $Url)
$log.Add('file=' + $dest)
$log.Add('mode=' + $mode + ' | args=' + $startArgs)
$log.Add('exit_code=' + $exitCode + ' | waited_seconds=' + [int]$sw.Elapsed.TotalSeconds + ' | timeout_minutes=' + $TimeoutMinutes)
$log.Add('reboot_pending=' + $reboot)
$log.Add('backup=' + $beforeCsv)
$log.Add('sha256=' + $hash + ' | signature=' + $sigStatus + ' | signer=' + $signer)
$logPath = Join-Path $folder 'install_log.txt'
Set-Content -LiteralPath $logPath -Value $log -Encoding UTF8
W ('install_log=' + $logPath)
W ('exit_code=' + $exitCode + ' | reboot_pending=' + $reboot)
if ($exitCode -eq 'RUNNING_TIMEOUT') {
    W ('the installer is still open or running after ' + $TimeoutMinutes + ' minutes. Finish the installer window yourself, then restart the PC.')
} elseif ($exitCode -eq '0' -or $exitCode -eq '3010') {
    W 'installer finished. Restart the PC before checking the driver version.'
} else {
    W ('installer returned a non-zero code (' + $exitCode + '). It may have been cancelled or may need manual steps; check the installer window/log, then verify the version with audit_drivers.ps1.')
}
