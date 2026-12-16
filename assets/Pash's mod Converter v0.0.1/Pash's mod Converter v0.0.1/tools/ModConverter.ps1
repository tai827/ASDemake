<#
  Pash's Mod Converter  (part of Pash's Modloader)

  Makes a Gen1Recomp mod run on more than one game of its generation, e.g. a
  Gen 3 sprite mod made in Sapphire -> FireRed, LeafGreen, Ruby, Sapphire and
  Emerald.

  What it does
    1. Reads the mod (folder or .zip): manifest.json + main.lua.
    2. Checks what the mod changes and which games each change is safe for.
    3. Writes a converted copy (folder + .zip) with the new "games" list, and
       a report, into  Pash's Modloader\converted\ .  The original is never
       touched.

  Use
    Double-click "Mod Converter.bat", or drag a mod folder / .zip onto it.
    Command line:
      powershell -ExecutionPolicy Bypass -File ModConverter.ps1 -Path <mod> `
        [-Games firered,leafgreen,ruby,sapphire,emerald] [-Force] [-NoGui] [-OutDir <dir>]
      ... -NoGui -Bundle -Name "My Pack" -Path <mod1> <mod2> ... [-Games ...]
        one mod holding them all, each with an ON/OFF switch in game

  Works on Windows PowerShell 5.1 (built into Windows) and PowerShell 7.
#>
param(
  [Parameter(Position = 0, ValueFromRemainingArguments = $true)] [string[]]$Path,
  [string]$Games,
  [switch]$Force,
  [switch]$NoGui,
  [switch]$Bundle,
  [string]$Name,
  [string]$OutDir
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

$ToolVersion = '1.1.0'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LoaderDir = Split-Path -Parent $ScriptDir
if (-not $OutDir) { $OutDir = Join-Path $LoaderDir 'converted' }
$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
$Utf8 = New-Object System.Text.UTF8Encoding $false

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# ---------------------------------------------------------------- game table
# Same ids, order, generations and layouts as the engine's GameVersion.lua.
$GameList = @(
  @{ Id = 'red';       Label = 'Red';       Short = 'Red';  Gen = 1; Layout = 'gen1'; Sister = 'blue' },
  @{ Id = 'blue';      Label = 'Blue';      Short = 'Blue'; Gen = 1; Layout = 'gen1'; Sister = 'red' },
  @{ Id = 'yellow';    Label = 'Yellow';    Short = 'Yel';  Gen = 1; Layout = 'gen1'; Sister = '' },
  @{ Id = 'gold';      Label = 'Gold';      Short = 'Gold'; Gen = 2; Layout = 'gen2'; Sister = 'silver' },
  @{ Id = 'silver';    Label = 'Silver';    Short = 'Silv'; Gen = 2; Layout = 'gen2'; Sister = 'gold' },
  @{ Id = 'crystal';   Label = 'Crystal';   Short = 'Crys'; Gen = 2; Layout = 'gen2'; Sister = '' },
  @{ Id = 'firered';   Label = 'FireRed';   Short = 'FR';   Gen = 3; Layout = 'frlg'; Sister = 'leafgreen' },
  @{ Id = 'leafgreen'; Label = 'LeafGreen'; Short = 'LG';   Gen = 3; Layout = 'frlg'; Sister = 'firered' },
  @{ Id = 'ruby';      Label = 'Ruby';      Short = 'Ruby'; Gen = 3; Layout = 'rse';  Sister = 'sapphire' },
  @{ Id = 'sapphire';  Label = 'Sapphire';  Short = 'Sapp'; Gen = 3; Layout = 'rse';  Sister = 'ruby' },
  @{ Id = 'emerald';   Label = 'Emerald';   Short = 'Em';   Gen = 3; Layout = 'rse';  Sister = '' }
)
$GameById = @{}
foreach ($g in $GameList) { $GameById[$g.Id] = $g }

function Get-GenGames([int]$gen) { @($GameList | Where-Object { $_.Gen -eq $gen }) }

# one manifest token -> game ids ("sapphire", "gen3", "all", "rse", "frlg")
function Expand-GameToken([string]$token) {
  $k = $token.Trim().ToLower()
  if ($k -eq 'all') { return @($GameList | ForEach-Object { $_.Id }) }
  if ($GameById.ContainsKey($k)) { return @($k) }
  if ($k -match '^gen\s*(\d+)$') { return @(Get-GenGames ([int]$Matches[1]) | ForEach-Object { $_.Id }) }
  $fam = @($GameList | Where-Object { $_.Layout -eq $k } | ForEach-Object { $_.Id })
  if ($fam.Count -gt 0) { return $fam }
  return @()
}

# Games a change is safe on, given the game the mod was made in.
#   all      every game of the generation
#   layout   same engine layout (FR/LG vs R/S/E)
#   sister   the original game and its sister version
#   original only the original game
function Get-SafeGames([string]$scope, [string]$origin, [int]$gen) {
  $o = $GameById[$origin]
  switch ($scope) {
    'all'    { return @(Get-GenGames $gen | ForEach-Object { $_.Id }) }
    'layout' { return @($GameList | Where-Object { $_.Layout -eq $o.Layout } | ForEach-Object { $_.Id }) }
    'sister' { if ($o.Sister) { return @($origin, $o.Sister) } else { return @($origin) } }
    'frlg'   { return @('firered', 'leafgreen') }
    'rse'    { return @('ruby', 'sapphire', 'emerald') }
    default  { return @($origin) }
  }
}

# ---------------------------------------------------------------- helpers
function Read-Text([string]$file) { [System.IO.File]::ReadAllText($file, $Utf8) }
function Write-Text([string]$file, [string]$text) { [System.IO.File]::WriteAllText($file, $text, $Utf8) }

# Text of a { ... } block starting at the brace at $open (strings skipped).
function Get-LuaBlock([string]$text, [int]$open) {
  $depth = 0; $i = $open; $n = $text.Length
  while ($i -lt $n) {
    $c = $text[$i]
    if ($c -eq '"' -or $c -eq "'") {
      $q = $c; $i++
      while ($i -lt $n -and $text[$i] -ne $q) { if ($text[$i] -eq '\') { $i++ }; $i++ }
    } elseif ($c -eq '[' -and $i + 1 -lt $n -and ($text[$i + 1] -eq '[' -or $text[$i + 1] -eq '=')) {
      $m = [regex]::Match($text.Substring($i), '^\[(=*)\[')
      if ($m.Success) {
        $close = ']' + $m.Groups[1].Value + ']'
        $end = $text.IndexOf($close, $i + $m.Length)
        if ($end -lt 0) { return $null }
        $i = $end + $close.Length - 1
      }
    } elseif ($c -eq '{') { $depth++ }
    elseif ($c -eq '}') { $depth--; if ($depth -eq 0) { return $text.Substring($open, $i - $open + 1) } }
    $i++
  }
  return $null
}

# Sub-table "key = { ... }" inside a block; $null when absent.
function Get-SubBlock([string]$block, [string]$key) {
  if (-not $block) { return $null }
  $m = [regex]::Match($block, '(?m)(^|[\s,{])' + [regex]::Escape($key) + '\s*=\s*\{')
  if (-not $m.Success) { return $null }
  return Get-LuaBlock $block ($m.Index + $m.Length - 1)
}

function Test-BlockHasEntries([string]$block) {
  if (-not $block) { return $false }
  $inner = $block.Substring(1, $block.Length - 2)
  return ($inner -match '=')
}

# ---------------------------------------------------------------- load
function Open-Mod([string]$src) {
  if (-not (Test-Path -LiteralPath $src)) { throw "Not found: $src" }
  $item = Get-Item -LiteralPath $src
  $tmp = $null
  if (-not $item.PSIsContainer) {
    if ($item.Extension -ne '.zip') { throw "Pick a mod folder or a .zip file (got $($item.Name))." }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('PashModConverter_' + [guid]::NewGuid().ToString('N'))
    [System.IO.Compression.ZipFile]::ExtractToDirectory($item.FullName, $tmp)
    $root = $tmp
  } else { $root = $item.FullName }

  $manifestPath = Join-Path $root 'manifest.json'
  if (-not (Test-Path -LiteralPath $manifestPath)) {
    $found = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'manifest.json') })
    if ($found.Count -ne 1) { throw "No manifest.json found in $src - is this a Gen1Recomp mod?" }
    $root = $found[0].FullName
    $manifestPath = Join-Path $root 'manifest.json'
  }

  $raw = Read-Text $manifestPath
  $fixed = $false
  $listed = @()
  $gm = [regex]::Match($raw, '"games"\s*:\s*\[[^\]]*\](\s*,\s*\[[^\]]*\])*')
  if ($gm.Success) {
    foreach ($t in [regex]::Matches($gm.Value.Substring(7), '"([^"]*)"')) { $listed += $t.Groups[1].Value }
  }
  $json = $null
  try { $json = $raw | ConvertFrom-Json } catch {
    if ($gm.Success) {
      $try = $raw.Remove($gm.Index, $gm.Length).Insert($gm.Index, '"games": []')
      try { $json = $try | ConvertFrom-Json; $fixed = $true } catch { }
    }
    if (-not $json) { throw "manifest.json is not valid JSON and couldn't be repaired: $($_.Exception.Message)" }
  }

  $entry = 'main.lua'
  if ($json.PSObject.Properties['entry'] -and $json.entry) { $entry = [string]$json.entry }
  $mainPath = Join-Path $root $entry
  $main = ''
  if (Test-Path -LiteralPath $mainPath) { $main = Read-Text $mainPath }

  # generation: main.lua's own guard, else the listed games
  $gen = 0
  $mg = [regex]::Match($main, 'mod\.generation\s*~=\s*(\d)')
  if ($mg.Success) { $gen = [int]$mg.Groups[1].Value }
  $listedIds = @()
  foreach ($t in $listed) { $listedIds += Expand-GameToken $t }
  $listedIds = @($listedIds | Select-Object -Unique)
  if ($gen -eq 0 -and $listedIds.Count -gt 0) { $gen = $GameById[$listedIds[0]].Gen }
  if ($gen -eq 0) { $gen = 1 }   # engine default for a manifest without games

  # the game it was made in
  $origin = ''
  $av = [regex]::Match($main, 'local authoredVersion="(\w+)"')
  if ($av.Success -and $GameById.ContainsKey($av.Groups[1].Value)) { $origin = $av.Groups[1].Value }
  if (-not $origin) {
    foreach ($id in $listedIds) { if ($GameById[$id].Gen -eq $gen) { $origin = $id; break } }
  }
  if (-not $origin) { $origin = (Get-GenGames $gen)[0].Id }

  $id = if ($json.PSObject.Properties['id']) { [string]$json.id } else { (Split-Path -Leaf $root) }
  $name = if ($json.PSObject.Properties['name']) { [string]$json.name } else { $id }

  return [pscustomobject]@{
    Source = $src; Root = $root; Temp = $tmp; FolderName = (Split-Path -Leaf $root)
    ManifestPath = $manifestPath; ManifestRaw = $raw; ManifestFixed = $fixed
    ListedGames = $listedIds; Entry = $entry; MainPath = $mainPath; Main = $main
    Generation = $gen; Origin = $origin; Id = $id; Name = $name; Manifest = $json
    Findings = @()
  }
}

# ---------------------------------------------------------------- analyse
function New-Finding([string]$title, [string]$scope, [string]$note, [bool]$check) {
  [pscustomobject]@{ Title = $title; Scope = $scope; Note = $note; Check = $check }
}

function Get-Findings($mod) {
  $f = New-Object System.Collections.ArrayList
  $main = $mod.Main
  if ($mod.ManifestFixed) {
    [void]$f.Add((New-Finding 'manifest.json "games" line was broken (the game would refuse the mod) - rewritten' 'all' '' $false))
  }
  if (-not $main) {
    [void]$f.Add((New-Finding "No $($mod.Entry) found - only the game list can be changed" 'all' 'Check' $true))
    return ,$f
  }
  if ($mod.Generation -ne 3) {
    [void]$f.Add((New-Finding "Gen $($mod.Generation) mod: only the game list is changed" 'all' 'Gen 1/2 content is not checked by this tool - test it in each game.' $true))
    return ,$f
  }

  # -- content registries: mod.content.<reg>:<op>("ID"
  $regs = @{}
  foreach ($m in [regex]::Matches($main, 'mod\.content\.(\w+):(\w+)\(\s*"((?:[^"\\]|\\.)*)"')) {
    $reg = $m.Groups[1].Value; $op = $m.Groups[2].Value; $rid = $m.Groups[3].Value
    if ($op -in @('get', 'ids', 'has', 'list', 'all')) { continue }
    if (-not $regs.ContainsKey($reg)) { $regs[$reg] = New-Object System.Collections.Generic.HashSet[string] }
    [void]$regs[$reg].Add($rid)
  }
  foreach ($reg in ($regs.Keys | Sort-Object)) {
    $ids = @($regs[$reg]); $n = $ids.Count
    $sample = (($ids | Sort-Object | Select-Object -First 6) -join ', ') + $(if ($n -gt 6) { ', ...' } else { '' })
    switch ($reg) {
      'pokemon' {
        $other = @($ids | Where-Object { $_ -ne 'DEOXYS' })
        if ($other.Count) {
          [void]$f.Add((New-Finding "Pokemon data/sprites: $($other.Count) ($((($other | Sort-Object | Select-Object -First 6) -join ', '))$(if ($other.Count -gt 6) {', ...'}))" 'all' '' $false))
        }
        if ($ids -contains 'DEOXYS') {
          [void]$f.Add((New-Finding 'Deoxys edited' 'all' 'Deoxys has different stats in each game; the mod will give it the same stats everywhere.' $true))
        }
      }
      'moves'      { [void]$f.Add((New-Finding "Moves: $n ($sample)" 'all' '' $false)) }
      'items'      { [void]$f.Add((New-Finding "Items: $n ($sample)" 'all' 'Key items differ between games - check any key item edits.' $true)) }
      'trainers'   { [void]$f.Add((New-Finding "Trainers: $n ($sample)" 'sister' 'Trainer numbers only match in the sister game.' $true)) }
      'encounters' { [void]$f.Add((New-Finding "Wild encounters: $n ($sample)" 'sister' 'Same maps in the sister game; your lists replace its version-exclusive Pokemon.' $true)) }
      'maps'       { [void]$f.Add((New-Finding "Maps: $n ($sample)" 'sister' 'Sister games share the same maps.' $true)) }
      'text'       { [void]$f.Add((New-Finding "Game text: $n ($sample)" 'sister' 'Text can point at the game''s own script data - test it.' $true)) }
      'map_scripts'{ [void]$f.Add((New-Finding "Map scripts: $n ($sample)" 'original' 'Scripts point into the original game''s data.' $false)) }
      default      { [void]$f.Add((New-Finding "Other content ($reg): $n ($sample)" 'original' 'Not recognised by the converter.' $false)) }
    }
  }

  # -- custom maps (Gen3CustomMapRuntime)
  $am = [regex]::Match($main, 'local authoredMaps=(\{)')
  if ($am.Success) {
    $blk = Get-LuaBlock $main $am.Groups[1].Index
    if (Test-BlockHasEntries $blk) {
      [void]$f.Add((New-Finding 'New maps made in the editor' 'sister' 'The converter lets them load in every game you pick.' $true))
    }
  }

  # -- links to another game's import
  if ($main -match 'frLink\.install\(mod,') {
    [void]$f.Add((New-Finding 'Uses FireRed maps/tilesets (FireRed Maps link)' 'original' 'Built for an Emerald project.' $false))
  }
  if ($main -match 'emLink\.install\(mod,') {
    [void]$f.Add((New-Finding 'Uses Emerald maps/tilesets (Emerald Maps link)' 'frlg' 'Players also need Emerald imported.' $true))
  }

  # -- native cache edits (Gen3Native)
  $nm = [regex]::Match($main, 'local native\s*=\s*(\{)')
  if ($nm.Success) {
    $native = Get-LuaBlock $main $nm.Groups[1].Index
    $dex = Get-SubBlock $native 'dex'
    if (Test-BlockHasEntries $dex) {
      $c = [regex]::Matches($dex, '\[\d+\]\s*=').Count
      [void]$f.Add((New-Finding "Pokedex entries: $c" 'all' '' $false))
    }
    $assets = Get-SubBlock $native 'assets'
    if (Test-BlockHasEntries $assets) {
      $groups = [ordered]@{ pokemon = @(); anims = @(); ow = @(); trainers = @(); rse = @(); screens = @() }
      foreach ($a in [regex]::Matches($assets, '\["data/generated/gba/([^"]+)"\]\s*=')) {
        $p = $a.Groups[1].Value
        if ($p -like 'pokemon/battle_anims/*') { $groups.anims += $p }
        elseif ($p -like 'pokemon/*') { $groups.pokemon += $p }
        elseif ($p -like 'ow/*') { $groups.ow += $p }
        elseif ($p -like 'trainers/*') { $groups.trainers += $p }
        elseif ($p -like 'birch/*' -or $p -like 'rse/*') { $groups.rse += $p }
        else { $groups.screens += $p }
      }
      if ($groups.pokemon.Count)  { [void]$f.Add((New-Finding "Pokemon pictures from the game cache: $($groups.pokemon.Count)" 'all' '' $false)) }
      if ($groups.anims.Count)    { [void]$f.Add((New-Finding "Battle animation art: $($groups.anims.Count)" 'all' 'Check it in each game.' $true)) }
      if ($groups.ow.Count)       { [void]$f.Add((New-Finding "Overworld sprites: $($groups.ow.Count) ($((($groups.ow | Select-Object -First 4) -join ', ')))" 'sister' 'Overworld sprite numbers only match in the sister game.' $false)) }
      if ($groups.trainers.Count) { [void]$f.Add((New-Finding "Trainer pictures: $($groups.trainers.Count) ($((($groups.trainers | Select-Object -First 4) -join ', ')))" 'sister' 'Trainer picture numbers only match in the sister game.' $false)) }
      if ($groups.rse.Count)      { [void]$f.Add((New-Finding "Ruby/Sapphire/Emerald screen art: $($groups.rse.Count)" 'rse' '' $true)) }
      if ($groups.screens.Count)  { [void]$f.Add((New-Finding "Menu/screen art: $($groups.screens.Count) ($((($groups.screens | Select-Object -First 3) -join ', ')))" 'layout' 'FR/LG and R/S/E draw their screens differently.' $true)) }
    }
    if (Test-BlockHasEntries (Get-SubBlock $native 'items'))      { [void]$f.Add((New-Finding 'Item names/descriptions in the bag' 'all' 'Key items differ between games.' $true)) }
    if (Test-BlockHasEntries (Get-SubBlock $native 'animations')) { [void]$f.Add((New-Finding 'Battle animations' 'all' 'Check them in each game.' $true)) }
    if (Test-BlockHasEntries (Get-SubBlock $native 'help'))       { [void]$f.Add((New-Finding 'Help system pages' 'frlg' 'Only FireRed/LeafGreen have the Help system.' $false)) }
    $ber = Get-SubBlock $native 'berries'
    if ((Test-BlockHasEntries (Get-SubBlock $ber 'flavors')) -or (Test-BlockHasEntries (Get-SubBlock $ber 'names'))) {
      [void]$f.Add((New-Finding 'Berry / Pokeblock edits' 'rse' 'Only Ruby/Sapphire/Emerald have Pokeblocks.' $false))
    }
    $audio = Get-SubBlock $native 'audio'
    if (Test-BlockHasEntries (Get-SubBlock $audio 'cries')) { [void]$f.Add((New-Finding 'Pokemon cries' 'all' '' $false)) }
    foreach ($k in @('songs', 'sounds', 'mapSongs')) {
      if (Test-BlockHasEntries (Get-SubBlock $audio $k)) {
        [void]$f.Add((New-Finding "Music/sound ($k)" 'sister' 'Song and sound numbers only match in the sister game.' $false))
      }
    }
  }

  # -- the mod's own picture files
  $pics = @(Get-ChildItem -LiteralPath $mod.Root -Recurse -File -Include *.png, *.rgba -ErrorAction SilentlyContinue)
  if ($pics.Count) { [void]$f.Add((New-Finding "Picture files in the mod: $($pics.Count)" 'all' '' $false)) }

  if ($f.Count -eq 0) { [void]$f.Add((New-Finding 'Nothing game-specific found' 'all' '' $false)) }
  return ,$f
}

# status of one finding on one game: OK / Check / No
function Get-Status($finding, [string]$game, $mod) {
  $safe = Get-SafeGames $finding.Scope $mod.Origin $mod.Generation
  if ($safe -notcontains $game) { return 'No' }
  if ($finding.Check -and $game -ne $mod.Origin) { return 'Check' }
  return 'OK'
}

function Get-Problems($mod, [string[]]$targets) {
  $out = @()
  foreach ($fd in $mod.Findings) {
    $bad = @($targets | Where-Object { (Get-Status $fd $_ $mod) -eq 'No' })
    if ($bad.Count) { $out += "$($fd.Title) -> won't work on: $((($bad | ForEach-Object { $GameById[$_].Label }) -join ', '))" }
  }
  return ,$out
}

function Get-SafeTargets($mod) {
  @(Get-GenGames $mod.Generation | Where-Object {
      $g = $_.Id
      -not @($mod.Findings | Where-Object { (Get-Status $_ $g $mod) -eq 'No' }).Count
    } | ForEach-Object { $_.Id })
}

# ---------------------------------------------------------------- convert
# The converted manifest text, main.lua text and notes for one mod; nothing is
# written. $targets = games of the mod's own generation to make it work on.
function Get-Conversion($mod, [string[]]$targets, [bool]$force) {
  $targets = @($GameList | Where-Object { $targets -contains $_.Id -and $_.Gen -eq $mod.Generation } | ForEach-Object { $_.Id })
  if ($targets.Count -eq 0) { throw "Pick at least one Gen $($mod.Generation) game for $($mod.Name)." }
  $problems = Get-Problems $mod $targets
  if ($problems.Count -and -not $force) {
    throw ("Some of $($mod.Name) won't work on the games picked:`n  " + ($problems -join "`n  ") + "`nUntick those games, or tick 'Convert anyway' (-Force).")
  }

  # manifest: rewrite only the games line, keep everything else as written.
  # Games of other generations the mod already listed stay listed.
  $allGames = @($GameList | Where-Object {
      ($targets -contains $_.Id) -or (($mod.ListedGames -contains $_.Id) -and $_.Gen -ne $mod.Generation)
    } | ForEach-Object { $_.Id })
  $gamesJson = '"games": [' + (($allGames | ForEach-Object { '"' + $_ + '"' }) -join ', ') + ']'
  $raw = $mod.ManifestRaw
  $gm = [regex]::Match($raw, '"games"\s*:\s*\[[^\]]*\](\s*,\s*\[[^\]]*\])*')
  if ($gm.Success) {
    $newManifest = $raw.Remove($gm.Index, $gm.Length).Insert($gm.Index, $gamesJson)
  } else {
    $anchor = [regex]::Match($raw, '(?m)^(\s*)"game_version"\s*:[^\r\n]*,[ \t]*\r?\n')
    if (-not $anchor.Success) { $anchor = [regex]::Match($raw, '(?m)^(\s*)"entry"\s*:[^\r\n]*,[ \t]*\r?\n') }
    if ($anchor.Success) {
      $nl = if ($raw.Contains("`r`n")) { "`r`n" } else { "`n" }
      $newManifest = $raw.Insert($anchor.Index + $anchor.Length, $anchor.Groups[1].Value + $gamesJson + ',' + $nl)
    } else {
      $brace = $raw.IndexOf('{')
      $newManifest = $raw.Insert($brace + 1, "`n  " + $gamesJson + ',')
    }
  }
  try { $check = $newManifest | ConvertFrom-Json } catch { throw "Converted manifest is not valid JSON: $($_.Exception.Message)" }
  if ((@($check.games) -join ',') -ne ($allGames -join ',')) { throw 'Converted manifest games list did not come out right.' }

  # main.lua: let editor-made maps load in every picked game
  $main = $mod.Main
  $patches = @()
  $am = [regex]::Match($main, 'local authoredMaps=(\{)')
  $needMapPatch = $false
  if ($am.Success) { $needMapPatch = Test-BlockHasEntries (Get-LuaBlock $main $am.Groups[1].Index) }
  if ($needMapPatch -and ($targets.Count -gt 1 -or $targets[0] -ne $mod.Origin)) {
    $old1 = 'local authoredVersion="' + $mod.Origin + '"'
    $old2 = 'return version == authoredVersion and authoredMaps[id] == true'
    $c1 = ([regex]::Matches($main, [regex]::Escape($old1))).Count
    $c2 = ([regex]::Matches($main, [regex]::Escape($old2))).Count
    if ($c1 -eq 1 -and $c2 -eq 1) {
      $set = ($targets | ForEach-Object { '["' + $_ + '"]=true' }) -join ','
      $main = $main.Replace($old1, $old1 + '; local authoredTargets={' + $set + '}')
      $main = $main.Replace($old2, 'return authoredTargets[version] == true and authoredMaps[id] == true')
      $patches += 'main.lua: new maps now load in ' + (($targets | ForEach-Object { $GameById[$_].Label }) -join ', ')
    } elseif (-not $force) {
      throw "$($mod.Name): main.lua's map code isn't in the shape this converter knows; new maps would only load in $($GameById[$mod.Origin].Label). Tick 'Convert anyway' to convert regardless."
    } else { $patches += "main.lua: map code not recognised - new maps still only load in $($GameById[$mod.Origin].Label)" }
  }
  return [pscustomobject]@{ Targets = $targets; AllGames = $allGames; Manifest = $newManifest; Main = $main; Patches = $patches; Problems = $problems }
}

