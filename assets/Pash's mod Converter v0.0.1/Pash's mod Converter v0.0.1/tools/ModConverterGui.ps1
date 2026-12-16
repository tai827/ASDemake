# Pash's Mod Converter - window. Dot-sourced by ModConverter.ps1 (needs Windows).
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$Purple  = [System.Drawing.ColorTranslator]::FromHtml('#46004E')
$Purple2 = [System.Drawing.ColorTranslator]::FromHtml('#5E1A67')
$Panel   = [System.Drawing.ColorTranslator]::FromHtml('#2A0030')
$TextCol = [System.Drawing.Color]::White
$Dim     = [System.Drawing.Color]::FromArgb(130, 100, 140)
$Soft    = [System.Drawing.Color]::FromArgb(220, 190, 225)
$Okc     = [System.Drawing.ColorTranslator]::FromHtml('#7CE38B')
$Chk     = [System.Drawing.ColorTranslator]::FromHtml('#FFD166')
$Bad     = [System.Drawing.ColorTranslator]::FromHtml('#FF6B6B')
$Font    = New-Object System.Drawing.Font('Segoe UI', 9.5)
$Bold    = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
$ModsGuess = Join-Path (Split-Path -Parent $LoaderDir) 'Gen1Recomp-Content-Editor-main\mods'

$form = New-Object System.Windows.Forms.Form
$form.Text = "Pash's Mod Converter"
$form.Size = New-Object System.Drawing.Size(1000, 700)
$form.MinimumSize = New-Object System.Drawing.Size(860, 580)
$form.StartPosition = 'CenterScreen'
$form.BackColor = $Purple
$form.ForeColor = $TextCol
$form.Font = $Font
$form.AllowDrop = $true

$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Dock = 'Fill'
$form.Controls.Add($tabs)
$page1 = New-Object System.Windows.Forms.TabPage
$page1.Text = 'Convert one mod'; $page1.BackColor = $Purple; $page1.ForeColor = $TextCol
$page2 = New-Object System.Windows.Forms.TabPage
$page2.Text = 'Bundle mods into one'; $page2.BackColor = $Purple; $page2.ForeColor = $TextCol
$tabs.TabPages.Add($page1); $tabs.TabPages.Add($page2)

function New-Button($parent, [string]$text, [int]$x, [int]$y, [int]$w) {
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $text; $b.Location = New-Object System.Drawing.Point($x, $y); $b.Size = New-Object System.Drawing.Size($w, 30)
  $b.FlatStyle = 'Flat'; $b.BackColor = $Purple2; $b.ForeColor = $TextCol
  $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(200, 160, 210)
  $parent.Controls.Add($b); return $b
}
function New-Label($parent, [string]$text, [int]$x, [int]$y) {
  $l = New-Object System.Windows.Forms.Label
  $l.Text = $text; $l.Location = New-Object System.Drawing.Point($x, $y); $l.AutoSize = $true
  $parent.Controls.Add($l); return $l
}
function New-List($parent, [int]$y, [int]$h) {
  $v = New-Object System.Windows.Forms.ListView
  $v.View = 'Details'; $v.FullRowSelect = $true; $v.GridLines = $false
  $v.Location = New-Object System.Drawing.Point(12, $y); $v.Size = New-Object System.Drawing.Size(950, $h)
  $v.BackColor = $Panel; $v.ForeColor = $TextCol; $v.HeaderStyle = 'Nonclickable'
  $parent.Controls.Add($v); return $v
}
function New-GameBoxes($parent, [int]$y) {
  $set = @{}
  foreach ($g in $GameList) {
    $cb = New-Object System.Windows.Forms.CheckBox
    $cb.Text = $g.Label; $cb.Tag = $g.Id; $cb.AutoSize = $true
    $cb.Location = New-Object System.Drawing.Point(0, $y); $cb.Visible = $false
    $parent.Controls.Add($cb); $set[$g.Id] = $cb
  }
  return $set
}
function Show-Error([string]$title, [string]$text) {
  [void][System.Windows.Forms.MessageBox]::Show($form, $text, $title, 'OK', 'Warning')
}
function Show-Done([string]$text, [string]$zip) {
  if ([System.Windows.Forms.MessageBox]::Show($form, "$text`n`nOpen the output folder?", "Pash's Mod Converter", 'YesNo', 'Information') -eq 'Yes') {
    Start-Process explorer.exe -ArgumentList ('/select,"' + $zip + '"')
  }
}
function Pick-Folder {
  $d = New-Object System.Windows.Forms.FolderBrowserDialog
  $d.Description = 'Pick the mod folder (the one with manifest.json in it)'
  if (Test-Path -LiteralPath $ModsGuess) { $d.SelectedPath = $ModsGuess }
  if ($d.ShowDialog($form) -eq 'OK') { return @($d.SelectedPath) }
  return @()
}
function Pick-Zips {
  $d = New-Object System.Windows.Forms.OpenFileDialog
  $d.Filter = 'Mod zip (*.zip)|*.zip'; $d.Multiselect = $true
  if (Test-Path -LiteralPath $ModsGuess) { $d.InitialDirectory = $ModsGuess }
  if ($d.ShowDialog($form) -eq 'OK') { return @($d.FileNames) }
  return @()
}
function Open-Output {
  if (-not (Test-Path -LiteralPath $OutDir)) { [void](New-Item -ItemType Directory -Path $OutDir) }
  Start-Process explorer.exe -ArgumentList ('"' + $OutDir + '"')
}
function Status-Color([string]$st) { if ($st -eq 'OK') { $Okc } elseif ($st -eq 'Check') { $Chk } else { $Bad } }

