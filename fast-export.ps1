param([string]$Remote='ydisk:',[string]$Destination=(Join-Path $PSScriptRoot 'fast-export'),[long]$ExpectedBytes=0,[int]$Transfers=12)
$ErrorActionPreference='Stop'
$rc=Join-Path $PSScriptRoot 'rclone.exe'
$cfg=Join-Path $PSScriptRoot 'rclone.conf'
$root=[IO.Path]::GetFullPath($Destination)
New-Item -ItemType Directory -Force -Path $root | Out-Null
$lock=[IO.File]::Open((Join-Path $root 'export.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
$stage=Join-Path $root 'download'
$log=Join-Path $root 'transfer.log'
$status=Join-Path $root 'status.txt'
function Note($m){Add-Content -LiteralPath $status -Encoding UTF8 -Value ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date),$m)}
function Free {([IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))).AvailableFreeSpace}
try{
  if(!(Test-Path $rc)){throw 'rclone missing'}
  if($ExpectedBytes -le 0){
    $size=& $rc size $Remote --json --config $cfg --contimeout 15s --timeout 2m
    if($LASTEXITCODE -ne 0){throw 'Could not determine source size'}
    $ExpectedBytes=[long](($size|ConvertFrom-Json).bytes)
  }
  $reserve=5GB
  if((Free) -lt ($ExpectedBytes*2+$reserve)){throw 'Fast staging mode requires room for the downloaded files and ZIP. Use streaming mode or another disk.'}
  New-Item -ItemType Directory -Force $stage | Out-Null
  Note "COPY START: $ExpectedBytes bytes, $Transfers concurrent transfers"
  & $rc copy $Remote $stage --config $cfg --transfers $Transfers --checkers 16 --create-empty-src-dirs --checksum --contimeout 15s --timeout 2m --retries 5 --low-level-retries 8 --stats 10s --stats-one-line --log-level INFO --log-file $log
  if($LASTEXITCODE -ne 0){throw "Copy failed ($LASTEXITCODE). Existing downloads retained; rerun to resume."}
  Note 'COPY FINISHED. Checking all files against cloud.'
  & $rc check $Remote $stage --config $cfg --checkers 16 --contimeout 15s --timeout 2m --log-level INFO --log-file $log
  if($LASTEXITCODE -ne 0){throw 'Cloud comparison failed; files preserved.'}
  Note 'CLOUD CHECK PASSED. Creating ZIP.'
  Add-Type -AssemblyName System.IO.Compression
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip=Join-Path $root 'Yandex-Disk.zip'
  $tmp=$zip+'.partial'
  if(Test-Path $zip){throw 'Final ZIP already exists; will not overwrite.'}
  if(Test-Path $tmp){Remove-Item -LiteralPath $tmp -Force}
  $files=@(Get-ChildItem -LiteralPath $stage -Recurse -Force -File)
  $dirs=@(Get-ChildItem -LiteralPath $stage -Recurse -Force -Directory)
  $archive=[IO.Compression.ZipFile]::Open($tmp,[IO.Compression.ZipArchiveMode]::Create)
  try {
    foreach($d in $dirs){$null=$archive.CreateEntry($d.FullName.Substring($stage.Length+1).Replace('\','/')+'/')}
    $i=0
    foreach($f in $files){
      if((Free) -lt $reserve){throw 'Space reserve reached. Downloaded files preserved.'}
      $rel=$f.FullName.Substring($stage.Length+1).Replace('\','/')
      $level=if($f.Extension -match '^\.(jpg|jpeg|png|webp|heic|avif|gif|mp4|mov|mkv|avi|webm|mp3|aac|m4a|flac|ogg|zip|7z|rar|gz|docx|xlsx|pptx)$'){[IO.Compression.CompressionLevel]::NoCompression}else{[IO.Compression.CompressionLevel]::Optimal}
      $null=[IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,$f.FullName,$rel,$level)
      $i++
      if($i%1000 -eq 0){Note "ZIP: $i/$($files.Count) files"}
    }
  }finally{$archive.Dispose()}
  Note 'ZIP WRITTEN. Verifying archive contents.'
  $check=[IO.Compression.ZipFile]::OpenRead($tmp)
  try{
    if($check.Entries.Count -ne ($files.Count+$dirs.Count)){throw 'ZIP entry count differs'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{foreach($f in $files){
      $rel=$f.FullName.Substring($stage.Length+1).Replace('\','/')
      $e=$check.GetEntry($rel)
      if(!$e -or $e.Length -ne $f.Length){throw 'Archive file missing or wrong size'}
      $st=$e.Open()
      try{$hash=[BitConverter]::ToString($sha.ComputeHash($st)).Replace('-','')}finally{$st.Dispose()}
      if($hash -ne (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash){throw 'Archive content mismatch'}
    }}finally{$sha.Dispose()}
  }finally{$check.Dispose()}
  Move-Item -LiteralPath $tmp -Destination $zip
  Note 'COMPLETE: ZIP verified against downloaded files. Staging retained for safety.'
}catch{Note ('ERROR: '+$_.Exception.Message);throw}finally{$lock.Dispose()}
