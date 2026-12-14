# DS Pokemon Importer - window. Dot-sourced by DsPokemonImporter.ps1 (needs its functions).
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$Purple = [System.Drawing.ColorTranslator]::FromHtml('#46004E')
$PurpleLight = [System.Drawing.ColorTranslator]::FromHtml('#F3E8F5')
$White = [System.Drawing.Color]::White
$Font = New-Object System.Drawing.Font('Segoe UI', 9)
$FontBold = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)

function Load-Settings {
    if (Test-Path $SettingsFile) {
        try { return Get-Content -Raw -Path $SettingsFile | ConvertFrom-Json } catch { }
    }
    return $null
}

function Save-Settings {
    $data = [ordered]@{
        project = $txtProject.Text
        sprites = $txtSprites.Text
        roms    = @($script:RomPaths)
        gen4    = $chkGen4.Checked
        gen5    = $chkGen5.Checked
        moves   = $chkMoves.Checked
        items   = $chkItems.Checked
        icons   = $chkIcons.Checked
        replace = $chkReplace.Checked
        restyle = $chkRestyle.Checked
    }
    try { $data | ConvertTo-Json | Set-Content -Path $SettingsFile -Encoding UTF8 } catch { }
}

function Guess-ModsFolder {
    $parent = Split-Path -Parent $RootDir
    foreach ($name in @('Gen1Recomp-Content-Editor-main', 'Content Editor')) {
        $p = Join-Path (Join-Path $parent $name) 'mods'
        if (Test-Path $p) { return $p }
    }
    return $parent
}

function New-Button($text, $x, $y, $w) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.Location = New-Object System.Drawing.Point($x, $y)
    $b.Size = New-Object System.Drawing.Size($w, 26)
    $b.FlatStyle = 'Flat'
    $b.BackColor = $Purple
    $b.ForeColor = $White
    $b.FlatAppearance.BorderColor = $Purple
    $b.Font = $Font
    return $b
}

function New-Group($text, $y, $h) {
    $g = New-Object System.Windows.Forms.GroupBox
    $g.Text = $text
    $g.Location = New-Object System.Drawing.Point(12, $y)
    $g.Size = New-Object System.Drawing.Size(740, $h)
    $g.Font = $FontBold
    $g.ForeColor = $Purple
    $g.Anchor = 'Top,Left,Right'
    return $g
}

function New-TextBox($x, $y, $w) {
    $t = New-Object System.Windows.Forms.TextBox
    $t.Location = New-Object System.Drawing.Point($x, $y)
    $t.Size = New-Object System.Drawing.Size($w, 24)
    $t.Font = $Font
    $t.ForeColor = [System.Drawing.Color]::Black
    $t.Anchor = 'Top,Left,Right'
    return $t
}

function New-Label($text, $x, $y, $w) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.Location = New-Object System.Drawing.Point($x, $y)
    $l.Size = New-Object System.Drawing.Size($w, 18)
    $l.Font = $Font
    $l.ForeColor = [System.Drawing.Color]::DimGray
    $l.Anchor = 'Top,Left,Right'
    return $l
}

function New-Check($text, $x, $y, $checked, $tip) {
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $text
    $c.Location = New-Object System.Drawing.Point($x, $y)
    $c.Size = New-Object System.Drawing.Size(350, 22)
    $c.Font = $Font
    $c.ForeColor = [System.Drawing.Color]::Black
    $c.Checked = $checked
    if ($tip) { $Tips.SetToolTip($c, $tip) }
    return $c
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'DS Pokemon Importer'
$form.Size = New-Object System.Drawing.Size(780, 760)
$form.MinimumSize = New-Object System.Drawing.Size(700, 700)
$form.StartPosition = 'CenterScreen'
$form.BackColor = $White
$form.Font = $Font
$Tips = New-Object System.Windows.Forms.ToolTip

$header = New-Object System.Windows.Forms.Panel
$header.Location = New-Object System.Drawing.Point(0, 0)
$header.Size = New-Object System.Drawing.Size(780, 54)
$header.BackColor = $Purple
$header.Anchor = 'Top,Left,Right'
$title = New-Object System.Windows.Forms.Label
$title.Text = 'DS Pokemon Importer'
$title.ForeColor = $White
$title.Font = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Bold)
$title.Location = New-Object System.Drawing.Point(12, 4)
$title.AutoSize = $true
$sub = New-Object System.Windows.Forms.Label
$sub.Text = 'Gen 4 / Gen 5 Pokemon -> any Gen 3 content editor project'
$sub.ForeColor = $PurpleLight
$sub.Location = New-Object System.Drawing.Point(14, 32)
$sub.AutoSize = $true
$header.Controls.AddRange(@($title, $sub))
$form.Controls.Add($header)