# =============================================================== tab 1: one mod
$btnFolder = New-Button $page1 'Open mod folder...' 12 12 150
$btnZip    = New-Button $page1 'Open mod .zip...' 170 12 140
$lblHint = New-Label $page1 '...or drag a mod folder / .zip onto this window' 322 18
$lblHint.ForeColor = $Soft

$lblMod = New-Label $page1 'No mod loaded' 12 52
$lblMod.Font = $Bold
$lblInfo = New-Label $page1 '' 12 78
$lblInfo.AutoSize = $false; $lblInfo.Size = New-Object System.Drawing.Size(950, 20)

[void](New-Label $page1 'Make it work on:' 12 108)
$boxes = New-GameBoxes $page1 106
$btnSafe = New-Button $page1 'Only safe games' 0 102 130
$btnSafe.Visible = $false

$list = New-List $page1 140 340

$lblStatus = New-Label $page1 '' 12 488
$lblStatus.AutoSize = $false; $lblStatus.Size = New-Object System.Drawing.Size(950, 44)

$chkForce = New-Object System.Windows.Forms.CheckBox
$chkForce.Text = 'Convert anyway (parts marked No will not work in those games)'; $chkForce.AutoSize = $true
$chkForce.Location = New-Object System.Drawing.Point(12, 538); $chkForce.Visible = $false
$page1.Controls.Add($chkForce)

$btnConvert = New-Button $page1 'Convert' 842 566 120
$btnConvert.Enabled = $false; $btnConvert.Font = $Bold
$btnOpen = New-Button $page1 'Open output folder' 674 566 160

$lblVer = New-Label $page1 "Pash's Modloader - Mod Converter $ToolVersion" 12 574
$lblVer.ForeColor = [System.Drawing.Color]::FromArgb(200, 160, 210)

$script:Current = $null
$script:Updating = $false

function Get-Targets {
  if (-not $script:Current) { return @() }
  @(Get-GenGames $script:Current.Generation | Where-Object { $boxes[$_.Id].Checked } | ForEach-Object { $_.Id })
}

function Refresh-List {
  try { Refresh-ListInner }
  catch {
    try { $list.EndUpdate() } catch { }
    $lblStatus.ForeColor = $Bad
    $lblStatus.Text = 'Error: ' + $_.Exception.Message
    $btnConvert.Enabled = $false
  }
}

