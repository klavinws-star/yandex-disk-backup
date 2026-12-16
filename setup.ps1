$ErrorActionPreference='Stop'
$base=$PSScriptRoot
$rc=Join-Path $base 'rclone.exe'
if(!(Test-Path -LiteralPath $rc)){
  Write-Host 'Downloading rclone from the official distribution...'
  $zip=Join-Path $base 'rclone-download.zip'
  curl.exe -fLsS --retry 2 'https://downloads.rclone.org/rclone-current-windows-amd64.zip' -o $zip
  if($LASTEXITCODE -ne 0){throw 'rclone download failed'}
  $extract=Join-Path $base 'portable'
  Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
  $exe=Get-ChildItem -LiteralPath $extract -Recurse -Filter rclone.exe | Select-Object -First 1
  if(!$exe){throw 'rclone executable missing'}
  Copy-Item -LiteralPath $exe.FullName -Destination $rc
}
& $rc version
if($LASTEXITCODE -ne 0){throw 'rclone failed to start'}
$icon=Join-Path $base 'assets\cloudvault.ico'
& (Join-Path $base 'assets\make-icon.ps1') -OutputPath $icon
$desktop=[Environment]::GetFolderPath('Desktop')
$w=New-Object -ComObject WScript.Shell
$l=$w.CreateShortcut((Join-Path $desktop 'CloudVault - Yandex Disk.lnk'))
$l.TargetPath=Join-Path $base 'OPEN_CLOUDVAULT.cmd'
$l.WorkingDirectory=$base
$l.IconLocation=$icon+',0'
$l.Description='Lossless streaming cloud backup'
$l.Save()
Write-Host 'Ready. Open CloudVault - Yandex Disk on your desktop.'
