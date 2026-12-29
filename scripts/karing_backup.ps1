param(
    [string]$OutRoot = (Join-Path (Get-Location) '_pc_audit'),
    [string]$KaringDir = ''
)
# Makes a backup of Karing configs, proxy registry key and network state.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'karing_common.ps1')
$dir = Find-KaringDir -Hint $KaringDir
if (-not $dir) { throw 'Karing config dir not found.' }
$bk = Backup-Karing -KaringDir $dir -OutRoot $OutRoot
Write-Output $bk
