param(
 [ValidateSet('Install','Restore')][string]$Action='Install',
 [string]$GameRoot='C:\Program Files\EA Games\Titanfall2'
)
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)

function Remove-StagingDirectory {
 param([string]$Path,[string]$Root)
 if([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($Root)){return}
 try {
  $full=[IO.Path]::GetFullPath($Path)
  $rootFull=[IO.Path]::GetFullPath($Root)
  $parent=[IO.Path]::GetDirectoryName($full)
  if($null -eq $parent -or $parent.TrimEnd([char]'\') -ne $rootFull.TrimEnd([char]'\')){Write-Output ('staging cleanup skipped: path is not directly under TF2VR: '+$full);return}
  $leaf=[IO.Path]::GetFileName($full)
  if($leaf -notmatch '^chinese-menu-staging-[0-9a-fA-F]{32}$'){Write-Output ('staging cleanup skipped: unexpected staging name: '+$full);return}
  if(-not(Test-Path -LiteralPath $full -PathType Container)){return}
  $items=@(Get-ChildItem -LiteralPath $full -Force -ErrorAction Stop)
  if($items.Count -ne 0){Write-Output ('staging cleanup skipped: directory is not empty: '+$full);return}
  Remove-Item -LiteralPath $full -Force -ErrorAction Stop
  Write-Output ('staging directory removed: '+$full)
 } catch { Write-Output ('staging cleanup failed: '+$_.Exception.Message) }
}

try {
 if(Get-Process Titanfall2,Titanfall2VRLauncher -ErrorAction SilentlyContinue){throw '安装或修复之前，请先关闭《泰坦陨落 2》和 VR 启动器。'}
 $gamePath=(Resolve-Path -LiteralPath $GameRoot).Path
 if(-not(Test-Path -LiteralPath (Join-Path $gamePath 'Titanfall2VRLauncher.exe'))){throw '没有找到 VR 模组，请先安装 VR 模组后再安装中文补丁。'}
 $record=Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $gamePath '.circuitlord-vr-mods\Titanfall2VR.json') | ConvertFrom-Json
 $profileRoot=(Resolve-Path -LiteralPath (Join-Path $gamePath 'TF2VR')).Path
 $modPath=[IO.Path]::GetFullPath((Join-Path $profileRoot 'mods\Chinese.MenuTest'))
 $pluginPath=[IO.Path]::GetFullPath((Join-Path $profileRoot 'plugins\Chinese.CaptionLayout.dll'))
 $promptPath=[IO.Path]::GetFullPath((Join-Path $profileRoot 'mods\Titanfall2VR.Cockpit\mod\scripts\vscripts\tf2vr_prompts.nut'))
 $promptOriginal=Join-Path $profileRoot 'chinese-menu-backups\cockpit-tf2vr-prompts-original.nut'
 $startupPath=Join-Path $profileRoot 'mods\Titanfall2VR.Cockpit\mod\resource\tf2vr\startup\text.r8'
 $startupOriginal=Join-Path $profileRoot 'chinese-menu-backups\startup-text-original.r8'
 $startupManifest=Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot 'VRStartup\manifest.json')|ConvertFrom-Json
 $startupHash=if(Test-Path -LiteralPath $startupPath){(Get-FileHash -LiteralPath $startupPath -Algorithm SHA256).Hash}else{''}
 $validBackup=(Test-Path -LiteralPath $startupOriginal) -and ((Get-FileHash -LiteralPath $startupOriginal -Algorithm SHA256).Hash -eq $startupManifest.original_sha256)
 $replaceStartup=($Action -eq 'Install' -and $startupHash -eq $startupManifest.original_sha256) -or ($startupHash -eq $startupManifest.translated_sha256 -and $validBackup)
 if(-not $replaceStartup){Write-Output '启动教程文件保持当前版本，未做替换。'}
 foreach($target in @($modPath,$pluginPath,$promptPath)){if(-not $target.StartsWith($profileRoot+'\',[StringComparison]::OrdinalIgnoreCase)){throw '目标安装路径不正确，已取消安装。'}}
 if(Test-Path -LiteralPath $modPath){$existing=Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $modPath 'mod.json')|ConvertFrom-Json;if($existing.Name -ne 'Chinese.MenuTest'){throw '安装位置已经有其他模组，请先移除该模组或换一个游戏目录。'}}
 $integration=Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot 'integration-baseline.json')|ConvertFrom-Json
 $promptBaseline=$integration.cockpit.PSObject.Properties['scripts/vscripts/tf2vr_prompts.nut'].Value
 $promptVariants=@()
 if($integration.compatibleFileVariants){
  $variantEntry=$integration.compatibleFileVariants.PSObject.Properties['scripts/vscripts/tf2vr_prompts.nut']
  if($variantEntry){foreach($variant in $variantEntry.Value){$promptVariants+=$variant.sha256}}
 }
 $promptHash=if(Test-Path -LiteralPath $promptPath){(Get-FileHash -LiteralPath $promptPath -Algorithm SHA256).Hash}else{''}
 $promptKnown=($promptHash -and (($promptHash -eq $promptBaseline) -or ($promptVariants -contains $promptHash)))
 $promptOriginalValid=(Test-Path -LiteralPath $promptOriginal) -and (($promptVariants -contains (Get-FileHash -LiteralPath $promptOriginal -Algorithm SHA256).Hash) -or ((Get-FileHash -LiteralPath $promptOriginal -Algorithm SHA256).Hash -eq $promptBaseline))
 $localizedPromptHashes=@()
 foreach($rel in @('Chinese.MenuTest\mod\scripts\vscripts\tf2vr_prompts.nut','variants\pre-1.0.29\scripts\vscripts\tf2vr_prompts.nut')){
  $source=Join-Path $PSScriptRoot $rel
  if(Test-Path -LiteralPath $source){$localizedPromptHashes+=(Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash}
 }
 $promptIsOurs=$localizedPromptHashes -contains $promptHash
 $canReplacePrompt=$promptKnown -or $promptIsOurs
 $stage=$null
 if($Action -eq 'Install') {
  $inventory=Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot 'package-hashes.json')|ConvertFrom-Json
  foreach($entry in $inventory.PSObject.Properties){
   $source=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot $entry.Name))
   if(-not $source.StartsWith($PSScriptRoot+'\',[StringComparison]::OrdinalIgnoreCase)){throw '安装包内的文件路径不正确，安装已取消。'}
   if((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $entry.Value){throw ('安装文件校验失败，请重新下载安装程序。出错文件：'+$entry.Name)}
  }
  $sourceManifest=Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot 'Chinese.MenuTest\mod.json')|ConvertFrom-Json
  if($sourceManifest.Name -ne 'Chinese.MenuTest'){throw '中文补丁信息不完整，请重新下载安装程序。'}
  $stage=Join-Path $profileRoot ('chinese-menu-staging-'+[Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $stage | Out-Null
  function MatchesBaseline($path,$hash){return (Test-Path -LiteralPath $path) -and (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $hash}
  $northstarKnown=MatchesBaseline (Join-Path $profileRoot 'Northstar.dll') $integration.'Northstar.dll'
  $vrKnown=MatchesBaseline (Join-Path $profileRoot 'plugins/Titanfall2VR.dll') $integration.'plugins/Titanfall2VR.dll'
  foreach($knownHash in @($integration.compatibleVrDllHashes)){
   if($knownHash -and (MatchesBaseline (Join-Path $profileRoot 'plugins/Titanfall2VR.dll') $knownHash)){$vrKnown=$true}
  }
  $menuKnown=$northstarKnown -and $vrKnown
  foreach($rel in @('scripts/vscripts/tf2vr_menu.nut','resource/ui/menus/ingame_sp.menu')){
   $menuUpstream=Join-Path $profileRoot ('mods/Titanfall2VR.Cockpit/mod/'+$rel)
   $menuMatch=MatchesBaseline $menuUpstream $integration.cockpit.$rel
   if(-not $menuMatch -and $integration.compatibleFileVariants){
    $menuVariants=$integration.compatibleFileVariants.PSObject.Properties[$rel]
    if($menuVariants){foreach($menuVariant in $menuVariants.Value){if(MatchesBaseline $menuUpstream $menuVariant.sha256){$menuMatch=$true;break}}}
   }
   if(-not $menuMatch){$menuKnown=$false}
  }
  $skipped=@()
  $sourceMod=Join-Path $PSScriptRoot 'Chinese.MenuTest'
  $stagedMod=Join-Path $stage 'Chinese.MenuTest'
  foreach($file in Get-ChildItem -LiteralPath $sourceMod -Recurse -File){
   $copySource=$file.FullName
   $rel=$file.FullName.Substring($sourceMod.Length+1).Replace('\','/')
   if(($rel.StartsWith('mod/scripts/') -and $rel -ne 'mod/scripts/vscripts/chinese_menu_test.nut') -or $rel.StartsWith('mod/resource/ui/')){
    $upstreamRel=$rel.Substring(4)
    $upstream=Join-Path $profileRoot ('mods/Titanfall2VR.Cockpit/mod/'+$upstreamRel)
    $entry=$integration.cockpit.PSObject.Properties[$upstreamRel]
    $keep=$northstarKnown
    if($entry){$keep=$keep -and (MatchesBaseline $upstream $entry.Value)}
    elseif(Test-Path -LiteralPath $upstream){$keep=$false}
    if(-not $keep -and $northstarKnown -and $integration.compatibleFileVariants){
     $variants=$integration.compatibleFileVariants.PSObject.Properties[$upstreamRel]
     if($variants){foreach($variant in $variants.Value){
      if(MatchesBaseline $upstream $variant.sha256){$copySource=Join-Path $PSScriptRoot $variant.source;$keep=$true;break}
     }}
    }
    if($upstreamRel -in @('scripts/vscripts/tf2vr_menu.nut','resource/ui/menus/ingame_sp.menu')){$keep=$keep -and $menuKnown}
    if(-not $keep){$skipped+=$rel;continue}
   }
   $destination=Join-Path $stagedMod $rel
   New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination)|Out-Null
   Copy-Item -LiteralPath $copySource -Destination $destination
  }
  if($northstarKnown){Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Chinese.CaptionLayout.dll') -Destination $stage}
  Write-Output ('由于原始文件发生更改而排除的翻译文件: : '+$skipped.Count)
  foreach($rel in $skipped){Write-Output ('  '+$rel)}
 }
 
$patchVersion = ((Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot 'Chinese.MenuTest\mod.json') | ConvertFrom-Json).Version).Trim()

if ($patchVersion -notmatch '^\d+\.\d+\.\d+$') {
    throw '补丁版本号格式不正确，必须使用主版本号.次版本号.修订号格式，例如 1.0.0。'
}

$backup = Join-Path $profileRoot ('chinese-menu-backups\v' + $patchVersion + '-' + [Guid]::NewGuid().ToString('N'))

 New-Item -ItemType Directory -Path $backup -Force | Out-Null
 if($replaceStartup){Copy-Item -LiteralPath $startupPath -Destination (Join-Path $backup 'startup-text-before.r8')}
 if($replaceStartup -and $startupHash -eq $startupManifest.original_sha256){
  if(Test-Path -LiteralPath $startupOriginal){Copy-Item -LiteralPath $startupOriginal -Destination (Join-Path $backup 'previous-startup-backup.r8')}
  Copy-Item -LiteralPath $startupPath -Destination $startupOriginal -Force
 }
 $enabledPath=Join-Path $profileRoot 'enabledmods.json'
 if(Test-Path -LiteralPath $enabledPath){Copy-Item -LiteralPath $enabledPath -Destination $backup}
 $modMoved=$false;$pluginMoved=$false;$newMod=$false;$newPlugin=$false;$startupChanged=$false;$promptChanged=$false;$promptBackedUp=$false
 try {
  if(Test-Path -LiteralPath $modPath){[IO.Directory]::Move($modPath,(Join-Path $backup 'Chinese.MenuTest'));$modMoved=$true}
  if(Test-Path -LiteralPath $pluginPath){[IO.File]::Move($pluginPath,(Join-Path $backup 'Chinese.CaptionLayout.dll'));$pluginMoved=$true}
  if($Action -eq 'Install'){
   New-Item -ItemType Directory -Force -Path (Split-Path -Parent $pluginPath)|Out-Null
   [IO.Directory]::Move((Join-Path $stage 'Chinese.MenuTest'),$modPath);$newMod=$true
   if($northstarKnown){[IO.File]::Move((Join-Path $stage 'Chinese.CaptionLayout.dll'),$pluginPath);$newPlugin=$true}
   if($canReplacePrompt){
    $promptSourceInstalled=Join-Path $modPath 'mod\scripts\vscripts\tf2vr_prompts.nut'
    if($promptKnown -and (Test-Path -LiteralPath $promptPath) -and -not $promptOriginalValid){
     Copy-Item -LiteralPath $promptPath -Destination $promptOriginal -Force
     $promptOriginalValid=$true;$promptBackedUp=$true
    }
    if((Test-Path -LiteralPath $promptSourceInstalled) -and $promptOriginalValid){
     Copy-Item -LiteralPath $promptSourceInstalled -Destination $promptPath -Force
     $promptChanged=$true
    }
   }
   if(Test-Path -LiteralPath $enabledPath){
    $enabled=Get-Content -Raw -Encoding UTF8 -LiteralPath $enabledPath|ConvertFrom-Json
    if(-not $enabled.PSObject.Properties['Chinese.MenuTest']){$enabled|Add-Member -NotePropertyName 'Chinese.MenuTest' -NotePropertyValue ([PSCustomObject]@{})}
    $enabled.'Chinese.MenuTest'|Add-Member -NotePropertyName $sourceManifest.Version -NotePropertyValue $true -Force
    [IO.File]::WriteAllText($enabledPath,($enabled|ConvertTo-Json -Depth 10),[Text.UTF8Encoding]::new($false))
   }
  }
  if($Action -eq 'Restore' -and $promptOriginalValid -and ($promptKnown -or $promptIsOurs) -and (Test-Path -LiteralPath $promptOriginal)){
   Copy-Item -LiteralPath $promptOriginal -Destination $promptPath -Force
   $promptChanged=$true
  }
  if($replaceStartup){
  $startupChanged=$true
  if($Action -eq 'Install'){$startupSource=Join-Path $PSScriptRoot 'VRStartup\text.r8';$expectedStartup=$startupManifest.translated_sha256}
  else {$startupSource=$startupOriginal;$expectedStartup=$startupManifest.original_sha256}
  Copy-Item -LiteralPath $startupSource -Destination $startupPath -Force
  if((Get-FileHash -LiteralPath $startupPath -Algorithm SHA256).Hash -ne $expectedStartup){throw 'VR 启动教程文件校验失败，安装已回滚。'}
  }
 } catch {
  $installError=$_
  if($promptChanged -and $promptOriginalValid -and (Test-Path -LiteralPath $promptOriginal)){Copy-Item -LiteralPath $promptOriginal -Destination $promptPath -Force}
  if($startupChanged){Copy-Item -LiteralPath (Join-Path $backup 'startup-text-before.r8') -Destination $startupPath -Force}
  if($newMod){[IO.Directory]::Move($modPath,(Join-Path $stage 'Chinese.MenuTest'))}
  if($newPlugin){[IO.File]::Move($pluginPath,(Join-Path $stage 'Chinese.CaptionLayout.dll'))}
  if($modMoved){[IO.Directory]::Move((Join-Path $backup 'Chinese.MenuTest'),$modPath)}
  if($pluginMoved){[IO.File]::Move((Join-Path $backup 'Chinese.CaptionLayout.dll'),$pluginPath)}
  if(Test-Path -LiteralPath (Join-Path $backup 'enabledmods.json')){Copy-Item -LiteralPath (Join-Path $backup 'enabledmods.json') -Destination $enabledPath -Force}
  try { Remove-StagingDirectory -Path $stage -Root $profileRoot } catch {}
  throw $installError
 }
  try { Remove-StagingDirectory -Path $stage -Root $profileRoot } catch {}
 Write-Output ('现有文件的备份位置：'+$backup)
 if($Action -eq 'Install' -and $promptChanged){Write-Output '按键提示脚本已替换为本地化版本。'}
 elseif($Action -eq 'Install'){Write-Output '按键提示脚本保持当前版本（未匹配或无法安全替换）。'}
 elseif($promptChanged){Write-Output '按键提示脚本已恢复原始版本。'}
 if($Action -eq 'Install'){Write-Output '中文补丁已安装。请通过 VR 模组启动器进入游戏。'}
 else {Write-Output '已移除中文补丁，并将可确认的启动引导文件恢复为原始版本。'}
}catch{
 $stagingError=$_
 try { Remove-StagingDirectory -Path $stage -Root $profileRoot } catch {}
 Write-Host $stagingError.Exception.Message -ForegroundColor Red
 exit 1
}
