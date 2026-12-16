# Editor Asset Transfer - window. Dot-sourced by EditorAssetTransfer.ps1 (needs its functions).
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$Purple = [System.Drawing.ColorTranslator]::FromHtml('#46004E')
$PurpleLight = [System.Drawing.ColorTranslator]::FromHtml('#F3E8F5')
$White = [System.Drawing.Color]::White
$Font = New-Object System.Drawing.Font('Segoe UI', 9)
$FontBold = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$SameGame = 'Same game as the source mod'

function Load-Settings {
    if (Test-Path -LiteralPath $SettingsFile) {
        try { return Get-Content -Raw -LiteralPath $SettingsFile | ConvertFrom-Json } catch { }
    }
    return $null
}

function Save-Settings {
    $data = [ordered]@{
        source    = $txtSource.Text
        mods      = $txtMods.Text
        existing  = $radExisting.Checked
        target    = $txtTarget.Text
        replace   = $chkReplace.Checked
        pokemon   = $chkPokemon.Checked
        moves     = $chkMoves.Checked
        items     = $chkItems.Checked
        types     = $chkTypes.Checked
        abilities = $chkAbilities.Checked
    }
    try { $data | ConvertTo-Json | Set-Content -LiteralPath $SettingsFile -Encoding UTF8 } catch { }
}

