param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [switch]$SkipDownload,
    [switch]$Force
)
# Prepares the final test stage: downloads HWiNFO (portable), PresentMon and LatencyMon installer
# into _pc_audit/tools/, creates _pc_audit/logs/, and writes simple step-by-step instructions.
# It never runs the downloaded tools. The user runs them manually and saves logs.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

$toolsDir = Join-Path $OutDir 'tools'
$logsDir = Join-Path $OutDir 'logs'
New-Item -ItemType Directory -Path $toolsDir -Force | Out-Null
New-Item -ItemType Directory -Path $logsDir -Force | Out-Null
$manifest = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { Write-Output $s }
function Add-Manifest([string]$s) { $manifest.Add($s) }
function Get-SignatureInfo([string]$path) {
    try {
        $sig = Get-AuthenticodeSignature -LiteralPath $path
        $signer = ''
        if ($sig.SignerCertificate) { $signer = [string]$sig.SignerCertificate.Subject }
        return ([string]$sig.Status + ' | ' + $signer)
    } catch { return 'UNVERIFIED' }
}
function Save-Download([string]$url, [string]$dest) {
    $dir = Split-Path -Parent $dest
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if ((Test-Path -LiteralPath $dest) -and -not $Force) {
        if ((Get-Item -LiteralPath $dest).Length -gt 1024) { return $true }
        Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
    }
    try {
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -UserAgent 'Mozilla/5.0' -TimeoutSec 300
        if (-not (Test-Path -LiteralPath $dest)) { return $false }
        $len = (Get-Item -LiteralPath $dest).Length
        if ($len -le 1024) { Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue; return $false }
        return $true
    } catch {
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue }
        return $false
    }
}
function Expand-SafeZip([string]$zip, [string]$destDir) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $fullDest = [IO.Path]::GetFullPath($destDir)
    if (-not (Test-Path -LiteralPath $fullDest)) { New-Item -ItemType Directory -Path $fullDest -Force | Out-Null }
    $archive = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        foreach ($entry in $archive.Entries) {
            $target = [IO.Path]::GetFullPath([IO.Path]::Combine($fullDest, $entry.FullName))
            if (-not $target.StartsWith($fullDest, [StringComparison]::OrdinalIgnoreCase)) {
                throw 'Unsafe path inside zip archive'
            }
        }
    } finally {
        $archive.Dispose()
    }
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $fullDest)
}

$hwiExe = $null
$pmExe = $null
$lmExe = $null
$hwiStatus = 'not downloaded'
$pmStatus = 'not downloaded'
$lmStatus = 'not downloaded'
$hwiUrl = 'https://www.hwinfo.com/download/'
$pmUrl = 'https://github.com/GameTechDev/PresentMon/releases'
$lmUrl = 'https://www.resplendence.com/download/LatencyMon.exe'

$hwiDir = Join-Path $toolsDir 'hwinfo'
$pmDir = Join-Path $toolsDir 'presentmon'
$lmDir = Join-Path $toolsDir 'latencymon'

