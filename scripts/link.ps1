<#
.SYNOPSIS
  Links the Shards addon folders (the core "Shards" and every pack "Shards_*")
  into a WoW client's AddOns directory using directory junctions (no admin
  rights needed). Edit code in the repo, then /reload in game.

.EXAMPLE
  .\scripts\link.ps1                      # _forever_ client
  .\scripts\link.ps1 -Flavor _retail_
  .\scripts\link.ps1 -WowPath "D:\Games\World of Warcraft"
#>
param(
  [string]$WowPath = "C:\Program Files (x86)\World of Warcraft",
  [string]$Flavor = "_forever_"
)

$ErrorActionPreference = "Stop"
$repo = Join-Path $PSScriptRoot ".." | Resolve-Path
$addons = Join-Path $WowPath "$Flavor\Interface\AddOns"

if (-not (Test-Path $addons)) {
  throw "AddOns folder not found: $addons"
}

$folders = Get-ChildItem -Path $repo -Directory | Where-Object { $_.Name -eq "Shards" -or $_.Name -like "Shards_*" }
foreach ($folder in $folders) {
  $target = Join-Path $addons $folder.Name
  if (Test-Path $target) {
    $item = Get-Item $target -Force
    if ($item.LinkType -eq "Junction" -or $item.LinkType -eq "SymbolicLink") {
      Write-Host "Already linked: $target -> $($item.Target)"
      continue
    }
    Write-Warning "$target exists and is a real folder. Move or delete it, then run this again."
    continue
  }
  New-Item -ItemType Junction -Path $target -Target $folder.FullName | Out-Null
  Write-Host "Linked $target -> $($folder.FullName)"
}