function Guess-ModsFolder {
    $parent = Split-Path -Parent $RootDir
    foreach ($name in @('Gen1Recomp-Content-Editor-main', 'Content Editor')) {
        $p = Join-Path (Join-Path $parent $name) 'mods'
        if (Test-Path -LiteralPath $p) { return $p }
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
    return $l
}

function New-Check($text, $x, $y, $checked, $tip) {
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $text
    $c.Location = New-Object System.Drawing.Point($x, $y)
    $c.Size = New-Object System.Drawing.Size(716, 22)
    $c.Font = $Font
    $c.ForeColor = [System.Drawing.Color]::Black
    $c.Checked = $checked
    if ($tip) { $Tips.SetToolTip($c, $tip) }
    return $c
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Editor Asset Transfer'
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
$title.Text = 'G1R Content Editor Asset Transfer'
$title.ForeColor = $White
$title.Font = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Bold)
$title.Location = New-Object System.Drawing.Point(12, 4)
$title.AutoSize = $true
$sub = New-Object System.Windows.Forms.Label
$sub.Text = 'Copies the Pokemon, moves, items and forms from a mod and places them onto a new mod or one you already have (no maps, no scripts are included in this transfer. Waiting on content editor update for cries to be added to transfer)'
$sub.ForeColor = $PurpleLight
$sub.Location = New-Object System.Drawing.Point(14, 32)
$sub.AutoSize = $false
$sub.Size = New-Object System.Drawing.Size(740, 18)
$header.Controls.AddRange(@($title, $sub))
$form.Controls.Add($header)

# 1. source
$grpSource = New-Group '1. Mod to take the assets from (its <name>.editor_project.lua file)' 62 78
$txtSource = New-TextBox 12 22 600
$btnSource = New-Button 'Browse...' 620 21 108
$btnSource.Anchor = 'Top,Right'
$lblSource = New-Label 'Save it in the content editor first. This mod is only read, never changed.' 12 50 716
$lblSource.Anchor = 'Top,Left,Right'
$grpSource.Controls.AddRange(@($txtSource, $btnSource, $lblSource))
$form.Controls.Add($grpSource)

# 2. where they go: a new mod, or one that already exists
$grpNew = New-Group '2. Where the assets go' 146 136
$radNew = New-Object System.Windows.Forms.RadioButton
$radNew.Text = 'A new mod'
$radNew.Location = New-Object System.Drawing.Point(12, 20)
$radNew.Size = New-Object System.Drawing.Size(120, 22)
$radNew.Font = $Font
$radNew.ForeColor = [System.Drawing.Color]::Black
$radNew.Checked = $true
$radExisting = New-Object System.Windows.Forms.RadioButton
$radExisting.Text = 'A mod I already have'
$radExisting.Location = New-Object System.Drawing.Point(140, 20)
$radExisting.Size = New-Object System.Drawing.Size(200, 22)
$radExisting.Font = $Font
$radExisting.ForeColor = [System.Drawing.Color]::Black

# a new mod
$lblName = New-Label 'Name' 12 50 90
$txtName = New-TextBox 110 46 300
$txtName.Anchor = 'Top,Left'
$lblId = New-Label '' 420 50 308
$lblId.Anchor = 'Top,Left,Right'
$lblMods = New-Label 'Mods folder' 12 78 90
$txtMods = New-TextBox 110 74 502
$btnMods = New-Button 'Browse...' 620 73 108
$btnMods.Anchor = 'Top,Right'
$lblGame = New-Label 'Game' 12 106 90
$cmbGame = New-Object System.Windows.Forms.ComboBox
$cmbGame.DropDownStyle = 'DropDownList'
$cmbGame.Location = New-Object System.Drawing.Point(110, 102)
$cmbGame.Size = New-Object System.Drawing.Size(300, 24)
$cmbGame.Font = $Font
[void]$cmbGame.Items.Add($SameGame)
foreach ($g in $Games) { [void]$cmbGame.Items.Add($g) }
$cmbGame.SelectedIndex = 0
$lblGameHint = New-Label 'Mods folder: leave empty to use the source mod''s folder.' 420 106 308
$lblGameHint.Anchor = 'Top,Left,Right'
$NewControls = @($lblName, $txtName, $lblId, $lblMods, $txtMods, $btnMods, $lblGame, $cmbGame, $lblGameHint)

# a mod that already exists
$lblTarget = New-Label 'Its project' 12 50 90
$txtTarget = New-TextBox 110 46 502
$btnTarget = New-Button 'Browse...' 620 45 108
$btnTarget.Anchor = 'Top,Right'
$chkReplace = New-Check 'Replace Pokemon, moves and items this mod already has with the source mod''s versions' 110 74 $false 'Off: anything the target already has its own version of is kept as it is, and only what is missing is added.'
$chkReplace.Size = New-Object System.Drawing.Size(618, 22)
$lblTargetHint = New-Label 'Close this mod in the content editor first. Its maps and scripts are not touched; a backup is made.' 110 102 618
$lblTargetHint.Anchor = 'Top,Left,Right'
$ExistingControls = @($lblTarget, $txtTarget, $btnTarget, $chkReplace, $lblTargetHint)

$grpNew.Controls.AddRange(@($radNew, $radExisting))
$grpNew.Controls.AddRange($NewControls)
$grpNew.Controls.AddRange($ExistingControls)
$form.Controls.Add($grpNew)

# 3. what to copy
$grpWhat = New-Group '3. What to copy' 288 142
$chkPokemon = New-Check 'Pokemon - new and changed ones, evolutions, forms and megas, sprites, icons, cries, breeding' 12 22 $true 'Everything on the Pokemon tab, the Forms list, battle picture positions and Pokedex text.'
$chkMoves = New-Check 'Moves - new and changed moves, their animations, the physical/special split' 12 45 $true 'Off: Pokemon that learn the mod''s new moves will show unknown moves in the editor.'
$chkItems = New-Check 'Items - new and changed items (evolution stones, mega items, ...) and their pictures' 12 68 $true 'Off: evolutions and forms that need the mod''s new items will not work.'
$chkTypes = New-Check 'Types - new types and the changed type chart' 12 91 $true 'For example a Fairy type and its match-ups.'
$chkAbilities = New-Check 'Custom abilities and move effects' 12 114 $true 'The ones made under Effects > Create abilities / effects.'
$grpWhat.Controls.AddRange(@($chkPokemon, $chkMoves, $chkItems, $chkTypes, $chkAbilities))
$form.Controls.Add($grpWhat)

$btnCheck = New-Button 'Check (no changes)' 12 440 160
$btnRun = New-Button 'Make the new mod' 180 440 160
$btnRun.Font = $FontBold
$btnOpenMods = New-Button 'Mods folder' 544 440 100
$btnOpenLogs = New-Button 'Logs folder' 652 440 100
$btnOpenMods.Anchor = 'Top,Right'; $btnOpenLogs.Anchor = 'Top,Right'
$form.Controls.AddRange(@($btnCheck, $btnRun, $btnOpenMods, $btnOpenLogs))

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Multiline = $true
$txtLog.ScrollBars = 'Both'
$txtLog.WordWrap = $true
$txtLog.ReadOnly = $true
$txtLog.BackColor = $PurpleLight
$txtLog.Font = New-Object System.Drawing.Font('Consolas', 9)
$txtLog.Location = New-Object System.Drawing.Point(12, 474)
$txtLog.Size = New-Object System.Drawing.Size(740, 236)
$txtLog.Anchor = 'Top,Bottom,Left,Right'
$form.Controls.Add($txtLog)

function Add-Log([string]$s) {
    $txtLog.AppendText(($s -replace "`r?`n", "`r`n") + "`r`n")
    [System.Windows.Forms.Application]::DoEvents()
}

function Get-TargetMods {
    if ($radExisting.Checked -and $txtTarget.Text.Trim()) {
        try { return (Split-Path -Parent (Resolve-Source $txtTarget.Text).ModDir) } catch { }
    }
    if ($txtMods.Text.Trim()) { return $txtMods.Text.Trim() }
    try { return (Split-Path -Parent (Resolve-Source $txtSource.Text).ModDir) } catch { return (Guess-ModsFolder) }
}

function Update-Mode {
    $existing = $radExisting.Checked
    foreach ($c in $NewControls) { $c.Visible = (-not $existing) }
    foreach ($c in $ExistingControls) { $c.Visible = $existing }
    if ($existing) { $btnRun.Text = 'Add to the mod' } else { $btnRun.Text = 'Make the new mod' }
}

function Update-TargetLabel {
    $lblTargetHint.ForeColor = [System.Drawing.Color]::DimGray
    $lblTargetHint.Text = 'Close this mod in the content editor first. Its maps and scripts are not touched; a backup is made.'
    if (-not $txtTarget.Text.Trim()) { return }
    try { $null = Resolve-Source $txtTarget.Text } catch {
        $lblTargetHint.Text = $_.Exception.Message
        $lblTargetHint.ForeColor = [System.Drawing.Color]::Firebrick
    }
}

function Update-IdLabel {
    $id = ConvertTo-ModId $txtName.Text
    if ($id) { $lblId.Text = 'Folder / id: ' + $id } else { $lblId.Text = '' }
}

function Update-SourceLabel {
    $lblSource.ForeColor = [System.Drawing.Color]::DimGray
    $lblSource.Text = 'Save it in the content editor first. This mod is only read, never changed.'
    if (-not $txtSource.Text.Trim()) { return }
    try {
        $src = Resolve-Source $txtSource.Text
        if (-not $txtName.Text.Trim()) { $txtName.Text = ($src.Id -replace '[_-]+', ' ').Trim() + ' Pokemon' }
    } catch {
        $lblSource.Text = $_.Exception.Message
        $lblSource.ForeColor = [System.Drawing.Color]::Firebrick
    }
}

$btnSource.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Title = 'Choose the mod to take the Pokemon from'
    $d.Filter = 'Content editor project (*.editor_project.lua)|*.editor_project.lua|All files (*.*)|*.*'
    $start = $null
    if ($txtSource.Text.Trim()) { try { $start = Split-Path -Parent $txtSource.Text.Trim() } catch { } }
    if ($start -and (Test-Path -LiteralPath $start)) { $d.InitialDirectory = $start } else { $d.InitialDirectory = Guess-ModsFolder }
    if ($d.ShowDialog($form) -eq 'OK') { $txtSource.Text = $d.FileName; Update-SourceLabel }
})