# A zip with forward-slash entries and one folder at the top, like the editor's.
function Write-ModZip([string]$dir, [string]$zip, [string]$top) {
  if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
  $fs = [System.IO.File]::Open($zip, [System.IO.FileMode]::CreateNew)
  try {
    $za = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
      $base = (Resolve-Path -LiteralPath $dir).Path.TrimEnd('\', '/')
      foreach ($file in Get-ChildItem -LiteralPath $dir -Recurse -File) {
        $rel = $file.FullName.Substring($base.Length + 1).Replace('\', '/')
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $file.FullName, $top + '/' + $rel)
      }
    } finally { $za.Dispose() }
  } finally { $fs.Dispose() }
}

function Format-Games([string[]]$ids) {
  if (-not $ids -or $ids.Count -eq 0) { return '(no games list)' }
  return (($ids | ForEach-Object { $GameById[$_].Label }) -join ', ')
}

function Get-FindingLines($mod, [string[]]$targets, [string]$indent) {
  $lines = @()
  foreach ($fd in $mod.Findings) {
    $row = ($targets | ForEach-Object { $GameById[$_].Short + '=' + (Get-Status $fd $_ $mod) }) -join '  '
    $lines += "$indent- $($fd.Title)"
    if ($row) { $lines += "$indent    $row" }
    if ($fd.Note) { $lines += "$indent    $($fd.Note)" }
  }
  return ,$lines
}

