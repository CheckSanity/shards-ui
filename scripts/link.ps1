<#
.SYNOPSIS
  Links the Shards addon folders (the core "Shards" and every pack "Shards_*")
  into a WoW client's AddOns directory using directory junctions (no admin
  rights needed). Edit code in the repo, then /reload in game.
  By double-click: link.cmd. Without -WowPath the game is looked for: the usual folder, where
  Battle.net says it is, then the usual names on every drive.

.EXAMPLE
  .\scripts\link.ps1                      # _forever_ client
  .\scripts\link.ps1 -Flavor _retail_
  .\scripts\link.ps1 -WowPath "D:\Games\World of Warcraft"
#>
param(
  [string]$WowPath = "",
  [string]$Flavor = "_forever_"
)

$ErrorActionPreference = "Stop"
$repo = Join-Path $PSScriptRoot ".." | Resolve-Path

if (-not $WowPath) {
  $places = @("C:\Program Files (x86)\World of Warcraft")
  $key = "HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft"
  if (Test-Path $key) {
    $installed = (Get-ItemProperty $key).InstallPath # ends in the client's folder (_retail_)
    if ($installed) { $places += $installed; $places += Split-Path $installed.TrimEnd("\") }
  }
  foreach ($drive in Get-PSDrive -PSProvider FileSystem) {
    foreach ($name in "World of Warcraft", "Games\World of Warcraft", "Program Files (x86)\World of Warcraft") {
      $places += $drive.Root + $name
    }
  }
  $WowPath = $places | Where-Object { Test-Path "$_\$Flavor" } | Select-Object -First 1
  if (-not $WowPath) { $WowPath = Read-Host "World of Warcraft not found. Its folder (for example D:\Games\World of Warcraft)" }
  $WowPath = $WowPath.Trim('" ')
}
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