$btnTarget.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Title = 'Choose the mod to add the Pokemon to'
    $d.Filter = 'Content editor project (*.editor_project.lua)|*.editor_project.lua|All files (*.*)|*.*'
    $start = $null
    if ($txtTarget.Text.Trim()) { try { $start = Split-Path -Parent $txtTarget.Text.Trim() } catch { } }
    if ($start -and (Test-Path -LiteralPath $start)) { $d.InitialDirectory = $start } else { $d.InitialDirectory = Get-TargetMods }
    if ($d.ShowDialog($form) -eq 'OK') { $txtTarget.Text = $d.FileName; Update-TargetLabel }
})

$btnMods.Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = 'Choose the mods folder the new mod goes in (the content editor''s mods folder)'
    $start = Get-TargetMods
    if ($start -and (Test-Path -LiteralPath $start)) { $d.SelectedPath = $start }
    if ($d.ShowDialog($form) -eq 'OK') { $txtMods.Text = $d.SelectedPath }
})

$btnOpenMods.Add_Click({
    $p = Get-TargetMods
    if ($p -and (Test-Path -LiteralPath $p)) { Start-Process explorer.exe ('"' + $p + '"') }
})

$btnOpenLogs.Add_Click({
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
    Start-Process explorer.exe ('"' + $LogDir + '"')
})

$txtSource.Add_Leave({ Update-SourceLabel })
$txtTarget.Add_Leave({ Update-TargetLabel })
$txtName.Add_TextChanged({ Update-IdLabel })
$radNew.Add_CheckedChanged({ Update-Mode })
$radExisting.Add_CheckedChanged({ Update-Mode })