function Convert-Mod($mod, [string[]]$targets, [bool]$force) {
  $c = Get-Conversion $mod $targets $force

  if (-not (Test-Path -LiteralPath $OutDir)) { [void](New-Item -ItemType Directory -Path $OutDir) }
  $dest = Join-Path $OutDir $mod.FolderName
  if ((Resolve-Path -LiteralPath $mod.Root).Path -eq [System.IO.Path]::GetFullPath($dest)) { throw 'Output would overwrite the original mod.' }
  if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
  Copy-Item -LiteralPath $mod.Root -Destination $dest -Recurse
  Write-Text (Join-Path $dest 'manifest.json') $c.Manifest
  if ($c.Main -ne $mod.Main) { Write-Text (Join-Path $dest $mod.Entry) $c.Main }
  $zip = Join-Path $OutDir ($mod.FolderName + '.zip')
  Write-ModZip $dest $zip $mod.FolderName

  $lines = @(
    "Pash's Mod Converter $ToolVersion - $(Get-Date -Format 'yyyy-MM-dd HH:mm')",
    "Mod:        $($mod.Name) ($($mod.Id))",
    "From:       $($mod.Source)",
    "Made in:    $($GameById[$mod.Origin].Label)",
    "Was for:    $(Format-Games $mod.ListedGames)",
    "Now for:    $(Format-Games $c.AllGames)",
    '',
    'What the mod changes:'
  )
  $lines += Get-FindingLines $mod $c.Targets '  '
  if ($c.Problems.Count) { $lines += ''; $lines += 'CONVERTED ANYWAY - these parts will not work:'; $lines += ($c.Problems | ForEach-Object { '  ! ' + $_ }) }
  if ($c.Patches.Count) { $lines += ''; $lines += 'Changes to main.lua:'; $lines += ($c.Patches | ForEach-Object { '  - ' + $_ }) }
  $lines += ''
  $lines += 'Output:'
  $lines += "  $dest"
  $lines += "  $zip"
  $lines += ''
  $lines += 'Notes:'
  $lines += '  - Same mod id as the original: install this copy in place of it.'
  $lines += '  - Re-saving the mod in the Content Editor sets it back to one game; run the converter again after.'
  $lines += '  - "Check" = should work, but try it in that game before sharing.'
  $report = Join-Path $OutDir ($mod.FolderName + ' - conversion report.txt')
  Write-Text $report (($lines -join "`r`n") + "`r`n")

  return [pscustomobject]@{ Folder = $dest; Zip = $zip; Report = $report; Text = ($lines -join "`r`n"); Problems = $c.Problems }
}