# 1. project
$grpProject = New-Group '1. Gen 3 project (the <name>.editor_project.lua file in the editor''s mods folder)' 62 78
$txtProject = New-TextBox 12 22 600
$btnProject = New-Button 'Browse...' 620 21 108
$btnProject.Anchor = 'Top,Right'
$lblProject = New-Label 'Close this project in the content editor before importing.' 12 50 716
$grpProject.Controls.AddRange(@($txtProject, $btnProject, $lblProject))
$form.Controls.Add($grpProject)

# 2. sprites
$grpSprites = New-Group '2. DS-style 64x64 sprite resource (.zip or unzipped folder)' 146 78
$txtSprites = New-TextBox 12 22 540
$btnZip = New-Button 'Zip...' 560 21 80
$btnFolder = New-Button 'Folder...' 648 21 80
$btnZip.Anchor = 'Top,Right'; $btnFolder.Anchor = 'Top,Right'
$lblSprites = New-Label 'Uses the GenIV and GenV sheets (front, shiny front, back, shiny back).' 12 50 716
$grpSprites.Controls.AddRange(@($txtSprites, $btnZip, $btnFolder, $lblSprites))
$form.Controls.Add($grpSprites)

# 3. roms
$grpRoms = New-Group '3. Your DS ROMs (Gen 4: Diamond / Pearl / Platinum / HeartGold / SoulSilver; Gen 5: Black / White / Black 2 / White 2)' 230 130
$lstRoms = New-Object System.Windows.Forms.ListBox
$lstRoms.Location = New-Object System.Drawing.Point(12, 22)
$lstRoms.Size = New-Object System.Drawing.Size(600, 96)
$lstRoms.Font = $Font
$lstRoms.ForeColor = [System.Drawing.Color]::Black
$lstRoms.HorizontalScrollbar = $true
$lstRoms.Anchor = 'Top,Left,Right'
$script:RomPaths = New-Object System.Collections.ArrayList
$btnAddRom = New-Button 'Add ROM...' 620 21 108
$btnRemoveRom = New-Button 'Remove' 620 53 108
$btnAddRom.Anchor = 'Top,Right'; $btnRemoveRom.Anchor = 'Top,Right'
$grpRoms.Controls.AddRange(@($lstRoms, $btnAddRom, $btnRemoveRom))
$form.Controls.Add($grpRoms)

# options
$grpOptions = New-Group 'Options' 368 132
$chkGen4 = New-Check 'Gen 4 Pokemon (#387-493, Turtwig to Arceus)' 12 22 $true 'Needs a Gen 4 ROM (or a Gen 5 ROM, which has them too).'
$chkGen5 = New-Check 'Gen 5 Pokemon (#494-649, Victini to Genesect)' 12 46 $true 'Needs Black, White, Black 2 or White 2.'
$chkMoves = New-Check 'Add DS moves Gen 3 doesn''t have (as new moves)' 12 70 $true 'Moves Gen 3 has no effect for are left out of level-up lists. Off: only Gen 3 moves are used.'
$chkItems = New-Check 'Add DS evolution items (Dawn Stone, Razor Claw, ...)' 12 94 $true 'Off: evolutions that need those items are left out.'
$chkIcons = New-Check 'Make party icons from the sprites' 380 22 $true 'Small 2-frame icons made from the front sprite. You can replace them in the editor.'
$chkReplace = New-Check 'Replace Pokemon already in the project' 380 46 $false 'Off: a Pokemon/move/item the project already has is left alone.'
$chkRestyle = New-Check 'Give Gen 1-3 Pokemon the DS-style sprites too' 380 70 $false 'Uses the pack''s GenI / GenII / GenIII sheets for the 386 original Pokemon.'
$grpOptions.Controls.AddRange(@($chkGen4, $chkGen5, $chkMoves, $chkItems, $chkIcons, $chkReplace, $chkRestyle))
$form.Controls.Add($grpOptions)