function Start-Run([bool]$dry) {
    $txtLog.Clear()
    Save-Settings
    $existing = $radExisting.Checked
    if ($existing -and (-not $dry)) {
        if (-not $txtTarget.Text.Trim()) { Add-Log 'ERROR: Choose the mod to add the Pokemon to.'; return }
        $answer = [System.Windows.Forms.MessageBox]::Show($form,
            ("This adds to the mod's project file:`r`n" + $txtTarget.Text.Trim() + "`r`n`r`nA backup of that file is made first. Is the mod closed in the content editor?"),
            'Pokemon Transfer', 'YesNo', 'Question')
        if ([string]$answer -ne 'Yes') { return }
    }
    $form.Cursor = 'WaitCursor'
    $btnCheck.Enabled = $false; $btnRun.Enabled = $false
    $script:RunLines = New-Object System.Collections.Generic.List[string]
    try {
        $game = ''
        if ($cmbGame.SelectedIndex -gt 0) { $game = [string]$cmbGame.SelectedItem }
        $opts = @{ Source = $txtSource.Text; Name = $txtName.Text.Trim(); Id = ''; ModsFolder = $txtMods.Text.Trim(); Game = $game
                   Groups = (Get-Groups $chkPokemon.Checked $chkMoves.Checked $chkItems.Checked $chkTypes.Checked $chkAbilities.Checked)
                   Check = $dry; Love = '' }
        if ($existing) {
            if (-not $txtTarget.Text.Trim()) { throw 'Choose the mod to add the Pokemon to.' }
            $opts.Target = $txtTarget.Text.Trim(); $opts.Replace = $chkReplace.Checked
        }
        $logger = { param($s) Add-Log ([string]$s); $script:RunLines.Add([string]$s) }
        $result = Invoke-Transfer $opts $logger
        $file = Write-RunLog $script:RunLines
        if ($file) { Add-Log ('(Saved to ' + $file + ')') }
        if (-not $dry) {
            $done = "The new mod '" + $result.Id + "' is ready."
            if ($existing) { $done = "The Pokemon were added to '" + $result.Id + "'." }
            [System.Windows.Forms.MessageBox]::Show($form,
                ($done + "`r`n`r`nOpen it in the content editor and Save once."),
                'Pokemon Transfer', 'OK', 'Information') | Out-Null
        }
    } catch {
        $ex = $_.Exception
        while ($ex.InnerException) { $ex = $ex.InnerException }
        Add-Log ('ERROR: ' + $ex.Message)
        $script:RunLines.Add('ERROR: ' + $ex.Message)
        $null = Write-RunLog $script:RunLines
    } finally {
        $form.Cursor = 'Default'
        $btnCheck.Enabled = $true; $btnRun.Enabled = $true
    }
}

$btnCheck.Add_Click({ Start-Run $true })
$btnRun.Add_Click({ Start-Run $false })
$form.Add_FormClosing({ Save-Settings })

# The description wraps onto more lines when the window is narrow; the purple
# bar grows with it and everything below moves down.
function Update-Header {
    $w = [Math]::Max(120, $form.ClientSize.Width - 28)
    $need = [System.Windows.Forms.TextRenderer]::MeasureText($sub.Text, $sub.Font, (New-Object System.Drawing.Size($w, 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
    $subH = [Math]::Max(18, $need.Height + 2)
    $sub.Size = New-Object System.Drawing.Size($w, $subH)
    $newH = $sub.Top + $subH + 4
    $delta = $newH - $header.Height
    if ($delta -eq 0) { return }
    $header.Height = $newH
    foreach ($c in $form.Controls) {
        if ($c -ne $header) {
            $c.Top = $c.Top + $delta
            if ($c -eq $txtLog) { $c.Height = [Math]::Max(60, $c.Height - $delta) }
        }
    }
}
$form.Add_Resize({ Update-Header })
$form.Add_Shown({ Update-Header })

# restore last session
$s = Load-Settings
if ($s) {
    if ($s.source) { $txtSource.Text = [string]$s.source }
    if ($s.mods) { $txtMods.Text = [string]$s.mods }
    if ($s.target) { $txtTarget.Text = [string]$s.target }
    if ($s.existing) { $radExisting.Checked = $true; $radNew.Checked = $false }
    if ($null -ne $s.replace) { $chkReplace.Checked = [bool]$s.replace }
    foreach ($pair in @(@($chkPokemon, 'pokemon'), @($chkMoves, 'moves'), @($chkItems, 'items'), @($chkTypes, 'types'), @($chkAbilities, 'abilities'))) {
        if ($null -ne $s.($pair[1])) { $pair[0].Checked = [bool]$s.($pair[1]) }
    }
}
# a mod dropped on the .bat, or -Source on the command line
if ($Source) { $txtSource.Text = $Source }
if ($Name) { $txtName.Text = $Name }
if ($Target) { $txtTarget.Text = $Target; $radExisting.Checked = $true; $radNew.Checked = $false }
Update-Mode
Update-TargetLabel
Update-SourceLabel
Update-IdLabel
Add-Log 'Pick the mod that has your Pokemon and where they go, then press Check to preview or the button next to it to do it.'
[void]$form.ShowDialog()