# ---------------------------------------------------------------- bundle
function ConvertTo-SafeId([string]$text, [string]$fallback) {
  $id = ($text -replace '[^A-Za-z0-9_-]+', '_').Trim('_')
  if (-not $id) { $id = $fallback }
  return $id
}

function ConvertTo-LuaString([string]$text) {
  '"' + ($text.Replace('\', '\\').Replace('"', '\"').Replace("`r", '\r').Replace("`n", '\n')) + '"'
}

function ConvertTo-JsonText($value) {
  if ($null -eq $value) { return 'null' }
  if ($value -is [string]) { return (ConvertTo-Json -InputObject $value -Compress) }
  return (ConvertTo-Json -InputObject $value -Compress -Depth 10)
}

function Get-ManifestValue($mod, [string]$key) {
  if ($mod.Manifest -and $mod.Manifest.PSObject.Properties[$key]) { return $mod.Manifest.$key }
  return $null
}

# id of a dependency / conflict entry ("other_mod" or {"id": "other_mod", ...})
function Get-SpecId($spec) {
  if ($spec -is [string]) { return $spec }
  if ($spec -and $spec.PSObject.Properties['id']) { return [string]$spec.id }
  return $null
}

# The in-game switch label: the game menus fit about 16 characters.
function Get-PartLabel([string]$name) {
  $l = $name.ToUpper().Trim()
  if ($l.Length -gt 16) { $l = $l.Substring(0, 16).TrimEnd() }
  return $l
}

$BundleLua = @'
-- Pash's Modloader bundle, made by Mod Converter @@VERSION@@.
--
-- Every mod below sits unchanged in parts/<id>/. Each has an ON/OFF switch in
-- START > MODS > @@NAME@@ > MOD OPTIONS (and the launcher's mod settings).
-- A part runs only while its switch is ON and it is made for the game being
-- played. Switch changes take effect the next time the game starts.
local PARTS = {
@@PARTS@@
}

return function(mod)
  local schema = {}
  for _, p in ipairs(PARTS) do
    schema[#schema + 1] = { key = "on_" .. p.id, type = "toggle", label = p.label, default = true }
  end
  mod.options:define(schema)

  -- the game being played; without engine access, fall back to generation
  local version
  do
    local ok, GameVersion = pcall(require, "src.core.GameVersion")
    if ok and type(GameVersion) == "table" and type(GameVersion.get) == "function" then
      local okV, v = pcall(GameVersion.get)
      if okV and type(v) == "string" then version = v end
    end
  end
  local function madeForThisGame(p)
    if version then
      for _, g in ipairs(p.games) do if g == version then return true end end
      return #p.games == 0
    end
    for _, gen in ipairs(p.gens) do if gen == mod.generation then return true end end
    return #p.gens == 0
  end

  -- What a part sees as `mod`: the bundle's mod, pointed at the part's folder.
  local function partApi(p)
    local dir = p.dir
    local function inside(rel)
      if rel == nil or rel == "" then return dir end
      return dir .. "/" .. rel
    end
    local api = setmetatable({}, { __index = mod })
    api.path = mod.path .. "/" .. dir
    -- What the part changed, so a part that crashes can be undone the way
    -- the loader undoes a crashing mod: records put back, handlers removed.
    local undo, removers = {}, {}
    local function track(remove)
      if type(remove) == "function" then removers[#removers + 1] = remove end
      return remove
    end
    -- own events / hooks tables: editor mods replace events.on on the table
    -- they are given, and that must not reach the next part
    api.events = setmetatable({
      on = function(_, name, callback, priority) return track(mod.events:on(name, callback, priority)) end,
    }, { __index = mod.events })
    api.hooks = setmetatable({
      wrap = function(_, name, callback, priority) return track(mod.hooks:wrap(name, callback, priority)) end,
    }, { __index = mod.hooks })
    local WRITES = { register = true, override = true, patch = true, remove = true }
    local function copy(v)
      if type(v) ~= "table" then return v end
      local out = {}
      for k, c in pairs(v) do out[k] = copy(c) end
      return out
    end
    api.content = setmetatable({}, { __index = function(t, name)
      local real = mod.content[name]
      if type(real) ~= "table" then return real end
      local view = setmetatable({}, { __index = function(v, method)
        local fn = real[method]
        if type(fn) ~= "function" then return fn end
        local call
        if WRITES[method] then
          call = function(_, id, ...)
            local ok, before = pcall(real.get, real, id)
            if ok then undo[#undo + 1] = { real = real, name = name, id = id, before = copy(before) } end
            return fn(real, id, ...)
          end
        else
          call = function(_, ...) return fn(real, ...) end
        end
        rawset(v, method, call)
        return call
      end })
      rawset(t, name, view)
      return view
    end })
    api._bundleUndo = function()
      for i = #removers, 1, -1 do pcall(removers[i]) end
      for i = #undo, 1, -1 do
        local u = undo[i]
        -- a record that didn't resolve before is left alone: removing it
        -- could delete a base-game record the registry can't see
        if u.before ~= nil then
          local ok, err = pcall(u.real.override, u.real, u.id, u.before)
          if not ok then ok = pcall(u.real.patch, u.real, u.id, u.before) end
          if not ok then mod.log:warn("could not undo the change to %s.%s: %s", tostring(u.name), tostring(u.id), tostring(err)) end
        end
      end
    end
    function api:read(rel) return mod:read(inside(rel)) end
    function api:list(rel) return mod:list(inside(rel)) end
    function api:info(rel) return mod:info(inside(rel)) end
    local assets = mod.assets
    api.assets = setmetatable({
      path = function(_, rel) return assets:path(inside(rel)) end,
      image = function(_, rel) return assets:image(inside(rel)) end,
      list = function(_, rel) return assets:list(inside(rel)) end,
      info = function(_, rel) return assets:info(inside(rel)) end,
    }, { __index = assets })
    -- a part's own options join the bundle's list, shown under its switch
    local prefix = p.id .. "__"
    api.options = {
      define = function(_, rows)
        for _, row in ipairs(rows) do
          local copy = {}
          for k, v in pairs(row) do copy[k] = v end
          copy.key = prefix .. row.key
          if copy.label then copy.label = "  " .. copy.label end
          if type(row.visible_if) == "table" and type(row.visible_if.key) == "string" then
            local cond = {}
            for k, v in pairs(row.visible_if) do cond[k] = v end
            cond.key = prefix .. cond.key
            copy.visible_if = cond
          else
            copy.visible_if = { key = "on_" .. p.id, equals = true }
          end
          schema[#schema + 1] = copy
        end
        mod.options:define(schema)
        return rows
      end,
      get = function(_, key) return mod.options:get(prefix .. key) end,
    }
    return api
  end

  for _, p in ipairs(PARTS) do
    if mod.options:get("on_" .. p.id) == false then
      mod.log:info("%s is switched off", p.name)
    elseif not madeForThisGame(p) then
      mod.log:info("%s is not made for this game", p.name)
    else
      local api = partApi(p)
      local body = mod:read(p.dir .. "/" .. p.entry)
      local ok, result = false, "missing " .. p.dir .. "/" .. p.entry
      if body then
        local chunk, err = load(body, "@" .. api.path .. "/" .. p.entry)
        if chunk then ok, result = pcall(chunk, api) else result = err end
        if ok and type(result) == "function" then ok, result = pcall(result, api) end
      end
      -- one broken part is undone, reported and skipped; the others still run
      if not ok then
        api._bundleUndo()
        mod.log:error("%s did not load (its changes were undone): %s", p.name, tostring(result))
      end
    end
  end
end
'@

# $targets = $null keeps each mod's own games; otherwise each mod is converted
# to the targets of its own generation first.
function Get-BundlePlan($mods, $targets, [bool]$force, [string]$name) {
  if (-not $mods -or @($mods).Count -lt 2) { throw 'Add at least two mods to make a bundle.' }
  if (-not $name) { $name = "Pash's Mod Bundle" }
  $bundleId = ConvertTo-SafeId $name 'Pash_Bundle'
  $parts = @(); $seen = @{}; $problems = @(); $notes = @()
  foreach ($m in $mods) {
    $partId = ConvertTo-SafeId $m.Id 'part'
    if ($seen.ContainsKey($partId.ToLower())) { throw "Two of the mods have the same id ($partId). Remove one." }
    if ($partId -eq $bundleId) { throw "The bundle can't have the same id as one of its mods ($partId). Pick another bundle name." }
    $seen[$partId.ToLower()] = $true
    $conv = $null
    $games = @($m.ListedGames)
    if ($null -ne $targets) {
      $own = @($targets | Where-Object { $GameById[$_].Gen -eq $m.Generation })
      if ($own.Count) {
        $conv = Get-Conversion $m $own $force
        $games = @($conv.AllGames)
        $problems += @($conv.Problems | ForEach-Object { "$($m.Name): $_" })
      } else { $notes += "$($m.Name): no Gen $($m.Generation) game ticked - kept its own games." }
    }
    # a broken games line is still repaired when the mod keeps its own games
    if (-not $conv -and $m.ManifestFixed) {
      $own = @($m.ListedGames | Where-Object { $GameById[$_].Gen -eq $m.Generation })
      if ($own.Count) { $conv = Get-Conversion $m $own $true }
    }
    # no games list = the engine's legacy reading: Gen 1 only
    if ($games.Count -eq 0) { $games = @(Get-GenGames 1 | ForEach-Object { $_.Id }) }
    $parts += [pscustomobject]@{ Mod = $m; Id = $partId; Label = (Get-PartLabel $m.Name); Games = $games; Conversion = $conv }
  }
  # conflicts between two parts
  $ids = @($parts | ForEach-Object { $_.Mod.Id })
  foreach ($p in $parts) {
    foreach ($key in @('conflicts', 'incompatible')) {
      foreach ($spec in @(Get-ManifestValue $p.Mod $key)) {
        $sid = Get-SpecId $spec
        if ($sid -and ($ids -contains $sid)) { $problems += "$($p.Mod.Name) says it can't be used with $sid." }
      }
    }
  }
  return [pscustomobject]@{ Name = $name; Id = $bundleId; Parts = $parts; Problems = $problems; Notes = $notes }
}

function New-Bundle($mods, $targets, [bool]$force, [string]$name) {
  $plan = Get-BundlePlan $mods $targets $force $name
  if ($plan.Problems.Count -and -not $force) {
    throw ("Some of the bundle won't work:`n  " + ($plan.Problems -join "`n  ") + "`nFix those, or tick 'Convert anyway' (-Force).")
  }
  $parts = $plan.Parts
  $partIds = @($parts | ForEach-Object { $_.Mod.Id })

  # ---- bundle manifest
  $games = @($GameList | Where-Object { $g = $_.Id; @($parts | Where-Object { $_.Games -contains $g }).Count } | ForEach-Object { $_.Id })
  $rank = @{ content = 0; overhaul = 1; total_conversion = 2 }
  $profile = 'content'; $api = 2; $perms = @(); $experimental = $false
  $deps = @(); $opt = @(); $conf = @(); $inc = @(); $depSeen = @{}
  $gameVersion = $null
  foreach ($p in $parts) {
    $pr = [string](Get-ManifestValue $p.Mod 'profile')
    if ($pr -and $rank.ContainsKey($pr) -and $rank[$pr] -gt $rank[$profile]) { $profile = $pr }
    $a = Get-ManifestValue $p.Mod 'api'
    if ($a -and [int]$a -gt $api) { $api = [int]$a }
    $perms += @(Get-ManifestValue $p.Mod 'permissions' | Where-Object { $_ })
    if ((Get-ManifestValue $p.Mod 'experimental') -eq $true) { $experimental = $true }
    if (-not $gameVersion) { $gameVersion = Get-ManifestValue $p.Mod 'game_version' }
    foreach ($pair in @(@('dependencies', 'deps'), @('optional_dependencies', 'opt'), @('conflicts', 'conf'), @('incompatible', 'inc'))) {
      foreach ($spec in @(Get-ManifestValue $p.Mod $pair[0])) {
        $sid = Get-SpecId $spec
        if (-not $sid -or ($partIds -contains $sid)) { continue }
        $key = $pair[1] + ':' + $sid
        if ($depSeen.ContainsKey($key)) { continue }
        $depSeen[$key] = $true
        switch ($pair[1]) { 'deps' { $deps += , $spec } 'opt' { $opt += , $spec } 'conf' { $conf += , $spec } 'inc' { $inc += , $spec } }
      }
    }
  }
  if (-not $gameVersion) { $gameVersion = '>=0.0.0-dev <1.0.0' }
  $perms = @($perms | Select-Object -Unique)
  function J-Array($list) { '[' + ((@($list) | ForEach-Object { ConvertTo-JsonText $_ }) -join ', ') + ']' }
  $names = ($parts | ForEach-Object { $_.Mod.Name }) -join ', '
  $desc = "Bundle of $($parts.Count) mods: $names. Turn each one on or off in START > MODS > $($plan.Name) > MOD OPTIONS."
  $manifest = @(
    '{',
    "  `"id`": $(ConvertTo-JsonText $plan.Id),",
    "  `"name`": $(ConvertTo-JsonText $plan.Name),",
    '  "version": "1.0.0",',
    "  `"api`": $api,",
    '  "entry": "main.lua",',
    "  `"profile`": $(ConvertTo-JsonText $profile),",
    "  `"game_version`": $(ConvertTo-JsonText ([string]$gameVersion)),",
    "  `"games`": $(J-Array $games),",
    '  "gen2compat": false,',
    '  "category": "GAMEPLAY",',
    '  "priority": 100,',
    "  `"permissions`": $(J-Array $perms),",
    "  `"dependencies`": $(J-Array $deps),",
    "  `"optional_dependencies`": $(J-Array $opt),",
    "  `"conflicts`": $(J-Array $conf),",
    "  `"incompatible`": $(J-Array $inc),",
    "  `"experimental`": $(if ($experimental) { 'true' } else { 'false' }),",
    "  `"description`": $(ConvertTo-JsonText $desc)",
    '}'
  ) -join "`n"
  try { [void]($manifest | ConvertFrom-Json) } catch { throw "Bundle manifest is not valid JSON: $($_.Exception.Message)" }

  # ---- bundle main.lua
  $rows = foreach ($p in $parts) {
    $gens = @($p.Games | ForEach-Object { $GameById[$_].Gen } | Select-Object -Unique)
    '  { id = ' + (ConvertTo-LuaString $p.Id) + ', name = ' + (ConvertTo-LuaString $p.Mod.Name) +
      ', label = ' + (ConvertTo-LuaString $p.Label) + ', dir = ' + (ConvertTo-LuaString ('parts/' + $p.Id)) +
      ', entry = ' + (ConvertTo-LuaString $p.Mod.Entry.Replace('\', '/')) +
      ', games = { ' + (($p.Games | ForEach-Object { ConvertTo-LuaString $_ }) -join ', ') + ' }' +
      ', gens = { ' + ($gens -join ', ') + ' } },'
  }
  $menuName = $plan.Name.Replace("`r", ' ').Replace("`n", ' ')
  $lua = $BundleLua.Replace('@@VERSION@@', $ToolVersion).Replace('@@NAME@@', $menuName).Replace('@@PARTS@@', ($rows -join "`n"))
  $lua = $lua.Replace("`r`n", "`n")

  # ---- write
  if (-not (Test-Path -LiteralPath $OutDir)) { [void](New-Item -ItemType Directory -Path $OutDir) }
  $dest = Join-Path $OutDir $plan.Id
  foreach ($p in $parts) {
    if ((Resolve-Path -LiteralPath $p.Mod.Root).Path.StartsWith([System.IO.Path]::GetFullPath($dest))) { throw "$($p.Mod.Name) is inside the bundle's output folder - pick it from somewhere else." }
  }
  if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
  [void](New-Item -ItemType Directory -Path (Join-Path $dest 'parts'))
  foreach ($p in $parts) {
    $pd = Join-Path (Join-Path $dest 'parts') $p.Id
    Copy-Item -LiteralPath $p.Mod.Root -Destination $pd -Recurse
    if ($p.Conversion) {
      Write-Text (Join-Path $pd 'manifest.json') $p.Conversion.Manifest
      if ($p.Conversion.Main -ne $p.Mod.Main) { Write-Text (Join-Path $pd $p.Mod.Entry) $p.Conversion.Main }
    }
  }
  Write-Text (Join-Path $dest 'manifest.json') $manifest
  Write-Text (Join-Path $dest 'main.lua') $lua
  $zip = Join-Path $OutDir ($plan.Id + '.zip')
  Write-ModZip $dest $zip $plan.Id

  # ---- report
  $lines = @(
    "Pash's Mod Converter $ToolVersion - bundle - $(Get-Date -Format 'yyyy-MM-dd HH:mm')",
    "Bundle:     $($plan.Name) ($($plan.Id))",
    "Games:      $(Format-Games $games)",
    "Switches:   START > MODS > $($plan.Name) > MOD OPTIONS (changes apply when the game next starts)",
    '',
    'Mods in the bundle:'
  )
  foreach ($p in $parts) {
    $lines += "  * $($p.Mod.Name)  [switch: $($p.Label)]"
    $lines += "      From:    $($p.Mod.Source)"
    $lines += "      Runs on: $(Format-Games $p.Games)"
    $t = if ($p.Conversion) { $p.Conversion.Targets } else { @($p.Games | Where-Object { $GameById[$_].Gen -eq $p.Mod.Generation }) }
    $lines += Get-FindingLines $p.Mod $t '      '
    if ($p.Conversion) { foreach ($x in $p.Conversion.Patches) { $lines += "      * $x" } }
  }
  if ($plan.Notes.Count) { $lines += ''; $lines += 'Notes:'; $lines += ($plan.Notes | ForEach-Object { '  - ' + $_ }) }
  if ($plan.Problems.Count) { $lines += ''; $lines += 'MADE ANYWAY - these will not work:'; $lines += ($plan.Problems | ForEach-Object { '  ! ' + $_ }) }
  $lines += ''
  $lines += 'Output:'
  $lines += "  $dest"
  $lines += "  $zip"
  $lines += ''
  $lines += 'Good to know:'
  $lines += '  - Turn the separate copies of these mods OFF (or uninstall them) so they do not run twice.'
  $lines += '  - Every switch starts ON. A part that fails to load is undone, logged and skipped; the rest still run.'
  $report = Join-Path $OutDir ($plan.Id + ' - bundle report.txt')
  Write-Text $report (($lines -join "`r`n") + "`r`n")

  return [pscustomobject]@{ Folder = $dest; Zip = $zip; Report = $report; Text = ($lines -join "`r`n"); Problems = $plan.Problems }
}

function Close-Mod($mod) {
  if ($mod -and $mod.Temp -and (Test-Path -LiteralPath $mod.Temp)) { Remove-Item -LiteralPath $mod.Temp -Recurse -Force -ErrorAction SilentlyContinue }
}

function Load-ModInfo([string]$src) {
  $mod = Open-Mod $src
  $mod.Findings = Get-Findings $mod
  return $mod
}

# ---------------------------------------------------------------- command line
if ($NoGui) {
  if (-not $Path) { Write-Host 'Usage: ModConverter.ps1 -NoGui -Path <mod folder or .zip> [-Games a,b,c] [-Force]'; Write-Host '       ModConverter.ps1 -NoGui -Bundle -Name <name> -Path <mod1> <mod2> ... [-Games a,b,c] [-Force]'; exit 2 }
  $loaded = @()
  try {
    foreach ($p in $Path) { $loaded += Load-ModInfo $p }
    $targets = $null
    if ($Games) { $targets = @($Games -split '[,\s]+' | Where-Object { $_ } | ForEach-Object { Expand-GameToken $_ } | Select-Object -Unique) }
    if ($Bundle) {
      foreach ($m in $loaded) { Write-Host "Mod: $($m.Name)  (Gen $($m.Generation), made in $($GameById[$m.Origin].Label))" }
      $r = New-Bundle $loaded $targets ([bool]$Force) $Name
    } else {
      $mod = $loaded[0]
      Write-Host "Mod: $($mod.Name)  (Gen $($mod.Generation), made in $($GameById[$mod.Origin].Label))"
      if ($null -eq $targets) { $targets = @(Get-GenGames $mod.Generation | ForEach-Object { $_.Id }) }
      $r = Convert-Mod $mod $targets ([bool]$Force)
    }
    Write-Host ''
    Write-Host $r.Text
    exit 0
  } catch {
    Write-Host ''
    Write-Host ('ERROR: ' + $_.Exception.Message)
    exit 1
  } finally { foreach ($m in $loaded) { Close-Mod $m } }
}

# ---------------------------------------------------------------- window
. (Join-Path $ScriptDir 'ModConverterGui.ps1')
