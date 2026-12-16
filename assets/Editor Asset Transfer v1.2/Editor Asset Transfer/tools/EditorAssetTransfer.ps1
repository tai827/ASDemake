<#
  Pokemon Transfer
  Copies only the Pokemon side of a content editor mod - Pokemon, forms,
  evolutions, moves, items, types, abilities and their pictures - into a new
  mod, or into a mod you already have. No maps, scripts, trainers, wild
  encounters, text, shops or music.

  GUI:  EditorAssetTransfer.bat
  CLI:  powershell -File EditorAssetTransfer.ps1 -NoGui -Source <x.editor_project.lua | mod folder>
            -Name "New Mod Name" [-Id New_Mod_Id] [-ModsFolder <folder>] [-Game leafgreen]
        or  -Target <y.editor_project.lua | mod folder> [-Replace]     (add to an existing mod)
            [-NoPokemon] [-NoMoves] [-NoItems] [-NoTypes] [-NoAbilities] [-Check] [-Love <lovec.exe>]
#>
[CmdletBinding()]
param(
    [switch]$NoGui,
    [string]$Source,
    [string]$Name,
    [string]$Id,
    [string]$ModsFolder,
    [string]$Game,
    [string]$Target,
    [switch]$Replace,
    [switch]$NoPokemon,
    [switch]$NoMoves,
    [switch]$NoItems,
    [switch]$NoTypes,
    [switch]$NoAbilities,
    [switch]$Check,
    [string]$Love
)

$ErrorActionPreference = 'Stop'
$ToolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ToolDir
$CoreDir = Join-Path $ToolDir 'core'
$SettingsFile = Join-Path $RootDir 'settings.json'
$LogDir = Join-Path $RootDir 'logs'
$Games = @('firered', 'leafgreen', 'emerald', 'ruby', 'sapphire')
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# ---- small helpers -----------------------------------------------------------
function Resolve-Source {
    # A project file, or a mod folder -> @{ Project = <file>; ModDir = <folder>; Id = <name> }
    param([string]$Path)
    if (-not $Path) { throw 'Choose the mod to take the Pokemon from.' }
    $Path = $Path.Trim().Trim('"')
    $suffix = '.editor_project.lua'
    if (Test-Path -LiteralPath $Path -PathType Container) {
        $dir = $Path.TrimEnd('\', '/')
        $beside = $dir + $suffix
        $inside = Join-Path $dir 'editor_project.lua'
        if (Test-Path -LiteralPath $beside -PathType Leaf) { $file = $beside }
        elseif (Test-Path -LiteralPath $inside -PathType Leaf) { $file = $inside }
        else { throw ('No editor project found for this folder (expected ' + $beside + ').') }
        return @{ Project = $file; ModDir = $dir; Id = (Split-Path -Leaf $dir) }
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw ('File not found: ' + $Path) }
    $leaf = Split-Path -Leaf $Path
    if ($leaf -eq 'editor_project.lua') {
        $dir = Split-Path -Parent $Path
        return @{ Project = $Path; ModDir = $dir; Id = (Split-Path -Leaf $dir) }
    }
    if (-not $leaf.ToLower().EndsWith($suffix)) { throw 'Choose a <name>.editor_project.lua file (it sits in the editor''s mods folder).' }
    $dir = $Path.Substring(0, $Path.Length - $suffix.Length)
    return @{ Project = $Path; ModDir = $dir; Id = (Split-Path -Leaf $dir) }
}

function ConvertTo-ModId {
    param([string]$Text)
    $id = ($Text -replace '[^A-Za-z0-9_-]+', '_').Trim('_')
    return $id
}

function Find-Love {
    # The editor's own LOVE runs the Lua part (nothing else to install).
    param([string]$Given, [string[]]$Near)
    if ($Given) {
        if (Test-Path -LiteralPath $Given -PathType Leaf) { return $Given }
        throw ('LOVE not found at ' + $Given)
    }
    $folders = New-Object System.Collections.ArrayList
    foreach ($n in $Near) {
        if ($n) {
            [void]$folders.Add((Join-Path (Split-Path -Parent $n) 'love'))
            [void]$folders.Add((Join-Path $n 'love'))
        }
    }
    $parent = Split-Path -Parent $RootDir
    foreach ($name in @('Gen1Recomp-Content-Editor-main', 'Content Editor')) { [void]$folders.Add((Join-Path (Join-Path $parent $name) 'love')) }
    foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) { if ($base) { [void]$folders.Add((Join-Path $base 'LOVE')) } }
    foreach ($exe in @('lovec.exe', 'love.exe')) {
        foreach ($f in $folders) {
            $p = Join-Path $f $exe
            if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
            $p = Join-Path (Join-Path $f 'love-11.5-win64') $exe
            if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
        }
    }
    foreach ($exe in @('lovec', 'love')) {
        $cmd = Get-Command $exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd) { return $cmd.Source }
    }
    throw 'Could not find LOVE (love\lovec.exe in the content editor folder). Pick a mod that sits in the editor''s mods folder, or pass -Love <path to lovec.exe>.'
}