function Refresh-ListInner {
  $list.BeginUpdate()
  $list.Items.Clear(); $list.Columns.Clear()
  $mod = $script:Current
  if (-not $mod) { $list.EndUpdate(); return }
  $genGames = Get-GenGames $mod.Generation
  [void]$list.Columns.Add('What the mod changes', 400)
  foreach ($g in $genGames) { [void]$list.Columns.Add($g.Label, 70) }
  [void]$list.Columns.Add('Notes', 420)
  $targets = Get-Targets
  foreach ($fd in $mod.Findings) {
    $it = New-Object System.Windows.Forms.ListViewItem($fd.Title)
    $it.UseItemStyleForSubItems = $false
    $it.BackColor = $Panel; $it.ForeColor = $TextCol
    $worst = 'OK'
    foreach ($g in $genGames) {
      $st = Get-Status $fd $g.Id $mod
      $sub = $it.SubItems.Add($st)
      $sub.BackColor = $Panel
      $sub.ForeColor = Status-Color $st
      if ($targets -contains $g.Id) {
        if ($st -eq 'No') { $worst = 'No' } elseif ($st -eq 'Check' -and $worst -ne 'No') { $worst = 'Check' }
      } else { $sub.ForeColor = $Dim }
    }
    $n = $it.SubItems.Add($fd.Note); $n.BackColor = $Panel; $n.ForeColor = $TextCol
    if ($worst -eq 'No') { $it.ForeColor = $Bad } elseif ($worst -eq 'Check') { $it.ForeColor = $Chk }
    [void]$list.Items.Add($it)
  }
  $list.EndUpdate()

  $problems = Get-Problems $mod $targets
  if ($targets.Count -eq 0) {
    $lblStatus.ForeColor = $Chk; $lblStatus.Text = 'Tick at least one game.'
  } elseif ($problems.Count) {
    $lblStatus.ForeColor = $Bad
    $lblStatus.Text = "Some parts won't work on every game ticked (rows in red). Click 'Only safe games', or tick 'Convert anyway'."
  } else {
    $lblStatus.ForeColor = $Okc
    $lblStatus.Text = 'Ready: ' + (Format-Games $targets) + '. Rows marked Check should work but are worth a quick test.'
  }
  $chkForce.Visible = ($problems.Count -gt 0)
  if (-not $chkForce.Visible) { $chkForce.Checked = $false }
  $btnConvert.Enabled = ($targets.Count -gt 0) -and (($problems.Count -eq 0) -or $chkForce.Checked)
}

function Load-Into([string]$src) {
  try {
    if ($script:Current) { Close-Mod $script:Current }
    $script:Current = $null
    $mod = Load-ModInfo $src
    $script:Current = $mod
    $lblMod.Text = $mod.Name
    $lblInfo.Text = "Gen $($mod.Generation) mod  |  made in $($GameById[$mod.Origin].Label)  |  currently for: $(Format-Games $mod.ListedGames)  |  $($mod.Source)"
    $script:Updating = $true
    $x = 130
    foreach ($g in $GameList) {
      $cb = $boxes[$g.Id]
      $cb.Visible = ($g.Gen -eq $mod.Generation)
      if ($cb.Visible) { $cb.Location = New-Object System.Drawing.Point($x, 106); $x += $cb.PreferredSize.Width + 14; $cb.Checked = $true }
    }
    $btnSafe.Location = New-Object System.Drawing.Point(($x + 10), 102); $btnSafe.Visible = $true
    $script:Updating = $false
    Refresh-List
  } catch {
    $script:Updating = $false
    Show-Error "Couldn't open mod" $_.Exception.Message
  }
}

