param([Parameter(Mandatory=$true)][string]$Destination,[switch]$InventoryOnly)
$ErrorActionPreference='Stop'
$Destination=[IO.Path]::GetFullPath($Destination)
New-Item -ItemType Directory -Path $Destination -Force | Out-Null
$log=Join-Path $Destination 'cloudvault.log'
$state=Join-Path $Destination 'cloudvault-state.json'
try{
  ('--- '+(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')+' ---') | Out-File -LiteralPath $log -Append -Encoding UTF8
  & (Join-Path $PSScriptRoot 'backup.ps1') -Destination $Destination -InventoryOnly:$InventoryOnly *>&1 | Out-File -LiteralPath $log -Append -Encoding UTF8
  $result=Get-Content -LiteralPath $state -Raw -Encoding UTF8 | ConvertFrom-Json
  if($result.Phase -notin @('complete','estimate')){exit 2}
}catch{
  $_.Exception.Message | Out-File -LiteralPath $log -Append -Encoding UTF8
  exit 1
}