function ConvertTo-LuaString {
    param([string]$Text)
    return '"' + (($Text -replace '\\', '\\') -replace '"', '\"') + '"'
}

function Invoke-Core {
    # Runs the Lua part. Returns the report lines (tab separated fields).
    param([string]$LoveExe, [hashtable]$Job, [string]$WorkDir)
    $report = Join-Path $WorkDir 'report.txt'
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('return {')
    foreach ($key in @('source', 'sourceDir', 'target', 'targetDir', 'outProject', 'assetList', 'id', 'name', 'game')) {
        if ($Job[$key]) { $lines.Add('  ' + $key + ' = ' + (ConvertTo-LuaString ([string]$Job[$key])) + ',') }
    }
    $lines.Add('  report = ' + (ConvertTo-LuaString $report) + ',')
    if ($Job.replace) { $lines.Add('  replace = true,') }
    $groups = @()
    foreach ($g in $Job.groups) { $groups += ($g + ' = true') }
    $lines.Add('  groups = { ' + ($groups -join ', ') + ' },')
    $lines.Add('}')
    $jobFile = Join-Path $WorkDir 'job.lua'
    # the system code page, so LuaJIT can open paths with accented letters
    [System.IO.File]::WriteAllLines($jobFile, $lines, [System.Text.Encoding]::Default)

    $leaf = (Split-Path -Leaf $LoveExe).ToLower()
    if ($leaf -eq 'love.exe') {
        # love.exe is a window program: start it and wait
        $p = Start-Process -FilePath $LoveExe -ArgumentList @(('"' + $CoreDir + '"'), ('"' + $jobFile + '"')) -Wait -PassThru -WindowStyle Hidden
        $code = $p.ExitCode
    } else {
        $null = & $LoveExe $CoreDir $jobFile
        $code = $LASTEXITCODE
    }
    if (-not (Test-Path -LiteralPath $report)) { throw ('The Lua part did not finish (exit code ' + $code + '). LOVE used: ' + $LoveExe) }
    $out = [System.IO.File]::ReadAllLines($report)
    foreach ($l in $out) { if ($l.StartsWith("ERROR`t")) { throw ($l.Substring(6)) } }
    if ($out -notcontains 'OK') { throw 'The Lua part stopped early.' }
    return $out
}