$btnCheck = New-Button 'Check (no changes)' 12 508 160
$btnImport = New-Button 'Import' 180 508 160
$btnImport.Font = $FontBold
$btnOpenLogs = New-Button 'Logs folder' 652 508 100
$btnOpenLogs.Anchor = 'Top,Right'
$form.Controls.AddRange(@($btnCheck, $btnImport, $btnOpenLogs))

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Multiline = $true
$txtLog.ScrollBars = 'Both'
$txtLog.WordWrap = $true
$txtLog.ReadOnly = $true
$txtLog.BackColor = $PurpleLight
$txtLog.Font = New-Object System.Drawing.Font('Consolas', 9)
$txtLog.Location = New-Object System.Drawing.Point(12, 542)
$txtLog.Size = New-Object System.Drawing.Size(740, 168)
$txtLog.Anchor = 'Top,Bottom,Left,Right'
$form.Controls.Add($txtLog)

function Add-Log([string]$s) {
    $txtLog.AppendText(($s -replace "`r?`n", "`r`n") + "`r`n")
    [System.Windows.Forms.Application]::DoEvents()
}

function Add-RomPath([string]$path) {
    if ($script:RomPaths -contains $path) { return }
    Initialize-Core
    $err = $null
    $label = [DsImport.RomData]::Identify($path, [ref]$err)
    if (-not $label) {
        Add-Log ('Skipped ' + [System.IO.Path]::GetFileName($path) + ': ' + $err)
        return
    }
    [void]$script:RomPaths.Add($path)
    [void]$lstRoms.Items.Add($label + '   ' + $path)
}

function Update-ProjectLabel {
    $p = $txtProject.Text
    $lblProject.ForeColor = [System.Drawing.Color]::DimGray
    if (-not $p) { $lblProject.Text = 'Close this project in the content editor before importing.'; return }
    try {
        Initialize-Core
        $modDir = $null
        $file = [DsImport.Importer]::ResolveProject($p, [ref]$modDir)
        $text = [System.IO.File]::ReadAllText($file)
        $game = [DsImport.Importer]::GameOf($text)
        if (-not $game) { $game = 'unknown game' }
        $lblProject.Text = 'Game: ' + $game + '.  Close this project in the content editor before importing.'
    } catch {
        $lblProject.Text = $_.Exception.Message
        $lblProject.ForeColor = [System.Drawing.Color]::Firebrick
    }
}

$btnProject.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Title = 'Choose the Gen 3 project'
    $d.Filter = 'Content editor project (*.editor_project.lua)|*.editor_project.lua|All files (*.*)|*.*'
    if ($txtProject.Text -and (Test-Path (Split-Path -Parent $txtProject.Text))) { $d.InitialDirectory = Split-Path -Parent $txtProject.Text }
    else { $d.InitialDirectory = Guess-ModsFolder }
    if ($d.ShowDialog($form) -eq 'OK') { $txtProject.Text = $d.FileName; Update-ProjectLabel }
})

$btnZip.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Title = 'Choose the DS-style 64x64 sprite resource zip'
    $d.Filter = 'Zip files (*.zip)|*.zip|All files (*.*)|*.*'
    $dl = Join-Path $env:USERPROFILE 'Downloads'
    if (Test-Path $dl) { $d.InitialDirectory = $dl }
    if ($d.ShowDialog($form) -eq 'OK') { $txtSprites.Text = $d.FileName }
})

$btnFolder.Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = 'Choose the unzipped sprite resource folder (the one holding GenI ... GenV)'
    if ($d.ShowDialog($form) -eq 'OK') { $txtSprites.Text = $d.SelectedPath }
})

