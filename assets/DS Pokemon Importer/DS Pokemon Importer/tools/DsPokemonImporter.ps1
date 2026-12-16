<#
  DS Pokemon Importer
  Adds the Gen 4 / Gen 5 Pokemon from the "DS-style 64x64 Pokemon Sprite Resource"
  to a Gen 3 content editor project, with their data read from your own DS ROMs.

  GUI:  DS Pokemon Importer.bat
  CLI:  powershell -File DsPokemonImporter.ps1 -NoGui -Project <x.editor_project.lua>
            -Sprites <pack.zip> -Rom <a.nds>,<b.nds> [-NoGen4] [-NoGen5] [-NoNewMoves]
            [-NoNewItems] [-NoIcons] [-Replace] [-RestyleOld] [-DryRun]
#>
[CmdletBinding()]
param(
    [switch]$NoGui,
    [string]$Project,
    [string]$Sprites,
    [string[]]$Rom,
    [switch]$NoGen4,
    [switch]$NoGen5,
    [switch]$NoNewMoves,
    [switch]$NoNewItems,
    [switch]$NoIcons,
    [switch]$Replace,
    [switch]$RestyleOld,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$ToolDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ToolDir
$SettingsFile = Join-Path $RootDir 'settings.json'
$LogDir = Join-Path $RootDir 'logs'

# ---- compile the core ------------------------------------------------------
function Initialize-Core {
    if ('DsImport.Importer' -as [type]) { return }
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $refs = @(
        [System.IO.Compression.ZipArchive].Assembly.Location,
        [System.IO.Compression.ZipFile].Assembly.Location
    )
    if ($PSVersionTable.PSVersion.Major -ge 6) {
        $refs += @('System.Collections', 'System.Text.RegularExpressions', 'System.Runtime', 'System.IO.Compression.ZipFile', 'System.Linq', 'System.Text.Encoding.Extensions', 'System.Collections.NonGeneric', 'System.Memory')
    }
    $sources = Get-ChildItem -Path (Join-Path $ToolDir 'src') -Filter '*.cs' | ForEach-Object { $_.FullName }
    Add-Type -Path $sources -ReferencedAssemblies $refs -IgnoreWarnings
}

function New-Options {
    param($ProjectPath, $SpritePath, $RomPaths, $Gen4, $Gen5, $NewMoves, $NewItems, $Icons, $ReplaceExisting, $Restyle, $Dry)
    $o = New-Object DsImport.ImportOptions
    $o.Project = $ProjectPath
    $o.SpritePack = $SpritePath
    foreach ($r in $RomPaths) { if ($r) { $o.Roms.Add([string]$r) } }
    $o.Gen4 = [bool]$Gen4
    $o.Gen5 = [bool]$Gen5
    $o.NewMoves = [bool]$NewMoves
    $o.NewItems = [bool]$NewItems
    $o.Icons = [bool]$Icons
    $o.Replace = [bool]$ReplaceExisting
    $o.RestyleOld = [bool]$Restyle
    $o.DryRun = [bool]$Dry
    return $o
}

function Write-RunLog {
    param([string[]]$Lines)
    try {
        if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
        $file = Join-Path $LogDir ('import-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt')
        [System.IO.File]::WriteAllLines($file, $Lines)
        return $file
    } catch { return $null }
}

function Format-Result {
    param($Result, [bool]$Dry)
    $lines = New-Object System.Collections.Generic.List[string]
    $verb = if ($Dry) { 'Would add' } else { 'Added' }
    $lines.Add('')
    $lines.Add(('{0} {1} Pokemon, {2} moves and {3} items; updated {4} existing Pokemon.' -f $verb, $Result.Species, $Result.Moves, $Result.Items, $Result.Patches))
    foreach ($r in $Result.Report) { $lines.Add('- ' + $r) }
    if (-not $Dry) {
        $lines.Add('')
        $lines.Add('Backup of the project file: ' + $Result.Backup)
        $lines.Add('Next: open the project in the content editor and Save once. The editor then writes')
        $lines.Add('the new Pokemon into the mod. (Close the project in the editor before importing.)')
    }
    return $lines
}

# ---- command line ------------------------------------------------------------
if ($NoGui) {
    Initialize-Core
    $opts = New-Options $Project $Sprites $Rom (-not $NoGen4) (-not $NoGen5) (-not $NoNewMoves) (-not $NoNewItems) (-not $NoIcons) $Replace $RestyleOld $DryRun
    $script:RunLines = New-Object System.Collections.Generic.List[string]
    $logger = [Action[string]] { param($s) Write-Host $s; $script:RunLines.Add($s) }
    try {
        $importer = New-Object DsImport.Importer -ArgumentList $logger
        $result = $importer.Run($opts)
        foreach ($l in (Format-Result $result $DryRun)) { Write-Host $l; $script:RunLines.Add($l) }
        $null = Write-RunLog $script:RunLines
        exit 0
    } catch {
        $msg = $_.Exception.InnerException
        if (-not $msg) { $msg = $_.Exception }
        Write-Host ('ERROR: ' + $msg.Message)
        exit 1
    }
}

# ---- GUI ---------------------------------------------------------------------
# The window lives in its own file so the command line works without Windows Forms.
. (Join-Path $ToolDir 'DsPokemonImporterGui.ps1')
