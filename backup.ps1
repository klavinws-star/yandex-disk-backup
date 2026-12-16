param([string]$Remote='ydisk:',[switch]$Test,[switch]$InventoryOnly,[string]$Destination)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
$OutputEncoding=[Console]::OutputEncoding
$base=$PSScriptRoot
$rc=Join-Path $base 'rclone.exe'
$cfg=Join-Path $base 'rclone.conf'
$out=if($Destination){[IO.Path]::GetFullPath($Destination)}elseif($Test){Join-Path $base 'test-output'}else{Join-Path $base 'archives'}
New-Item -ItemType Directory -Force $out | Out-Null
$lock=[IO.File]::Open((Join-Path $out 'cloudvault.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
$sourceBytes=0L;$totalParts=0;$doneParts=0
function State([string]$phase,[string]$message='') {
  $data=[ordered]@{Phase=$phase;Message=$message;SourceBytes=$sourceBytes;TotalParts=$totalParts;CompletedParts=$doneParts;Updated=(Get-Date).ToString('o')}
  [IO.File]::WriteAllText((Join-Path $out 'cloudvault-state.json'),($data|ConvertTo-Json -Compress),[Text.UTF8Encoding]::new($false))
}
try {
$inv=Join-Path $out 'inventory.json'
$reserve=5GB
$target=2GB
if(!(Test-Path -LiteralPath $rc)){throw 'Run SETUP.cmd first'}
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Quote-Arg([string]$s) {
  return '"' + [regex]::Replace([regex]::Replace($s,'(\\*)"','$1$1\"'),'(\\+)$','$1$1') + '"'
}
function Start-Rclone([string[]]$argv) {
  $si=New-Object Diagnostics.ProcessStartInfo
  $si.FileName=$rc
  $si.Arguments=($argv | ForEach-Object {Quote-Arg $_}) -join ' '
  $si.UseShellExecute=$false
  $si.RedirectStandardOutput=$true
  $si.RedirectStandardError=$true
  $si.CreateNoWindow=$true
  $p=[Diagnostics.Process]::Start($si)
  return $p
}
function Get-Free { ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($out))).AvailableFreeSpace }
function Copy-Inventory {
  $p=Start-Rclone @('lsjson',$Remote,'--recursive','--hash','--config',$cfg,'--contimeout','15s','--timeout','2m','--low-level-retries','5')
  $err=$p.StandardError.ReadToEndAsync()
  $tmp=$inv+'.partial'
  $f=[IO.File]::Create($tmp)
  try {$p.StandardOutput.BaseStream.CopyTo($f)} finally {$f.Dispose()}
  $p.WaitForExit()
  if($p.ExitCode -ne 0){throw ('Inventory failed: '+$err.Result)}
  $null=Get-Content -LiteralPath $tmp -Raw -Encoding UTF8 | ConvertFrom-Json
  Move-Item -LiteralPath $tmp -Destination $inv
}
State 'inventory'
if(!(Test-Path -LiteralPath $inv)){Copy-Inventory}
$all=Get-Content -LiteralPath $inv -Raw -Encoding UTF8 | ConvertFrom-Json
$files=@($all | Where-Object {!$_.IsDir})
$dirs=@($all | Where-Object {$_.IsDir})
$sum=[long]($files | Measure-Object Size -Sum).Sum
$sourceBytes=$sum
Write-Host ('Files: {0}; directories: {1}; source: {2:N2} GiB; free: {3:N2} GiB' -f $files.Count,$dirs.Count,($sum/1GB),((Get-Free)/1GB))
$stats=@($files | Group-Object { [IO.Path]::GetExtension($_.Path).ToLowerInvariant() } | ForEach-Object { [pscustomobject]@{Extension=$_.Name;Files=$_.Count;Bytes=($_.Group | Measure-Object Size -Sum).Sum} } | Sort-Object Bytes -Descending)
$stats | Export-Csv (Join-Path $out 'extensions.csv') -NoTypeInformation -Encoding UTF8
$stats | Select-Object -First 15 Extension,Files,@{N='GiB';E={[math]::Round($_.Bytes/1GB,2)}} | Format-Table -AutoSize
if($InventoryOnly){State 'estimate';return}
if($sourceBytes -gt ((Get-Free)-$reserve) -and !(Test-Path (Join-Path $out 'completed.txt'))){Write-Warning 'Source exceeds available space without compression. Backup may stop before completion.'}
foreach($item in $all){
  if([string]::IsNullOrWhiteSpace($item.Path) -or $item.Path -match '(^/|\\|:|(^|/)\.\.?(/|$))'){throw 'Unsafe or unsupported ZIP entry path in inventory'}
}
# Deterministic order: potentially compressible content, then already-compressed content.
$packed='\.(jpg|jpeg|png|webp|heic|avif|gif|mp4|mov|mkv|avi|webm|mp3|aac|m4a|flac|ogg|zip|7z|rar|gz|bz2|xz|zst|iso|apk|docx|xlsx|pptx)$'
$files=@($files | Sort-Object @{Expression={if($_.Path -match $packed){1}else{0}}},Path)
$items=New-Object 'System.Collections.Generic.List[object]'
foreach($d in $dirs){$items.Add($d)}
foreach($f in $files){$items.Add($f)}
$groups=New-Object 'System.Collections.Generic.List[object]'
$batch=New-Object 'System.Collections.Generic.List[object]'
$bytes=0L
foreach($item in $items){
  $size=if($item.IsDir){0L}else{[long]$item.Size}
  if($batch.Count -gt 0 -and ($bytes+$size -gt $target -or $batch.Count -ge 2000)){
    $groups.Add($batch.ToArray()); $batch.Clear();$bytes=0L
  }
  $batch.Add($item);$bytes+=$size
}
if($batch.Count){$groups.Add($batch.ToArray())}
$manifest=Join-Path $out 'completed.txt'
$completed=@{}
if(Test-Path $manifest){Get-Content $manifest | ForEach-Object {$completed[$_]=1}}
$totalParts=$groups.Count
$doneParts=@($completed.Keys | Where-Object {Test-Path -LiteralPath (Join-Path $out $_) -PathType Leaf}).Count
State 'download'
$buffer=New-Object byte[] (1024*1024)
$remotePrefix=if($Remote.EndsWith(':') -or $Remote.EndsWith('/')){$Remote}else{$Remote+'/'}
for($i=0;$i -lt $groups.Count;$i++){
  $name='part-{0:D5}.zip' -f ($i+1)
  $final=Join-Path $out $name
  $tmp=$final+'.partial'
  if($completed.ContainsKey($name) -and (Test-Path $final)){continue}
  if(Test-Path $final){throw "Unregistered archive $final. Preserve it; check before resuming."}
  if((Get-Free) -lt $reserve+128MB){Write-Warning 'Free space limit reached. Completed archives are preserved.';break}
  Write-Host "Archive $($i+1)/$($groups.Count): $name | free $([math]::Round((Get-Free)/1GB,2)) GiB"
  if(Test-Path $tmp){Remove-Item -LiteralPath $tmp -Force}
  $archive=$null
  $p=$null
  try {
    $archive=[IO.Compression.ZipFile]::Open($tmp,[IO.Compression.ZipArchiveMode]::Create)
    foreach($item in $groups[$i]){
      if($item.IsDir){$null=$archive.CreateEntry($item.Path.TrimEnd('/')+'/');continue}
      $level=if($item.Path -match $packed){[IO.Compression.CompressionLevel]::NoCompression}else{[IO.Compression.CompressionLevel]::Optimal}
      $entry=$archive.CreateEntry($item.Path,$level)
      try{$dt=[datetimeoffset]::Parse($item.ModTime);if($dt.Year -ge 1980 -and $dt.Year -le 2107){$entry.LastWriteTime=$dt}}catch{}
      $dst=$entry.Open()
      $md5=[Security.Cryptography.MD5]::Create()
      $read=0L
      try {
        $p=Start-Rclone @('cat',($remotePrefix+$item.Path),'--config',$cfg,'--retries','1','--low-level-retries','5','--contimeout','15s','--timeout','2m')
        $err=$p.StandardError.ReadToEndAsync()
        while(($n=$p.StandardOutput.BaseStream.Read($buffer,0,$buffer.Length)) -gt 0){
          if((Get-Free) -lt $reserve){throw 'Free space limit reached.'}
          $dst.Write($buffer,0,$n)
          $null=$md5.TransformBlock($buffer,0,$n,$buffer,0)
          $read+=$n
        }
        $p.WaitForExit()
        if($p.ExitCode -ne 0){throw ('Download failed: '+$err.Result)}
        $null=$md5.TransformFinalBlock([byte[]]@(),0,0)
        $actual=[BitConverter]::ToString($md5.Hash).Replace('-','').ToLowerInvariant()
        if($read -ne [long]$item.Size){throw "Size mismatch: $($item.Path)"}
        if($item.Hashes -and $item.Hashes.MD5 -and $actual -ne $item.Hashes.MD5.ToLowerInvariant()){throw "MD5 mismatch: $($item.Path)"}
      } finally {
        if($p){if(!$p.HasExited){$p.Kill()};$p.Dispose();$p=$null}
        $dst.Dispose();$md5.Dispose()
      }
    }
    $archive.Dispose();$archive=$null
    $check=[IO.Compression.ZipFile]::OpenRead($tmp)
    try {
      if($check.Entries.Count -ne $groups[$i].Count){throw 'ZIP entry count mismatch'}
      foreach($item in $groups[$i]){
        if(!$item.IsDir){$e=$check.GetEntry($item.Path);if(!$e -or $e.Length -ne [long]$item.Size){throw 'ZIP entry length mismatch'}}
      }
    }finally{$check.Dispose()}
    Move-Item -LiteralPath $tmp -Destination $final
    Add-Content -LiteralPath $manifest -Value $name -Encoding ASCII
    $completed[$name]=1
    $doneParts=@($completed.Keys | Where-Object {Test-Path -LiteralPath (Join-Path $out $_) -PathType Leaf}).Count
    State 'download'
  } catch {
    if($archive){$archive.Dispose();$archive=$null}
    if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force}
    Write-Warning $_.Exception.Message
    Write-Warning 'Stopped safely. Run again to retry the incomplete archive.'
    break
  }
}
Write-Host "Completed archives: $($completed.Count)/$($groups.Count)"
if($doneParts -eq $totalParts){State 'complete';Write-Host 'All listed files and directories archived.'}else{State 'incomplete';Write-Warning 'Backup is NOT complete.'}

}catch{State 'error' $_.Exception.Message;throw}finally{$lock.Dispose()}