function Format-Report {
    param([string[]]$Report, [bool]$Dry)
    $verb = 'Copied'
    if ($Dry) { $verb = 'Would copy' }
    $c = @{}
    $notes = New-Object System.Collections.Generic.List[string]
    $missing = New-Object System.Collections.Generic.List[string]
    $files = 0; $missingCount = 0; $game = ''
    $merge = @{}; $other = @{}; $kept = ''; $renumbered = ''; $mergeFiles = $null; $targetGame = ''
    foreach ($line in $Report) {
        $f = $line.Split("`t")
        switch ($f[0]) {
            'COUNT' { $c[$f[1]] = @([int]$f[2], [int]$f[3]) }
            'FILES' { $files = [int]$f[1]; $missingCount = [int]$f[2] }
            'MISSING' { $missing.Add($f[1]) }
            'NOTE' { $notes.Add($f[1]) }
            'GAME' { $game = $f[1] }
            'TARGETGAME' { $targetGame = $f[1] }
            'MERGE' { $merge[$f[1]] = @([int]$f[2], [int]$f[3], [int]$f[4], [int]$f[5], [int]$f[6], [int]$f[7]) }
            'OTHER' { $other[$f[1]] = @([int]$f[2], [int]$f[3], [int]$f[4]) }
            'KEPT' { $kept = $f[1] }
            'RENUMBERED' { $renumbered = $f[1] }
            'MERGEFILES' { $mergeFiles = @([int]$f[1], [int]$f[2], [int]$f[3], [int]$f[4]) }
        }
    }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('')
    if ($mergeFiles) {
        # adding to an existing mod
        $verb = 'Added'
        if ($Dry) { $verb = 'Would add' }
        $lines.Add('Source game: ' + $game + '.  Target game: ' + $targetGame)
        $labels = @{ pokemon = 'Pokemon'; moves = 'moves'; items = 'items' }
        foreach ($bag in @('pokemon', 'moves', 'items')) {
            $m = $merge[$bag]
            if ($m) {
                $lines.Add(('{0} {1} {2} ({3} new, {4} changed game {2})' -f $verb, $m[0], $labels[$bag], $m[1], ($m[0] - $m[1])))
                if ($m[2] -gt 0) { $lines.Add(('  {0} the target already had were replaced with the source''s version' -f $m[2])) }
                if ($m[3] -gt 0) { $lines.Add(('  {0} the target already has its own version of: kept as they are' -f $m[3])) }
                if ($m[4] -gt 0) { $lines.Add(('  {0} were already there and identical' -f $m[4])) }
                if ($m[5] -gt 0) { $lines.Add(('  {0} got a new number because the target uses theirs for something else' -f $m[5])) }
            }
        }
        if ($kept) { $lines.Add('Kept the target''s own: ' + $kept) }
        if ($renumbered) { $lines.Add('New numbers: ' + $renumbered) }
        $names = [ordered]@{ gen3Forms = 'forms lists'; types = 'types'; type_matchups = 'type match-ups'; gen3BattlePositions = 'sprite offsets (Pokemon > Positions)'
            gen3Assets = 'icons / item pictures'; gen3DexText = 'Pokedex descriptions'; cries = 'cries'; gen3Animations = 'move animations'
            gen3Behaviors = 'custom abilities / effects'; eggMoves = 'egg move lists' }
        foreach ($key in $names.Keys) {
            $o = $other[$key]
            if ($o) {
                $text = ('{0} {1} {2}' -f $verb, $o[0], $names[$key])
                if ($o[2] -gt 0) { $text += (', {0} got extra forms' -f $o[2]) }
                if ($o[1] -gt 0) { $text += (' ({0} already in the target, kept)' -f $o[1]) }
                $lines.Add($text)
            }
        }
        $copyVerb = 'Copied'
        if ($Dry) { $copyVerb = 'Would copy' }
        $text = ('{0} {1} picture and data files' -f $copyVerb, $mergeFiles[0])
        if ($mergeFiles[1] -gt 0) { $text += (', {0} were already there' -f $mergeFiles[1]) }
        if ($mergeFiles[2] -gt 0) { $text += (', {0} went to assets\transfer (the target has other files with those names)' -f $mergeFiles[2]) }
        $lines.Add($text)
        if ($mergeFiles[3] -gt 0) {
            $lines.Add(('! {0} files the project points at are not in the source mod folder (left out):' -f $mergeFiles[3]))
            foreach ($m in $missing) { $lines.Add('    ' + $m) }
        }
        foreach ($n in $notes) { $lines.Add('! ' + $n) }
        $lines.Add('Not touched: the target''s maps, scripts, trainers, wild encounters, text and everything else it has.')
        return $lines
    }
    if ($game) { $lines.Add('Source game: ' + $game) }
    if ($c.pokemon) { $lines.Add(('{0} {1} Pokemon: {2} new, {3} changed game Pokemon' -f $verb, $c.pokemon[0], $c.pokemon[1], ($c.pokemon[0] - $c.pokemon[1]))) }
    if ($c.forms) { $lines.Add(('  {0} Pokemon with forms ({1} extra forms: megas, regional forms, ...)' -f $c.forms[0], $c.forms[1])) }
    if ($c.evolutions) { $lines.Add(('  {0} evolutions' -f $c.evolutions[0])) }
    if ($c.gen3BattlePositions) { $lines.Add(('  {0} sprite offsets (the front/back Y set under Pokemon > Positions)' -f $c.gen3BattlePositions[0])) }
    if ($c.gen3DexText) { $lines.Add(('  {0} Pokedex descriptions' -f $c.gen3DexText[0])) }
    if ($c.cries) { $lines.Add(('  {0} cries' -f $c.cries[0])) }
    if ($c.moves) { $lines.Add(('{0} {1} moves: {2} new, {3} changed game moves' -f $verb, $c.moves[0], $c.moves[1], ($c.moves[0] - $c.moves[1]))) }
    if ($c.gen3Animations) { $lines.Add(('  {0} move animations' -f $c.gen3Animations[0])) }
    if ($c.items) { $lines.Add(('{0} {1} items: {2} new, {3} changed game items' -f $verb, $c.items[0], $c.items[1], ($c.items[0] - $c.items[1]))) }
    if ($c.types) { $lines.Add(('{0} {1} new/changed types and {2} type match-ups' -f $verb, $c.types[0], $(if ($c.type_matchups) { $c.type_matchups[0] } else { 0 }))) }
    elseif ($c.type_matchups) { $lines.Add(('{0} {1} type match-ups' -f $verb, $c.type_matchups[0])) }
    if ($c.gen3Behaviors) { $lines.Add(('{0} {1} custom abilities / effects' -f $verb, $c.gen3Behaviors[0])) }
    $lines.Add(('{0} {1} picture and data files (sprites, icons, item pictures)' -f $verb, $files))
    if ($missingCount -gt 0) {
        $lines.Add(('! {0} files the project points at are not in the mod folder (left out):' -f $missingCount))
        foreach ($m in $missing) { $lines.Add('    ' + $m) }
    }
    foreach ($n in $notes) { $lines.Add('! ' + $n) }
    $lines.Add('Left behind: maps, scripts, trainers, wild encounters, text, shops, music, screens.')
    return $lines
}