$btnAddRom.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Title = 'Add DS ROMs'
    $d.Filter = 'Nintendo DS ROMs (*.nds)|*.nds|All files (*.*)|*.*'
    $d.Multiselect = $true
    if ($d.ShowDialog($form) -eq 'OK') { foreach ($f in $d.FileNames) { Add-RomPath $f } }
})

$btnRemoveRom.Add_Click({
    $i = $lstRoms.SelectedIndex
    if ($i -ge 0) { $lstRoms.Items.RemoveAt($i); $script:RomPaths.RemoveAt($i) }
})

$btnOpenLogs.Add_Click({
    if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
    Start-Process explorer.exe $LogDir
})

$txtProject.Add_Leave({ Update-ProjectLabel })

function Start-Run([bool]$dry) {
    $txtLog.Clear()
    Save-Settings
    $roms = @($script:RomPaths)
    if (-not $dry) {
        $answer = [System.Windows.Forms.MessageBox]::Show($form,
            "This changes the project file (a backup is made first).`r`n`r`nIs the project closed in the content editor?",
            'Import', 'YesNo', 'Question')
        if ($answer -ne 'Yes') { return }
    }
    $form.Cursor = 'WaitCursor'
    $btnCheck.Enabled = $false; $btnImport.Enabled = $false
    $script:RunLines = New-Object System.Collections.Generic.List[string]
    try {
        Initialize-Core
        $opts = New-Options $txtProject.Text $txtSprites.Text $roms $chkGen4.Checked $chkGen5.Checked $chkMoves.Checked $chkItems.Checked $chkIcons.Checked $chkReplace.Checked $chkRestyle.Checked $dry
        $logger = [Action[string]] { param($s) Add-Log $s; $script:RunLines.Add($s) }
        $importer = New-Object DsImport.Importer -ArgumentList $logger
        $result = $importer.Run($opts)
        foreach ($l in (Format-Result $result $dry)) { Add-Log $l; $script:RunLines.Add($l) }
        $file = Write-RunLog $script:RunLines
        if ($file) { Add-Log ('(Saved to ' + $file + ')') }
        if (-not $dry) {
            [System.Windows.Forms.MessageBox]::Show($form,
                ('Added {0} Pokemon. Open the project in the content editor and Save once.' -f $result.Species),
                'Import done', 'OK', 'Information') | Out-Null
        }
    } catch {
        $ex = $_.Exception
        while ($ex.InnerException) { $ex = $ex.InnerException }
        Add-Log ('ERROR: ' + $ex.Message)
        $script:RunLines.Add('ERROR: ' + $ex.Message)
        $null = Write-RunLog $script:RunLines
    } finally {
        $form.Cursor = 'Default'
        $btnCheck.Enabled = $true; $btnImport.Enabled = $true
    }
}

$btnCheck.Add_Click({ Start-Run $true })
$btnImport.Add_Click({ Start-Run $false })
$form.Add_FormClosing({ Save-Settings })

# restore last session
$s = Load-Settings
if ($s) {
    if ($s.project) { $txtProject.Text = $s.project }
    if ($s.sprites) { $txtSprites.Text = $s.sprites }
    foreach ($r in @($s.roms)) { if ($r -and (Test-Path $r)) { try { Add-RomPath $r } catch { } } }
    foreach ($pair in @(@($chkGen4, 'gen4'), @($chkGen5, 'gen5'), @($chkMoves, 'moves'), @($chkItems, 'items'), @($chkIcons, 'icons'), @($chkReplace, 'replace'), @($chkRestyle, 'restyle'))) {
        if ($null -ne $s.($pair[1])) { $pair[0].Checked = [bool]$s.($pair[1]) }
    }
} else {
    $guess = Join-Path $env:USERPROFILE 'Downloads\The DS-style 64x64 Pok'
    $zip = Get-ChildItem -Path (Join-Path $env:USERPROFILE 'Downloads') -Filter 'The DS-style 64x64*.zip' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($zip) { $txtSprites.Text = $zip.FullName }
}
Update-ProjectLabel
Add-Log 'Pick a Gen 3 project, the sprite resource and your DS ROMs, then press Check or Import.'

try { Initialize-Core } catch {
    $ex = $_.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }
    Add-Log ('Could not start: ' + $ex.Message)
}
[void]$form.ShowDialog()