foreach ($cb in $boxes.Values) { $cb.add_CheckedChanged({ if (-not $script:Updating) { Refresh-List } }) }
$chkForce.add_CheckedChanged({ if (-not $script:Updating) { Refresh-List } })
$btnSafe.add_Click({
  if (-not $script:Current) { return }
  $safe = Get-SafeTargets $script:Current
  $script:Updating = $true
  foreach ($g in (Get-GenGames $script:Current.Generation)) { $boxes[$g.Id].Checked = ($safe -contains $g.Id) }
  $script:Updating = $false
  Refresh-List
})
$btnFolder.add_Click({ $p = @(Pick-Folder); if ($p.Count) { Load-Into $p[0] } })
$btnZip.add_Click({ $p = @(Pick-Zips); if ($p.Count) { Load-Into $p[0] } })
$btnOpen.add_Click({ Open-Output })
$btnConvert.add_Click({
  if (-not $script:Current) { return }
  try {
    $form.Cursor = 'WaitCursor'
    $r = Convert-Mod $script:Current (Get-Targets) $chkForce.Checked
    $form.Cursor = 'Default'
    $lblStatus.ForeColor = $Okc
    $lblStatus.Text = "Done. Saved to converted\$($script:Current.FolderName) and converted\$($script:Current.FolderName).zip (report next to them)."
    Show-Done "Converted!`n`nFolder: $($r.Folder)`nZip: $($r.Zip)`nReport: $($r.Report)" $r.Zip
  } catch {
    $form.Cursor = 'Default'
    Show-Error 'Not converted' $_.Exception.Message
  }
})

# =============================================================== tab 2: bundle
$bAddFolder = New-Button $page2 'Add mod folder...' 12 12 150
$bAddZip    = New-Button $page2 'Add mod .zip...' 170 12 140
$bRemove    = New-Button $page2 'Remove' 318 12 90
$bClear     = New-Button $page2 'Clear' 416 12 70
$bHint = New-Label $page2 '...or drag several mods onto this window' 498 18
$bHint.ForeColor = $Soft

[void](New-Label $page2 'Bundle name:' 12 58)
$bName = New-Object System.Windows.Forms.TextBox
$bName.Location = New-Object System.Drawing.Point(110, 55); $bName.Size = New-Object System.Drawing.Size(300, 24)
$bName.Text = "Pash's Mod Bundle"; $bName.BackColor = $Panel; $bName.ForeColor = $TextCol; $bName.BorderStyle = 'FixedSingle'
$page2.Controls.Add($bName)
$bNameNote = New-Label $page2 'This is the name shown in START > MODS. Each mod gets an ON/OFF switch in its MOD OPTIONS.' 420 58
$bNameNote.ForeColor = $Soft

$bConvert = New-Object System.Windows.Forms.CheckBox
$bConvert.Text = 'Also make each mod work on:'; $bConvert.AutoSize = $true; $bConvert.Checked = $true
$bConvert.Location = New-Object System.Drawing.Point(12, 92)
$page2.Controls.Add($bConvert)
$bBoxes = New-GameBoxes $page2 92
$bSafe = New-Button $page2 'Only safe games' 0 88 130
$bSafe.Visible = $false

$bList = New-List $page2 126 354

$bStatus = New-Label $page2 '' 12 488
$bStatus.AutoSize = $false; $bStatus.Size = New-Object System.Drawing.Size(950, 44)

$bForce = New-Object System.Windows.Forms.CheckBox
$bForce.Text = 'Make it anyway (mods marked No will not work in those games)'; $bForce.AutoSize = $true
$bForce.Location = New-Object System.Drawing.Point(12, 538); $bForce.Visible = $false
$page2.Controls.Add($bForce)

$bMake = New-Button $page2 'Make bundle' 832 566 130
$bMake.Enabled = $false; $bMake.Font = $Bold
$bOpen = New-Button $page2 'Open output folder' 664 566 160

$script:BundleMods = New-Object System.Collections.ArrayList

function Get-BundleGens { return ,@($script:BundleMods | ForEach-Object { $_.Generation } | Sort-Object -Unique) }

function Get-BundleTargets {
  if (-not $bConvert.Checked) { return $null }
  $gens = Get-BundleGens
  return ,@($GameList | Where-Object { $gens -contains $_.Gen -and $bBoxes[$_.Id].Checked } | ForEach-Object { $_.Id })
}

