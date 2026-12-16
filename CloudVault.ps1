# CloudVault desktop launcher (Windows PowerShell 5.1)
param([switch]$SelfTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$base=$PSScriptRoot
$rc=Join-Path $base 'rclone.exe'
$cfg=Join-Path $base 'rclone.conf'
$default=Join-Path $base 'archives'
$navy=[Drawing.ColorTranslator]::FromHtml('#10233B')
$panel=[Drawing.ColorTranslator]::FromHtml('#1A3452')
$mint=[Drawing.ColorTranslator]::FromHtml('#7FE1D1')
$white=[Drawing.ColorTranslator]::FromHtml('#EFF6FF')
$muted=[Drawing.ColorTranslator]::FromHtml('#AAC1D9')
$form=New-Object Windows.Forms.Form
$form.Text='CloudVault | Яндекс Диск'
$form.StartPosition='CenterScreen'
$form.ClientSize=[Drawing.Size]::new(760,620)
$form.MinimumSize=[Drawing.Size]::new(776,659)
$form.BackColor=$navy
$form.ForeColor=$white
$form.Font=[Drawing.Font]::new('Segoe UI',10)
$form.AutoScaleMode='Dpi'
$ico=Join-Path $base 'assets\cloudvault.ico'
if(Test-Path $ico){$form.Icon=[Drawing.Icon]::new($ico)}
function Label($t,$x,$y,$w,$h,$size=10,$bold=$false){
  $c=New-Object Windows.Forms.Label
  $c.Text=$t;$c.Location=[Drawing.Point]::new($x,$y);$c.Size=[Drawing.Size]::new($w,$h)
  $c.ForeColor=$white
  $c.Font=[Drawing.Font]::new('Segoe UI',$size, $(if($bold){[Drawing.FontStyle]::Bold}else{[Drawing.FontStyle]::Regular}))
  $form.Controls.Add($c);$c
}
function Button($t,$x,$y,$w,$h,$primary=$false){
  $c=New-Object Windows.Forms.Button
  $c.Text=$t;$c.Location=[Drawing.Point]::new($x,$y);$c.Size=[Drawing.Size]::new($w,$h)
  $c.FlatStyle='Flat';$c.FlatAppearance.BorderSize=0
  $c.BackColor=if($primary){$mint}else{$panel}
  $c.ForeColor=if($primary){$navy}else{$white}
  $c.Font=[Drawing.Font]::new('Segoe UI',10,[Drawing.FontStyle]::Bold)
  $form.Controls.Add($c);$c
}
$null=Label 'CloudVault' 24 19 700 38 24 $true
$tag=Label 'Резервная копия Яндекс Диска · исходные файлы, без потерь' 26 62 705 25 10
$tag.ForeColor=$muted
$auth=Button 'Подключить Яндекс Диск' 25 98 250 39
$connection=Label 'Проверка подключения...' 292 107 440 26
$null=Label '01   КУДА СОХРАНЯТЬ' 25 155 705 24 11 $true
$drive=New-Object Windows.Forms.ComboBox
$drive.DropDownStyle='DropDownList';$drive.Location=[Drawing.Point]::new(25,186);$drive.Size=[Drawing.Size]::new(710,30);$drive.BackColor=$panel;$drive.ForeColor=$white
$drive.DisplayMember='Display'
$form.Controls.Add($drive)
$path=New-Object Windows.Forms.TextBox
$path.Location=[Drawing.Point]::new(25,225);$path.Size=[Drawing.Size]::new(563,29);$path.BackColor=$panel;$path.ForeColor=$white;$path.BorderStyle='FixedSingle'
$form.Controls.Add($path)
$browse=Button 'Обзор...' 600 222 135 32
$space=Label '' 25 261 710 25 10
$space.ForeColor=$muted
$null=Label '02   ВЫГРУЗКА' 25 297 705 24 11 $true
$start=Button 'Начать / продолжить' 25 329 252 44 $true
$scan=Button 'Только оценить объём' 287 329 215 44
$open=Button 'Открыть папку' 512 329 223 44
$status=Label 'Готово к запуску' 25 388 710 27 12 $true
$progress=New-Object Windows.Forms.ProgressBar
$progress.Location=[Drawing.Point]::new(25,422);$progress.Size=[Drawing.Size]::new(710,12)
$progress.Style='Continuous';$form.Controls.Add($progress)
$detail=Label '' 25 441 710 24 9
$detail.ForeColor=$muted
$log=New-Object Windows.Forms.TextBox
$log.Location=[Drawing.Point]::new(25,472);$log.Size=[Drawing.Size]::new(710,101);$log.Multiline=$true;$log.ReadOnly=$true;$log.ScrollBars='Vertical';$log.BackColor=$panel;$log.ForeColor=$white;$log.BorderStyle='None';$log.Font=[Drawing.Font]::new('Consolas',9)
$form.Controls.Add($log)
$footer=Label 'ZIP без перекодирования · резерв 5 ГиБ · повтор незавершённой части' 25 584 710 25 9
$footer.ForeColor=$muted
$script:worker=$null;$script:authProcess=$null;$script:activePath=$null;$script:mode='';$script:updating=$false;$script:ready=$false
$script:legacy=$false
function Read-Drives{
  $drive.Items.Clear()
  foreach($d in [IO.DriveInfo]::GetDrives()){
    if(!$d.IsReady -or $d.DriveType -notin @([IO.DriveType]::Fixed,[IO.DriveType]::Removable)){continue}
    $obj=[pscustomobject]@{Root=$d.RootDirectory.FullName;Display=('{0}  {1}  |  свободно {2:N1} ГБ из {3:N1} ГБ' -f $d.Name,$d.VolumeLabel,($d.AvailableFreeSpace/1e9),($d.TotalSize/1e9))}
    $null=$drive.Items.Add($obj)
  }
}
function Refresh-Space{
  try{
    $full=[IO.Path]::GetFullPath($path.Text)
    $d=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($full))
    $space.Text=('Свободно: {0:N2} ГБ   /   резерв: 5 ГиБ   /   {1}' -f ($d.AvailableFreeSpace/1e9),$d.DriveFormat)
    if($d.DriveFormat -eq 'FAT32'){$space.Text+='   (файлы больше 4 ГБ не поддерживаются)'}
  }catch{$space.Text='Выберите доступную папку на локальном диске.'}
}
function Check-Connection{
  $script:ready=$false
  if(Test-Path $cfg){
    $script:ready= [bool](Select-String -LiteralPath $cfg -Pattern '^\[ydisk\]\s*$' -Quiet)
  }
  $connection.Text=if($script:ready){'Подключение настроено'}else{'Требуется авторизация'}
  $connection.ForeColor=if($script:ready){$mint}else{$muted}
}
function Check-ExternalWorker{
  # The previous console version may already be downloading. Do not start another one.
  $others=@(Get-CimInstance Win32_Process -Filter "Name='rclone.exe' OR Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object {
    $_.ProcessId -ne $PID -and $_.CommandLine -and (
      ($_.Name -eq 'powershell.exe' -and $_.CommandLine -match '(?i)-File\s+.*?backup(?:-worker|-v2)?\.ps1' -and $_.CommandLine -match '(?i)YandexDiskBackup|CloudVault') -or
      ($_.Name -eq 'rclone.exe' -and $_.CommandLine -match '(?i)\b(lsjson|cat)\b' -and $_.CommandLine -match '(?i)YandexDiskBackup|CloudVault')
    )
  })
  return $others.Count -gt 0
}
function Refresh-State{
  if($script:authProcess -and $script:authProcess.HasExited){$script:authProcess=$null;Check-Connection}
  $running=($null -ne $script:worker -and !$script:worker.HasExited)
  $script:legacy=(!$running -and (Check-ExternalWorker))
  $busy=$running -or $script:legacy -or ($null -ne $script:authProcess)
  $drive.Enabled=!$busy;$path.Enabled=!$busy;$browse.Enabled=!$busy
  $auth.Enabled=(!$busy -and (Test-Path $rc))
  $start.Enabled=(!$busy -and $script:ready -and (Test-Path $rc))
  $scan.Enabled=$start.Enabled
  Refresh-Space
  $folder=if($running){$script:activePath}else{$path.Text}
  if($script:legacy){
    $status.Text='Выгрузка уже работает в другой консоли'
    $partial=Get-Item -LiteralPath (Join-Path $default 'inventory.json.partial') -ErrorAction SilentlyContinue
    if($partial){$detail.Text=('Инвентаризация: {0:N2} МБ; обновлено {1:HH:mm:ss}' -f ($partial.Length/1e6),$partial.LastWriteTime)}
    else{$detail.Text='Новый запуск заблокирован, чтобы не повредить текущий архив.'}
    $progress.Style='Marquee';return
  }
  if($script:authProcess){$status.Text='Подтвердите доступ в браузере';$progress.Style='Marquee';return}
  if([string]::IsNullOrWhiteSpace($folder)){return}
  try{
    $logPath=Join-Path $folder 'cloudvault.log'
    if(Test-Path $logPath){$log.Text=(@(Get-Content -LiteralPath $logPath -Tail 7 -Encoding UTF8 -ErrorAction SilentlyContinue) -join [Environment]::NewLine)}
    $parts=@(Get-ChildItem -LiteralPath $folder -Filter 'part-*.zip' -File -ErrorAction SilentlyContinue)
    $bytes=($parts | Measure-Object Length -Sum).Sum
    $count=$parts.Count
    $detail.Text=('Архивов: {0}  |  сохранено {1:N2} ГБ' -f $count,($bytes/1e9))
    $partial=Get-ChildItem -LiteralPath $folder -Filter 'part-*.zip.partial' -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if($partial){$detail.Text+=('  |  текущая часть {0:N1} МБ' -f ($partial.Length/1e6))}
    $statePath=Join-Path $folder 'cloudvault-state.json'
    if(Test-Path $statePath){
      try{
        $state=Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
        if($state.TotalParts -gt 0){
          $progress.Style='Continuous';$progress.Maximum=[int]$state.TotalParts;$progress.Value=[Math]::Min($progress.Maximum,[Math]::Max(0,[int]$state.CompletedParts))
          $detail.Text+=('  |  {0} / {1} частей' -f $state.CompletedParts,$state.TotalParts)
        }else{$progress.Style=if($running){'Marquee'}else{'Continuous'}}
        if($state.SourceBytes -gt 0){$detail.Text+=('  |  источник {0:N1} ГБ' -f ($state.SourceBytes/1e9))}
        $status.Text=switch($state.Phase){
          'inventory' {'Инвентаризация облака'}
          'estimate' {'Оценка объёма готова'}
          'download' {'Выгрузка файлов'}
          'complete' {'Выгрузка завершена'}
          'incomplete' {'Выгрузка не завершена — можно продолжить'}
          'error' {'Ошибка — подробности в журнале'}
          default {'Готово к запуску'}
        }
      }catch{}
    }elseif($running){$status.Text='Подготовка выгрузки';$progress.Style='Marquee'}else{$status.Text='Готово к запуску';$progress.Style='Continuous';$progress.Value=0}
    if($script:worker -and $script:worker.HasExited -and $script:worker.ExitCode -ne 0){$status.Text='Выгрузка остановлена — проверьте журнал'}
  }catch{}
}
function Pick-DriveForPath{
  try{
    $root=[IO.Path]::GetPathRoot([IO.Path]::GetFullPath($path.Text))
    $script:updating=$true
    for($i=0;$i -lt $drive.Items.Count;$i++){if($drive.Items[$i].Root -eq $root){$drive.SelectedIndex=$i;break}}
  }catch{}finally{$script:updating=$false}
}
function Begin-Work([bool]$inventory){
  try{
    if(Check-ExternalWorker){throw 'Другая выгрузка уже работает.'}
    if(!$script:ready){throw 'Сначала подключите Яндекс Диск.'}
    $dest=[IO.Path]::GetFullPath($path.Text)
    $d=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($dest))
    if(!$d.IsReady -or $d.DriveType -notin @([IO.DriveType]::Fixed,[IO.DriveType]::Removable)){throw 'Выберите локальный или внешний диск.'}
    if($d.DriveFormat -eq 'FAT32'){throw 'Для больших архивов нужен NTFS или exFAT, не FAT32.'}
    if(!$inventory -and $d.AvailableFreeSpace -lt 5GB+128MB){throw 'Недостаточно свободного места.'}
    if($dest -eq $d.RootDirectory.FullName){throw 'Выберите отдельную папку, а не корень диска.'}
    if((Test-Path -LiteralPath $dest -PathType Container) -and !(Test-Path -LiteralPath (Join-Path $dest 'inventory.json')) -and !(Test-Path -LiteralPath (Join-Path $dest 'inventory.json.partial')) -and !(Test-Path -LiteralPath (Join-Path $dest 'cloudvault-state.json'))){
      if(Get-ChildItem -LiteralPath $dest -Force | Select-Object -First 1){throw 'Выберите пустую папку или папку существующей выгрузки CloudVault.'}
    }
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    $prefs=Join-Path $base 'preferences.json'
    @{Destination=$dest}|ConvertTo-Json|Set-Content -LiteralPath $prefs -Encoding UTF8
    $arg='-NoProfile -ExecutionPolicy Bypass -File "'+(Join-Path $base 'backup-worker.ps1')+'" -Destination "'+$dest+'"'
    if($inventory){$arg+=' -InventoryOnly'}
    $script:activePath=$dest
    $script:worker=Start-Process powershell.exe -ArgumentList $arg -WindowStyle Hidden -PassThru
    Refresh-State
  }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'CloudVault','OK','Warning')|Out-Null}
}
$drive.Add_SelectedIndexChanged({
  if(!$script:updating -and $drive.SelectedItem){
    $root=$drive.SelectedItem.Root
    $path.Text=if($root -eq [IO.Path]::GetPathRoot($base)){$default}else{Join-Path $root 'CloudVault\archives'}
  }
  Refresh-Space
})
$path.Add_TextChanged({Pick-DriveForPath;Refresh-Space})
$browse.Add_Click({
  $dlg=New-Object Windows.Forms.FolderBrowserDialog
  $dlg.Description='Выберите отдельную папку для ZIP-архивов'
  if(Test-Path -LiteralPath $path.Text -PathType Container){$dlg.SelectedPath=$path.Text}
  if($dlg.ShowDialog() -eq 'OK'){$path.Text=$dlg.SelectedPath}
  $dlg.Dispose()
})
$auth.Add_Click({
  try{
    $script:authProcess=Start-Process -FilePath $rc -ArgumentList ('config create ydisk yandex --no-output --config "'+$cfg+'"') -PassThru
    Refresh-State
  }catch{[Windows.Forms.MessageBox]::Show($_.Exception.Message,'CloudVault')|Out-Null}
})
$start.Add_Click({Begin-Work $false})
$scan.Add_Click({Begin-Work $true})
$open.Add_Click({if(Test-Path -LiteralPath $path.Text -PathType Container){Start-Process explorer.exe -ArgumentList ('"'+$path.Text+'"')}else{[Windows.Forms.MessageBox]::Show('Папка пока не создана.','CloudVault')|Out-Null}})
Read-Drives
$path.Text=$default
try{$prefs=Get-Content -LiteralPath (Join-Path $base 'preferences.json') -Raw -Encoding UTF8 | ConvertFrom-Json;if($prefs.Destination){$path.Text=$prefs.Destination}}catch{}
Pick-DriveForPath
Check-Connection
Refresh-Space
if($SelfTest){if($drive.Items.Count -lt 1 -or !$path.Text -or $form.Controls.Count -lt 10){throw 'GUI self-test failed'};$form.Dispose();'GUI controls and drive enumeration OK';return}
$timer=New-Object Windows.Forms.Timer
$timer.Interval=3000
$timer.Add_Tick({Refresh-State})
$form.Add_Shown({Refresh-State;$timer.Start()})
$form.Add_FormClosed({$timer.Stop();$timer.Dispose()})
[void]$form.ShowDialog()