function Write-RunLog {
    param([string[]]$Lines)
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
        $file = Join-Path $LogDir ('transfer-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt')
        [System.IO.File]::WriteAllLines($file, $Lines)
        return $file
    } catch { return $null }
}

function New-Manifest {
    param([string]$ModId, [string]$ModName, [string]$GameId, [string]$SourceModDir)
    $gameVersion = '>=0.0.0-dev <1.0.0'
    $src = Join-Path $SourceModDir 'manifest.json'
    if (Test-Path -LiteralPath $src) {
        try {
            $m = [System.IO.File]::ReadAllText($src) | ConvertFrom-Json
            if ($m.game_version) { $gameVersion = [string]$m.game_version }
        } catch { }
    }
    $q = { param($s) '"' + (($s -replace '\\', '\\') -replace '"', '\"') + '"' }
    $lines = @(
        '{',
        ('  "id": ' + (& $q $ModId) + ','),
        ('  "name": ' + (& $q $ModName) + ','),
        '  "version": "0.1.0",',
        '  "api": 2,',
        '  "entry": "main.lua",',
        '  "profile": "content",',
        ('  "game_version": ' + (& $q $gameVersion) + ','),
        ('  "games": [' + (& $q $GameId) + '],'),
        '  "gen2compat": false,',
        '  "category": "GAMEPLAY",',
        '  "priority": 100,',
        '  "permissions": ["engine_internals"],',
        '  "dependencies": [],',
        '  "optional_dependencies": [],',
        '  "conflicts": [],',
        '  "incompatible": [],',
        '  "experimental": false,',
        '  "description": "Authored with the Gen1Recomp content editor"',
        '}'
    )
    return ($lines -join "`n") + "`n"
}

function Copy-Assets {
    # Lines "from<TAB>to", both relative to the mod folders. Never writes over a file.
    param([string]$ListFile, [string]$FromDir, [string]$ToDir, [scriptblock]$Log)
    $made = @{}
    $list = @([System.IO.File]::ReadAllLines($ListFile) | Where-Object { $_ })
    & $Log ('Copying ' + $list.Count + ' files...')
    foreach ($line in $list) {
        $pair = $line.Split("`t")
        $from = Join-Path $FromDir ($pair[0].Replace('/', [System.IO.Path]::DirectorySeparatorChar))
        $to = Join-Path $ToDir ($pair[1].Replace('/', [System.IO.Path]::DirectorySeparatorChar))
        $dir = Split-Path -Parent $to
        if (-not $made.ContainsKey($dir)) {
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            $made[$dir] = $true
        }
        if (-not (Test-Path -LiteralPath $to)) { [System.IO.File]::Copy($from, $to, $false) }
    }
}