function Layout-BundleBoxes {
  $gens = Get-BundleGens
  $x = 220
  $script:Updating = $true
  foreach ($g in $GameList) {
    $cb = $bBoxes[$g.Id]
    $show = ($gens -contains $g.Gen)
    if ($show -and -not $cb.Visible) { $cb.Checked = $true }
    $cb.Visible = $show
    if ($show) { $cb.Location = New-Object System.Drawing.Point($x, 92); $x += $cb.PreferredSize.Width + 12 }
  }
  $script:Updating = $false
  $bSafe.Location = New-Object System.Drawing.Point(($x + 8), 88); $bSafe.Visible = ($gens.Count -gt 0)
}

function Refresh-Bundle {
  try { Refresh-BundleInner }
  catch {
    try { $bList.EndUpdate() } catch { }
    $bStatus.ForeColor = $Bad
    $bStatus.Text = 'Error: ' + $_.Exception.Message
    $bMake.Enabled = $false
  }
}

function Refresh-BundleInner {
  $targets = Get-BundleTargets
  $bList.BeginUpdate()
  $bList.Items.Clear(); $bList.Columns.Clear()
  [void]$bList.Columns.Add('Mod', 220)
  [void]$bList.Columns.Add('In-game switch', 140)
  [void]$bList.Columns.Add('Made in', 80)
  [void]$bList.Columns.Add('Will run on', 250)
  [void]$bList.Columns.Add('Notes', 420)
  $anyProblem = $false
  $ids = @{}
  foreach ($m in $script:BundleMods) { $k = (ConvertTo-SafeId $m.Id 'part').ToLower(); if ($ids.ContainsKey($k)) { $ids[$k]++ } else { $ids[$k] = 1 } }
  foreach ($m in $script:BundleMods) {
    $own = @()
    if ($null -ne $targets) { $own = @($targets | Where-Object { $GameById[$_].Gen -eq $m.Generation }) }
    if ($own.Count) {
      $runs = @($GameList | Where-Object { ($own -contains $_.Id) -or (($m.ListedGames -contains $_.Id) -and $_.Gen -ne $m.Generation) } | ForEach-Object { $_.Id })
      $problems = Get-Problems $m $own
      $checks = @($m.Findings | Where-Object { $f = $_; @($own | Where-Object { (Get-Status $f $_ $m) -eq 'Check' }).Count })
    } else {
      $runs = @($m.ListedGames); if ($runs.Count -eq 0) { $runs = @(Get-GenGames 1 | ForEach-Object { $_.Id }) }
      $problems = @(); $checks = @()
    }
    $note = ''
    $color = $Okc
    if ($ids[(ConvertTo-SafeId $m.Id 'part').ToLower()] -gt 1) { $note = 'Same id as another mod in the list - remove one.'; $color = $Bad; $anyProblem = $true }
    elseif ($problems.Count) {
      $note = "$($problems.Count) change(s) won't work everywhere: " + (($problems | ForEach-Object { ($_ -split ' -> ')[0] }) -join '; ')
      $color = $Bad; $anyProblem = $true
    } elseif ($checks.Count) { $note = 'Check: ' + (($checks | ForEach-Object { $_.Title }) -join '; '); $color = $Chk }
    elseif (-not $own.Count -and $null -ne $targets) { $note = "No Gen $($m.Generation) game ticked - keeps its own games." }
    $it = New-Object System.Windows.Forms.ListViewItem($m.Name)
    $it.UseItemStyleForSubItems = $false; $it.BackColor = $Panel; $it.ForeColor = $color
    foreach ($text in @((Get-PartLabel $m.Name), $GameById[$m.Origin].Label, (Format-Games $runs), $note)) {
      $s = $it.SubItems.Add($text); $s.BackColor = $Panel; $s.ForeColor = $TextCol
    }
    $it.SubItems[4].ForeColor = $color
    [void]$bList.Items.Add($it)
  }
  $bList.EndUpdate()

  $n = $script:BundleMods.Count
  $nameOk = [bool]($bName.Text.Trim())
  if ($n -lt 2) {
    $bStatus.ForeColor = $Chk; $bStatus.Text = "Add at least two mods ($n so far)."
  } elseif (-not $nameOk) {
    $bStatus.ForeColor = $Chk; $bStatus.Text = 'Give the bundle a name.'
  } elseif ($null -ne $targets -and $targets.Count -eq 0) {
    $bStatus.ForeColor = $Chk; $bStatus.Text = "Tick at least one game, or untick 'Also make each mod work on'."
  } elseif ($anyProblem) {
    $bStatus.ForeColor = $Bad
    $bStatus.Text = "Some mods won't work on every game ticked (red rows). Click 'Only safe games', remove them, or tick 'Make it anyway'."
  } else {
    $bStatus.ForeColor = $Okc
    $bStatus.Text = "Ready: $n mods in one, as '$($bName.Text.Trim())'. Switches start ON; changes apply the next time the game starts."
  }
  $bForce.Visible = $anyProblem
  if (-not $anyProblem) { $bForce.Checked = $false }
  $bMake.Enabled = ($n -ge 2) -and $nameOk -and -not ($null -ne $targets -and $targets.Count -eq 0) -and ((-not $anyProblem) -or $bForce.Checked)
}