if (-not $SkipDownload) {
    # ---- HWiNFO portable zip ----
    try {
        $existing = @(Get-ChildItem -LiteralPath $hwiDir -Recurse -Filter 'HWiNFO64.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($existing.Count -gt 0 -and -not $Force) {
            $hwiExe = $existing[0].FullName
            $hwiStatus = 'already downloaded'
        } else {
            try {
                $page = Invoke-WebRequest -Uri 'https://www.hwinfo.com/download/' -UseBasicParsing -UserAgent 'Mozilla/5.0' -TimeoutSec 60
                $m = [regex]::Match([string]$page.Content, 'https://www\.hwinfo\.com/files/hwi_\d+\.zip')
                if ($m.Success) { $hwiUrl = $m.Value } else { $hwiUrl = 'https://www.hwinfo.com/files/hwi_870.zip' }
            } catch {
                $hwiUrl = 'https://www.hwinfo.com/files/hwi_870.zip'
            }
            $zipName = [IO.Path]::GetFileName(([Uri]$hwiUrl).AbsolutePath)
            $zipPath = Join-Path $hwiDir $zipName
            $ok = Save-Download $hwiUrl $zipPath
            if (-not $ok) {
                # www.hwinfo.com is behind a browser challenge; sac.sk is the official mirror listed on the HWiNFO download page.
                $mirror = 'https://www.sac.sk/download/utildiag/' + $zipName
                if (Save-Download $mirror $zipPath) { $hwiUrl = $mirror; $ok = $true }
            }
            if ($ok) {
                $extractDir = Join-Path $hwiDir ([IO.Path]::GetFileNameWithoutExtension($zipName))
                Expand-SafeZip $zipPath $extractDir
                $exe = @(Get-ChildItem -LiteralPath $extractDir -Recurse -Filter 'HWiNFO64.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
                if ($exe.Count -eq 0) { $exe = @(Get-ChildItem -LiteralPath $extractDir -Recurse -Filter 'HWiNFO32.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1) }
                if ($exe.Count -gt 0) {
                    $hwiExe = $exe[0].FullName
                    $hwiStatus = 'ready'
                } else { $hwiStatus = 'downloaded but exe not found in zip' }
            } else { $hwiStatus = 'download failed' }
        }
    } catch { $hwiStatus = 'error: ' + $_.Exception.Message }

    # ---- PresentMon (GitHub release) ----
    try {
        $existing = @(Get-ChildItem -LiteralPath $pmDir -Recurse -Filter 'PresentMon*.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($existing.Count -gt 0 -and -not $Force) {
            $pmExe = $existing[0].FullName
            $pmStatus = 'already downloaded'
        } else {
            $assetUrl = ''
            $assetName = ''
            try {
                $headers = @{ 'User-Agent' = 'pc-gaming-audit' }
                $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/GameTechDev/PresentMon/releases/latest' -Headers $headers -TimeoutSec 60
                $asset = $rel.assets | Where-Object { $_.name -match '(?i)PresentMon.*x64.*\.exe$' } | Select-Object -First 1
                if (-not $asset) { $asset = $rel.assets | Where-Object { $_.name -match '(?i)PresentMon.*\.zip$' } | Select-Object -First 1 }
                if ($asset) { $assetUrl = [string]$asset.browser_download_url; $assetName = [string]$asset.name }
            } catch { }
            if (-not $assetUrl) {
                $assetName = 'PresentMon-2.6.1-x64.exe'
                $assetUrl = 'https://github.com/GameTechDev/PresentMon/releases/download/v2.6.1/' + $assetName
            }
            if ($assetUrl) { $pmUrl = $assetUrl }
            $dest = Join-Path $pmDir $assetName
            if (Save-Download $assetUrl $dest) {
                if ($dest -match '(?i)\.zip$') {
                    $extractDir = Join-Path $pmDir ([IO.Path]::GetFileNameWithoutExtension($assetName))
                    Expand-SafeZip $dest $extractDir
                    $exe = @(Get-ChildItem -LiteralPath $extractDir -Recurse -Filter 'PresentMon*.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
                    if ($exe.Count -gt 0) { $pmExe = $exe[0].FullName; $pmStatus = 'ready' } else { $pmStatus = 'downloaded but exe not found in zip' }
                } else {
                    $pmExe = $dest
                    $pmStatus = 'ready'
                }
            } else { $pmStatus = 'download failed' }
        }
    } catch { $pmStatus = 'error: ' + $_.Exception.Message }

    # ---- LatencyMon installer ----
    try {
        $existing = @(Get-ChildItem -LiteralPath $lmDir -Filter 'LatencyMon*.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($existing.Count -gt 0 -and -not $Force) {
            $lmExe = $existing[0].FullName
            $lmStatus = 'already downloaded'
        } else {
            $dest = Join-Path $lmDir 'LatencyMon.exe'
            if (Save-Download $lmUrl $dest) {
                $lmExe = $dest
                $lmStatus = 'ready (installer - user installs it manually)'
            } else { $lmStatus = 'download failed' }
        }
    } catch { $lmStatus = 'error: ' + $_.Exception.Message }
} else {
    $hwiStatus = 'skipped (-SkipDownload)'
    $pmStatus = 'skipped (-SkipDownload)'
    $lmStatus = 'skipped (-SkipDownload)'
}

Add-Manifest ('checked_at=' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' | tools_dir=' + $toolsDir + ' | logs_dir=' + $logsDir)
Add-Manifest ('hwinfo_zip_url=' + $hwiUrl + ' | status=' + $hwiStatus + ' | exe=' + [string]$hwiExe)
if ($hwiExe) {
    $fi = Get-Item -LiteralPath $hwiExe
    Add-Manifest ('  bytes=' + $fi.Length + ' | sha256=' + (Get-FileHash -LiteralPath $hwiExe -Algorithm SHA256).Hash + ' | signature=' + (Get-SignatureInfo $hwiExe))
}
Add-Manifest ('presentmon_url=' + $pmUrl + ' | status=' + $pmStatus + ' | exe=' + [string]$pmExe)
if ($pmExe) {
    $fi = Get-Item -LiteralPath $pmExe
    Add-Manifest ('  bytes=' + $fi.Length + ' | sha256=' + (Get-FileHash -LiteralPath $pmExe -Algorithm SHA256).Hash + ' | signature=' + (Get-SignatureInfo $pmExe))
}
Add-Manifest ('latencymon_url=' + $lmUrl + ' | status=' + $lmStatus + ' | exe=' + [string]$lmExe)
if ($lmExe) {
    $fi = Get-Item -LiteralPath $lmExe
    Add-Manifest ('  bytes=' + $fi.Length + ' | sha256=' + (Get-FileHash -LiteralPath $lmExe -Algorithm SHA256).Hash + ' | signature=' + (Get-SignatureInfo $lmExe))
}
$manifestPath = Join-Path $toolsDir 'tools_manifest.txt'
Set-Content -LiteralPath $manifestPath -Value $manifest -Encoding UTF8

# Simple English instructions; the assistant must translate them into the user's language.
$ins = New-Object 'System.Collections.Generic.List[string]'
$ins.Add('FINAL TEST INSTRUCTIONS (simple steps)')
$ins.Add('=======================================')
$ins.Add('The tools are in this folder: ' + $toolsDir)
$ins.Add('Save all test logs into this folder: ' + $logsDir)
$ins.Add('Nothing was installed or started automatically. Run the tests when your PC is ready.')
$ins.Add('')
$ins.Add('TEST 1 - TEMPERATURES, CLOCKS, FANS (HWiNFO)')
if ($hwiExe) {
    $ins.Add('  Program: ' + $hwiExe)
    $ins.Add('  1. Double-click HWiNFO64.exe (if Windows asks for administrator rights, click Yes).')
    $ins.Add('  2. In the first window choose "Sensors-only" and click Start.')
    $ins.Add('  3. In the sensor window click the "Start logging" button (a small log/play icon) and save the file as: ' + (Join-Path $logsDir 'hwinfo.csv'))
    $ins.Add('  4. Start your game and play normally for 10-15 minutes.')
    $ins.Add('  5. Close the game, go back to HWiNFO and click "Stop logging". Close HWiNFO.')
} else {
    $ins.Add('  HWiNFO was not downloaded automatically. Open the official page: https://www.hwinfo.com/download/')
    $ins.Add('  Download the portable ZIP, unpack it into: ' + $hwiDir)
    $ins.Add('  Then repeat the steps: run HWiNFO64.exe > Sensors-only > Start > Start logging > save as ' + (Join-Path $logsDir 'hwinfo.csv') + ' > play 10-15 minutes > Stop logging.')
}
$ins.Add('')
$ins.Add('TEST 2 - SMOOTHNESS, 1% LOW, STUTTERS (PresentMon)')
if ($pmExe) {
    $ins.Add('  Program: ' + $pmExe)
    $ins.Add('  1. Start your game first and leave it running in the foreground.')
    $ins.Add('  2. Double-click PresentMon (if Windows asks for administrator rights, click Yes).')
    $ins.Add('  3. Choose your game in the list and click Capture / Start.')
    $ins.Add('  4. Play normally for 10-15 minutes, then stop the capture.')
    $ins.Add('  5. Save the CSV file as: ' + (Join-Path $logsDir 'presentmon.csv'))
    $ins.Add('  6. Close PresentMon.')
} else {
    $ins.Add('  PresentMon was not downloaded automatically. Open the official page: https://github.com/GameTechDev/PresentMon/releases')
    $ins.Add('  Download the Windows x64 file and put it into: ' + $pmDir)
    $ins.Add('  Then repeat the steps: start the game > run PresentMon > choose the game > Capture > play 10-15 minutes > stop > save as ' + (Join-Path $logsDir 'presentmon.csv'))
}
$ins.Add('')
$ins.Add('TEST 3 - DRIVER / SYSTEM DELAYS (LatencyMon; input-lag proxy, not true click-to-screen latency)')
if ($lmExe) {
    $ins.Add('  Installer: ' + $lmExe)
    $ins.Add('  1. Double-click LatencyMon.exe to install it (follow the installer windows).')
    $ins.Add('  2. Open LatencyMon from the Start menu (right-click > Run as administrator).')
    $ins.Add('  3. Click the green Start button and use the PC or play the game for 10-15 minutes.')
    $ins.Add('  4. Click Stop, then File > Save Report and save the report as: ' + (Join-Path $logsDir 'latencymon.txt') + ' (or .html).')
    $ins.Add('  5. Close LatencyMon.')
} else {
    $ins.Add('  LatencyMon was not downloaded automatically. Official page: https://www.resplendence.com/latencymon')
    $ins.Add('  Download and install it manually, then: run as administrator > Start > play 10-15 minutes > Stop > File > Save Report > save into ' + $logsDir)
}
$ins.Add('')
$ins.Add('IMPORTANT')
$ins.Add('- Run one test at a time (do not run HWiNFO, PresentMon and LatencyMon capture all at once).')
$ins.Add('- Real input lag (mouse click to screen) cannot be measured by these programs.')
$ins.Add('  LatencyMon shows driver/system delays; PresentMon shows frame smoothness and stutters; HWiNFO shows temperatures and clocks.')
$ins.Add('- When all files are saved into ' + $logsDir + ', tell the assistant: "tests are done".')
$ins.Add('  The assistant will run the analysis scripts and explain the result in simple words.')
$insPath = Join-Path $toolsDir 'README_HOW_TO_RUN.txt'
Set-Content -LiteralPath $insPath -Value $ins -Encoding UTF8
Set-Content -LiteralPath (Join-Path $logsDir 'PUT_LOGS_HERE.txt') -Value @('Save test logs here: hwinfo.csv, presentmon.csv, latencymon.txt') -Encoding UTF8

W ('tools_dir=' + $toolsDir)
W ('logs_dir=' + $logsDir)
W ('hwinfo=' + $hwiStatus + ' | exe=' + [string]$hwiExe)
W ('presentmon=' + $pmStatus + ' | exe=' + [string]$pmExe)
W ('latencymon=' + $lmStatus + ' | exe=' + [string]$lmExe)
W ('instructions=' + $insPath)
W ('manifest=' + $manifestPath)