function Write-PlaceholderMain {
    # The editor (and the game's mod list) expect the mod's main.lua to exist.
    # The first line is the editor's own banner, so its Save replaces this file
    # instead of treating it as hand-written code.
    param([string]$ModDir)
    $main = Join-Path $ModDir 'main.lua'
    if (Test-Path -LiteralPath $main) { return $false }
    $lines = @(
        '-- generated by tools/content-editor.',
        '-- Placeholder written by Editor Asset Transfer. Open this mod in the content',
        '-- editor and Save once: Save replaces this file with the real mod.',
        'return function(mod)',
        'end'
    )
    [System.IO.File]::WriteAllText($main, (($lines -join "`n") + "`n"), $Utf8NoBom)
    return $true
}

function Invoke-Transfer {
    # $Options: Source, Groups (string[]), Check, Love, and either
    #   Name, Id, ModsFolder, Game   (a new mod)   or   Target, Replace   (add to an existing mod).
    # $Log: scriptblock taking one line.
    param([hashtable]$Options, [scriptblock]$Log)
    $src = Resolve-Source $Options.Source
    $groups = @($Options.Groups)
    if ($groups.Count -eq 0) { throw 'Tick at least one thing to copy.' }
    if ($Options.Target) { return (Invoke-AddToMod $Options $src $groups $Log) }

    $modName = [string]$Options.Name
    if (-not $modName) { throw 'Give the new mod a name.' }
    $modId = [string]$Options.Id
    if (-not $modId) { $modId = ConvertTo-ModId $modName }
    if ($modId -notmatch '^[A-Za-z0-9_-]+$') { throw 'The mod id can only use letters, numbers, _ and -.' }

    $mods = [string]$Options.ModsFolder
    if (-not $mods) { $mods = Split-Path -Parent $src.ModDir }
    if (-not (Test-Path -LiteralPath $mods -PathType Container)) { throw ('Mods folder not found: ' + $mods) }
    $dest = Join-Path $mods $modId
    $destProject = $dest + '.editor_project.lua'
    if ((Test-Path -LiteralPath $dest) -or (Test-Path -LiteralPath $destProject)) {
        throw ('A mod called ' + $modId + ' is already in ' + $mods + '. Pick another name, or choose "Add to a mod I already have".')
    }

    $loveExe = Find-Love $Options.Love @($mods, (Split-Path -Parent $src.ModDir))
    $work = Join-Path ([System.IO.Path]::GetTempPath()) ('pokemon-transfer-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work | Out-Null
    $created = $false
    try {
        & $Log ('From: ' + $src.Project)
        & $Log ('To:   ' + $dest + '  (new mod)')
        $job = @{ source = $src.Project; sourceDir = $src.ModDir; id = $modId; name = $modName; groups = $groups
                  assetList = (Join-Path $work 'assets.txt') }
        if ($Options.Game) { $job.game = [string]$Options.Game }
        if (-not $Options.Check) { $job.outProject = (Join-Path $work 'project.lua') }
        & $Log 'Reading the project...'
        $report = Invoke-Core $loveExe $job $work
        $game = [string]$Options.Game
        if (-not $game) { foreach ($l in $report) { if ($l.StartsWith("GAME`t")) { $game = $l.Substring(5) } } }
        if (-not $game) { throw 'The source project does not say which game it is for. Choose the game for the new mod.' }

        if (-not $Options.Check) {
            $created = $true
            New-Item -ItemType Directory -Path $dest | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $dest 'assets') | Out-Null
            Copy-Assets $job.assetList $src.ModDir $dest $Log
            [System.IO.File]::WriteAllText((Join-Path $dest 'manifest.json'), (New-Manifest $modId $modName $game $src.ModDir), $Utf8NoBom)
            $null = Write-PlaceholderMain $dest
            [System.IO.File]::Copy($job.outProject, $destProject, $false)
        }
        $lines = Format-Report $report ([bool]$Options.Check)
        foreach ($l in $lines) { & $Log $l }
        if (-not $Options.Check) {
            & $Log ''
            & $Log ('New mod: ' + $dest)
            & $Log ('Project: ' + $destProject)
            & $Log 'Next: open it in the content editor (it is in the mod list) and Save once.'
            & $Log 'Save writes the mod''s real main.lua (the one there now is an empty placeholder);'
            & $Log 'after that it is ready to build on or play.'
        }
        return @{ Dest = $dest; Project = $destProject; Id = $modId; Report = $report }
    } catch {
        if ($created) {
            # only what this run made (the name was free when it started)
            try { if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force } } catch { }
            try { if (Test-Path -LiteralPath $destProject) { Remove-Item -LiteralPath $destProject -Force } } catch { }
        }
        throw
    } finally {
        try { Remove-Item -LiteralPath $work -Recurse -Force } catch { }
    }
}