function Add-BundleMods([string[]]$paths) {
  $errors = @()
  foreach ($p in $paths) {
    try { [void]$script:BundleMods.Add((Load-ModInfo $p)) } catch { $errors += "$p`n  $($_.Exception.Message)" }
  }
  try { Layout-BundleBoxes } catch { $errors += "Game tick boxes: $($_.Exception.Message)" }
  Refresh-Bundle
  if ($errors.Count) { Show-Error "Couldn't add" ($errors -join "`n`n") }
}

foreach ($cb in $bBoxes.Values) { $cb.add_CheckedChanged({ if (-not $script:Updating) { Refresh-Bundle } }) }
$bConvert.add_CheckedChanged({ foreach ($cb in $bBoxes.Values) { $cb.Enabled = $bConvert.Checked }; $bSafe.Enabled = $bConvert.Checked; Refresh-Bundle })
$bForce.add_CheckedChanged({ if (-not $script:Updating) { Refresh-Bundle } })
$bName.add_TextChanged({ Refresh-Bundle })
$bAddFolder.add_Click({ $p = @(Pick-Folder); if ($p.Count) { Add-BundleMods $p } })
$bAddZip.add_Click({ $p = @(Pick-Zips); if ($p.Count) { Add-BundleMods $p } })
$bRemove.add_Click({
  $idx = @($bList.SelectedIndices | Sort-Object -Descending)
  foreach ($i in $idx) { Close-Mod $script:BundleMods[$i]; $script:BundleMods.RemoveAt($i) }
  Layout-BundleBoxes; Refresh-Bundle
})
$bClear.add_Click({
  foreach ($m in $script:BundleMods) { Close-Mod $m }
  $script:BundleMods.Clear(); Layout-BundleBoxes; Refresh-Bundle
})
$bSafe.add_Click({
  # a game stays ticked only if every mod of its generation is fully safe there
  $script:Updating = $true
  foreach ($g in $GameList) {
    $cb = $bBoxes[$g.Id]
    if (-not $cb.Visible) { continue }
    $ok = $true
    foreach ($m in $script:BundleMods) { if ($m.Generation -eq $g.Gen -and -not ((Get-SafeTargets $m) -contains $g.Id)) { $ok = $false } }
    $cb.Checked = $ok
  }
  $script:Updating = $false
  Refresh-Bundle
})
$bOpen.add_Click({ Open-Output })
$bMake.add_Click({
  try {
    $form.Cursor = 'WaitCursor'
    $r = New-Bundle @($script:BundleMods) (Get-BundleTargets) $bForce.Checked $bName.Text.Trim()
    $form.Cursor = 'Default'
    $bStatus.ForeColor = $Okc
    $bStatus.Text = "Done. Saved to $($r.Folder) (zip and report next to it)."
    Show-Done "Bundle made!`n`nFolder: $($r.Folder)`nZip: $($r.Zip)`nReport: $($r.Report)`n`nInstall the zip, and turn off the separate copies of these mods." $r.Zip
  } catch {
    $form.Cursor = 'Default'
    Show-Error 'Bundle not made' $_.Exception.Message
  }
})


# =============================================================== layout
# Bottom rows are placed from each page's real size (anchors were measured
# against a page that wasn't sized yet, which pushed the buttons off-screen).
function Set-Box($c, [int]$x, [int]$y, [int]$w, [int]$h) {
  $c.Location = New-Object System.Drawing.Point($x, $y)
  if ($w -gt 0) { $c.Size = New-Object System.Drawing.Size($w, $h) }
}
function Layout-Pages {
  foreach ($page in @($page1, $page2)) {
    $w = [int]$page.ClientSize.Width; $h = [int]$page.ClientSize.Height
    if ($w -lt 200 -or $h -lt 200) { continue }
    $bh = [int][Math]::Max(30, $Bold.Height + 12)
    $btnY = $h - $bh - 10
    $forceY = $btnY - 30
    $statusY = $forceY - 48
    if ($page -eq $page1) {
      Set-Box $lblInfo 12 78 ($w - 24) 20
      $top = 140
      Set-Box $list 12 $top ($w - 24) ([Math]::Max(60, $statusY - $top - 8))
      Set-Box $lblStatus 12 $statusY ($w - 24) 44
      Set-Box $chkForce 12 $forceY 0 0
      Set-Box $btnConvert ($w - 12 - 120) $btnY 120 $bh
      Set-Box $btnOpen ($w - 12 - 120 - 8 - 160) $btnY 160 $bh
      Set-Box $lblVer 12 ($btnY + 8) 0 0
    } else {
      $top = 126
      Set-Box $bList 12 $top ($w - 24) ([Math]::Max(60, $statusY - $top - 8))
      Set-Box $bStatus 12 $statusY ($w - 24) 44
      Set-Box $bForce 12 $forceY 0 0
      Set-Box $bMake ($w - 12 - 140) $btnY 140 $bh
      Set-Box $bOpen ($w - 12 - 140 - 8 - 160) $btnY 160 $bh
    }
  }
}
foreach ($c in @($form, $tabs, $page1, $page2)) { $c.add_Resize({ Layout-Pages }) }
$tabs.add_SelectedIndexChanged({ Layout-Pages })

# =============================================================== drag and drop, start
$onDragEnter = { param($s, $e) if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) { $e.Effect = 'Copy' } }
$onDragDrop = {
  param($s, $e)
  try {
    $files = @($e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop))
    if (-not $files.Count) { return }
    if ($tabs.SelectedTab -eq $page2 -or $files.Count -gt 1) { $tabs.SelectedTab = $page2; Add-BundleMods $files }
    else { Load-Into $files[0] }
  } catch { Show-Error 'Something went wrong' $_.Exception.Message }
}
# the tab control covers the whole window, so every control the cursor can
# be over takes the drop, not just the form behind them
foreach ($c in @($form, $tabs, $page1, $page2, $list, $bList)) {
  $c.AllowDrop = $true
  $c.add_DragEnter($onDragEnter)
  $c.add_DragDrop($onDragDrop)
}
$form.add_FormClosed({
  if ($script:Current) { Close-Mod $script:Current }
  foreach ($m in $script:BundleMods) { Close-Mod $m }
})
$form.add_Shown({
  Layout-Pages
  $start = @($Path | Where-Object { $_ })
  if ($Bundle -or $start.Count -gt 1) { $tabs.SelectedTab = $page2; if ($start.Count) { Add-BundleMods $start } }
  elseif ($start.Count -eq 1) { Load-Into $start[0] }
  Refresh-Bundle
})

[void]$form.ShowDialog()