function Invoke-AddToMod {
    # Adds the Pokemon side of the source to a mod that already exists.
    param([hashtable]$Options, [hashtable]$Src, [string[]]$Groups, [scriptblock]$Log)
    $dst = Resolve-Source $Options.Target
    $a = [System.IO.Path]::GetFullPath($Src.Project)
    $b = [System.IO.Path]::GetFullPath($dst.Project)
    if ($a -ieq $b) { throw 'The source and the target are the same mod.' }
    if (-not (Test-Path -LiteralPath $dst.ModDir -PathType Container)) { throw ('The target mod''s folder is missing: ' + $dst.ModDir) }

    $loveExe = Find-Love $Options.Love @((Split-Path -Parent $dst.ModDir), (Split-Path -Parent $Src.ModDir))
    $work = Join-Path ([System.IO.Path]::GetTempPath()) ('pokemon-transfer-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        & $Log ('From: ' + $Src.Project)
        & $Log ('To:   ' + $dst.Project + '  (existing mod)')
        $job = @{ source = $Src.Project; sourceDir = $Src.ModDir; target = $dst.Project; targetDir = $dst.ModDir
                  groups = $Groups; assetList = (Join-Path $work 'assets.txt'); replace = [bool]$Options.Replace }
        if (-not $Options.Check) { $job.outProject = (Join-Path $work 'project.lua') }
        & $Log 'Reading both projects...'
        $report = Invoke-Core $loveExe $job $work
        $backup = $null
        if (-not $Options.Check) {
            $backup = $dst.Project + '.bak-transfer-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
            [System.IO.File]::Copy($dst.Project, $backup, $false)
            Copy-Assets $job.assetList $Src.ModDir $dst.ModDir $Log
            [System.IO.File]::Copy($job.outProject, $dst.Project, $true)
            if (Write-PlaceholderMain $dst.ModDir) { & $Log 'The mod had no main.lua: wrote a placeholder (Save in the editor replaces it).' }
        }
        $lines = Format-Report $report ([bool]$Options.Check)
        foreach ($l in $lines) { & $Log $l }
        if (-not $Options.Check) {
            & $Log ''
            & $Log ('Backup of the project file: ' + $backup)
            & $Log 'Next: open the mod in the content editor and Save once. Save writes the'
            & $Log 'new Pokemon into the mod. (To undo: put the backup back before you save.)'
        }
        return @{ Dest = $dst.ModDir; Project = $dst.Project; Id = $dst.Id; Report = $report; Backup = $backup }
    } finally {
        try { Remove-Item -LiteralPath $work -Recurse -Force } catch { }
    }
}

function Get-Groups {
    param($Pokemon, $Moves, $Items, $Types, $Abilities)
    $g = @()
    if ($Pokemon) { $g += 'pokemon' }
    if ($Moves) { $g += 'moves' }
    if ($Items) { $g += 'items' }
    if ($Types) { $g += 'types' }
    if ($Abilities) { $g += 'abilities' }
    return $g
}

# ---- command line ------------------------------------------------------------
if ($NoGui) {
    $script:RunLines = New-Object System.Collections.Generic.List[string]
    $logger = { param($s) Write-Host $s; $script:RunLines.Add([string]$s) }
    try {
        if ($Game -and ($Games -notcontains $Game.ToLower())) { throw ('Unknown game: ' + $Game + ' (use ' + ($Games -join ', ') + ')') }
        $opts = @{ Source = $Source; Name = $Name; Id = $Id; ModsFolder = $ModsFolder; Game = $(if ($Game) { $Game.ToLower() } else { '' })
                   Groups = (Get-Groups (-not $NoPokemon) (-not $NoMoves) (-not $NoItems) (-not $NoTypes) (-not $NoAbilities))
                   Check = [bool]$Check; Love = $Love; Target = $Target; Replace = [bool]$Replace }
        $null = Invoke-Transfer $opts $logger
        $null = Write-RunLog $script:RunLines
        exit 0
    } catch {
        $ex = $_.Exception
        while ($ex.InnerException) { $ex = $ex.InnerException }
        Write-Host ('ERROR: ' + $ex.Message)
        exit 1
    }
}

# ---- GUI ---------------------------------------------------------------------
# The window lives in its own file so the command line works without Windows Forms.
. (Join-Path $ToolDir 'EditorAssetTransferGui.ps1')
