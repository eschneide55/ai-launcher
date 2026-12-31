# The plain window of the AI Launcher, from before the glass one (Glass.ps1, 2026-12-30). It opens when WebView2 is missing or fails, or
# with Claude-Launcher.ps1 -Classic, and the tests of what the buttons start use it (-NoShow). Once the glass window has run on every
# computer, this file and the dialogs in Sessions.ps1 can go. Dot-sourced by Claude-Launcher.ps1.
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
# ---------- window ----------
$dotChar = [string][char]0x25CF   # filled circle
$sepText = '  ' + [char]0x00B7 + '  '

$form = New-Object System.Windows.Forms.Form
$form.Text = $AppName
$form.ClientSize = New-Object System.Drawing.Size(560, 712)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.KeyPreview = $true
$form.Font = New-UiFont 10
$form.BackColor = $Theme.Back
$form.ForeColor = $Theme.Text
$icon = Join-Path $AppRoot $AppIcon
if (Test-Path $icon) { $form.Icon = New-Object System.Drawing.Icon($icon) }
# The logo in the header. Loaded from memory, so the file stays free for the sync.
$logoFile = Join-Path $AppRoot 'logo\ai-launcher-orb-80.png'
$script:logoImage = $null
if (Test-Path $logoFile) {
    try { $script:logoImage = [System.Drawing.Image]::FromStream((New-Object IO.MemoryStream(, [IO.File]::ReadAllBytes($logoFile)))) } catch { }
}
# No flicker when the cards behind the controls are repainted.
$form.GetType().GetProperty('DoubleBuffered', [Reflection.BindingFlags]'Instance, NonPublic').SetValue($form, $true, $null)

# Header: logo, title, and what is in the list.
$title = New-Object System.Windows.Forms.Label
$title.Text = $AppName; $title.Font = New-UiFont 16 'Semibold'; $title.ForeColor = $Theme.Text
$title.SetBounds(68, 36, 144, 30)   # no wider: the switch is beside it, and the first control added lies on top
$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Font = New-UiFont 9; $subtitle.ForeColor = $Theme.Muted; $subtitle.UseMnemonic = $false
$subtitle.SetBounds(70, 66, 470, 20)
$form.Controls.AddRange(@($title, $subtitle))
$script:hiddenCats = @()

# Where Claude opens on this computer: a switch with three positions (user asked for it 2026-12-30).
$openLabel = New-Object System.Windows.Forms.Label
$openLabel.Text = 'Claude opens in'; $openLabel.Font = New-UiFont 9; $openLabel.ForeColor = $Theme.Muted
$openLabel.SetBounds(214, 34, 117, 30); $openLabel.TextAlign = 'MiddleRight'
$form.Controls.Add($openLabel)
$openTip = New-Object System.Windows.Forms.ToolTip
$openButtons = [ordered]@{
    browser  = @('Browser', "claude.ai/code in your browser. Claude still runs on this computer, in a terminal tab`nthat has to stay open; you can also go on from your phone or another computer.")
    desktop  = @('App', 'The Claude desktop app.')
    terminal = @('CLI', 'Claude Code in a terminal tab. Codex, agy and DeepSeek always open here.')
}
$openBar = New-Object System.Windows.Forms.Panel   # the track the three positions lie in
$openBar.SetBounds(337, 34, 207, 30); $openBar.BackColor = $Theme.Card
$openBar.Add_Paint({ param($s, $e)
    $e.Graphics.SmoothingMode = 'AntiAlias'; $e.Graphics.Clear($Theme.Back)
    Fill-Rounded $e.Graphics $Theme.Card (New-Object System.Drawing.RectangleF(0.5, 0.5, ($s.Width - 1.5), ($s.Height - 1.5))) 9 $Theme.Line
})
$form.Controls.Add($openBar)
$openX = 3
foreach ($k in @($openButtons.Keys)) {
    $b = New-Button $openButtons[$k][0] $openX 3 67 24 $openBar { Set-OpenIn $this.Tag }
    $b.Tag = $k; $b.Font = New-UiFont 9; Set-ButtonStyle $b 'segment'
    $openTip.SetToolTip($b, $openButtons[$k][1])
    $openButtons[$k] = $b; $openX += 67
}
function Show-OpenIn {
    foreach ($k in $openButtons.Keys) { $openButtons[$k].AccessibleDescription = $(if ($k -eq (Get-OpenIn)) { 'segment-on' } else { 'segment' }); $openButtons[$k].Invalidate() }
}
function Set-OpenIn([string]$where) { $settings.app = $where; Save-Local; Show-OpenIn }
Show-OpenIn

# Cards drawn behind the controls: the project list and the details of the selected project.
$treeCard = New-Object System.Drawing.RectangleF(16, 96, 528, 352)
$infoCard = New-Object System.Drawing.RectangleF(16, 498, 528, 86)
$form.Add_Paint({ param($s, $e)
    $g = $e.Graphics
    $g.SmoothingMode = 'AntiAlias'
    Fill-Rounded $g $Theme.Card $treeCard 12 $Theme.Line
    Fill-Rounded $g $Theme.Card $infoCard 12 $Theme.Line
    if ($script:logoImage) {
        $g.InterpolationMode = 'HighQualityBicubic'
        $g.DrawImage($script:logoImage, 20, 40, 40, 40)
    } else { Fill-Rounded $g (ConvertTo-Color '#D97757') (New-Object System.Drawing.RectangleF(20, 40, 40, 40)) 8 }
    $pen = New-Object System.Drawing.Pen($Theme.Line)
    $g.DrawLine($pen, 16, 656, 544, 656)
    $pen.Dispose()
})

$fontProject = New-UiFont 10.5
$fontProjectBold = New-UiFont 10.5 'Semibold'
$fontCategory = New-UiFont 10 'Semibold'
$fontSmall = New-UiFont 8.5
$script:lastUsed = @{}   # project node -> time of its last chat
$script:lastAgent = @{}  # project node -> the AI it was with

$tree = New-Object System.Windows.Forms.TreeView
$tree.SetBounds(24, 104, 512, 336)
$tree.BorderStyle = 'None'
$tree.BackColor = $Theme.Card
$tree.ForeColor = $Theme.Text
$tree.Font = $fontProject
$tree.ItemHeight = 32
$tree.HideSelection = $false
$tree.FullRowSelect = $true
$tree.HotTracking = $true
$tree.ShowLines = $false
$tree.ShowPlusMinus = $false
$tree.ShowRootLines = $false
$tree.DrawMode = 'OwnerDrawAll'
$form.Controls.Add($tree)
# (Add-ProjectNode sets each project's NodeFont to this.)
$plainFont = $fontProject

function Format-Ago($time) {
    $span = (Get-Date) - $time
    if ($span.TotalMinutes -lt 60) { return "$([int][Math]::Max(1, $span.TotalMinutes)) min ago" }
    if ($span.TotalHours -lt 24) { return "$([int]$span.TotalHours) h ago" }
    if ($span.TotalDays -lt 7) { return "$([int]$span.TotalDays) d ago" }
    $time.ToString('d MMM')
}

function Update-LastUsed {
    $script:lastUsed = @{}; $script:lastAgent = @{}
    foreach ($n in Get-AllProjectNodes) {
        $s = Get-LastChat $n
        if ($s) { try { $script:lastUsed[$n] = ([datetime]$s.ended).ToLocalTime(); $script:lastAgent[$n] = [string]$s.agent } catch { } }
    }
    $cats = @($tree.Nodes).Count
    $projects = @(Get-AllProjectNodes).Count
    $subtitle.Text = "$projects projects in $cats categories" + $sepText + (Compress-ProjectPath $RepoRoot) + $sepText + 'double-click to open'
    $tree.Invalidate()
}

$tree.Add_DrawNode({ param($s, $e)
    $b = $e.Bounds
    if ($b.Height -le 0) { return }
    $g = $e.Graphics
    $g.SmoothingMode = 'AntiAlias'
    $n = $e.Node
    $w = $tree.ClientSize.Width
    $row = New-Object System.Drawing.Rectangle(0, $b.Y, $w, $b.Height)
    $back = New-Object System.Drawing.SolidBrush($Theme.Card)
    $g.FillRectangle($back, $row); $back.Dispose()
    $selected = $n.IsSelected
    $hot = ($e.State -band [System.Windows.Forms.TreeNodeStates]::Hot) -ne 0
    $left = [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, SingleLine, EndEllipsis, NoPrefix'
    $right = [System.Windows.Forms.TextFormatFlags]'Right, VerticalCenter, SingleLine, NoPrefix'
    if ($n.Level -eq 0) {
        if ($selected -or $hot) {
            Fill-Rounded $g $(if ($selected) { $Theme.Raised } else { $Theme.Hover }) (New-Object System.Drawing.RectangleF(4, ($b.Y + 3), ($w - 8), ($b.Height - 6))) 7
        }
        $count = "$($n.Nodes.Count)"
        $textRect = New-Object System.Drawing.Rectangle(12, ($b.Y + 4), ($w - 60), $b.Height)
        $catColor = $CategoryColors[$n.Index % $CategoryColors.Count]
        [System.Windows.Forms.TextRenderer]::DrawText($g, $n.Text.ToUpper(), $fontCategory, $textRect, $catColor, $left)
        # A thin line in the same colour under the heading, fading into the card.
        $lineY = $b.Y + $b.Height - 3
        $fade = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Point(12, 0)), (New-Object System.Drawing.Point(($w - 16), 0)), ([System.Drawing.Color]::FromArgb(150, $catColor)), ([System.Drawing.Color]::FromArgb(0, $catColor)))
        $g.FillRectangle($fade, 12, $lineY, ($w - 28), 1.5); $fade.Dispose()
        $countRect = New-Object System.Drawing.Rectangle(($w - 76), ($b.Y + 4), 44, $b.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $count, $fontSmall, $countRect, $Theme.Faint, $right)
        $cx = $w - 22; $cy = $b.Y + 4 + $b.Height / 2
        $pen = New-Object System.Drawing.Pen($Theme.Faint, 1.6)
        if ($n.IsExpanded) { $g.DrawLines($pen, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(($cx - 4), ($cy - 2))), (New-Object System.Drawing.PointF($cx, ($cy + 2))), (New-Object System.Drawing.PointF(($cx + 4), ($cy - 2))))) }
        else { $g.DrawLines($pen, [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(($cx - 2), ($cy - 4))), (New-Object System.Drawing.PointF(($cx + 2), $cy)), (New-Object System.Drawing.PointF(($cx - 2), ($cy + 4))))) }
        $pen.Dispose()
        return
    }
    if ($selected -or $hot) {
        $r = New-Object System.Drawing.RectangleF(4, ($b.Y + 2), ($w - 8), ($b.Height - 4))
        Fill-Rounded $g $(if ($selected) { $Theme.AccentDim } else { $Theme.Hover }) $r 7
        if ($selected) { Fill-Rounded $g $Theme.Accent (New-Object System.Drawing.RectangleF(4, ($b.Y + 8), 3, ($b.Height - 16))) 1.5 }
    }
    $color = $CategoryColors[$n.Parent.Index % $CategoryColors.Count]
    $dot = New-Object System.Drawing.SolidBrush($color)
    $g.FillEllipse($dot, 20, ($b.Y + $b.Height / 2 - 4), 8, 8); $dot.Dispose()
    $when = $script:lastUsed[$n]
    $nameRect = New-Object System.Drawing.Rectangle(38, $b.Y, ($w - 150), $b.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($g, $n.Text, $(if ($selected) { $fontProjectBold } else { $fontProject }), $nameRect, $Theme.Text, $left)
    if ($when) {
        $whenRect = New-Object System.Drawing.Rectangle(($w - 112), $b.Y, 96, $b.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($g, (Format-Ago $when), $fontSmall, $whenRect, $Theme.Faint, $right)
        $agent = $Agents[[string]$script:lastAgent[$n]]   # a small dot in the colour of the AI it was with
        if ($agent) { $ad = New-Object System.Drawing.SolidBrush($agent.Color); $g.FillEllipse($ad, ($w - 12), ($b.Y + $b.Height / 2 - 3), 6, 6); $ad.Dispose() }
    }
})

# Details of the selected project, on the lower card.
$infoName = New-Object System.Windows.Forms.Label
$infoName.SetBounds(32, 508, 496, 28); $infoName.Font = New-UiFont 12.5 'Semibold'
$infoPath = New-Object System.Windows.Forms.Label
$infoPath.SetBounds(32, 536, 496, 20); $infoPath.Font = New-UiFont 9; $infoPath.AutoEllipsis = $true
$infoFacts = New-Object System.Windows.Forms.Label
$infoFacts.SetBounds(32, 557, 496, 20); $infoFacts.Font = New-UiFont 9
foreach ($l in @($infoName, $infoPath, $infoFacts)) { $l.BackColor = $Theme.Card; $l.UseMnemonic = $false }
$infoName.ForeColor = $Theme.Text; $infoPath.ForeColor = $Theme.Muted; $infoFacts.ForeColor = $Theme.Muted
$form.Controls.AddRange(@($infoName, $infoPath, $infoFacts))

$btnAddCat = New-Button '+ Category' 16 456 108 32 $form { Add-Category }
$btnAddProj = New-Button '+ Project' 130 456 100 32 $form { Add-Project }
$btnRename = New-Button 'Rename' 352 456 92 32 $form { Rename-Selected }
$btnRemove = New-Button 'Remove' 450 456 94 32 $form { Remove-Selected }
foreach ($b in @($btnAddCat, $btnAddProj, $btnRename, $btnRemove)) { Set-ButtonStyle $b 'ghost'; $b.Font = New-UiFont 9.5 }

$btnNew = New-Button 'New session' 16 596 172 46 $form { New-Session $tree.SelectedNode }
$btnCont = New-Button 'Continue last' 194 596 172 46 $form { Resume-Chat $tree.SelectedNode (Get-LastChat $tree.SelectedNode) $false }
$btnRes = New-Button 'Pick old session' 372 596 172 46 $form { Open-Chats $tree.SelectedNode }
Set-ButtonStyle $btnNew 'primary'; Set-ButtonStyle $btnCont; Set-ButtonStyle $btnRes
foreach ($b in @($btnNew, $btnCont, $btnRes)) { $b.Font = New-UiFont 10.5 'Semibold' }

$btnFind = New-Button 'Search all chats' 16 668 154 32 $form { Open-Chats $tree.SelectedNode -All }
Set-ButtonStyle $btnFind 'ghost'; $btnFind.Font = New-UiFont 9.5

$syncDot = New-Object System.Windows.Forms.Label
$syncDot.Text = $dotChar; $syncDot.ForeColor = $Theme.Faint; $syncDot.Font = New-UiFont 9
$syncDot.SetBounds(186, 668, 18, 32); $syncDot.TextAlign = 'MiddleCenter'
$syncLabel = New-Object System.Windows.Forms.Label
$syncLabel.SetBounds(204, 668, 240, 32)
$syncLabel.TextAlign = 'MiddleLeft'
$syncLabel.ForeColor = $Theme.Muted
$syncLabel.Font = New-UiFont 9
$syncLabel.UseMnemonic = $false
$syncLabel.AutoEllipsis = $true
foreach ($l in @($syncDot, $syncLabel)) { $l.Cursor = 'Hand'; $l.Add_Click({ Show-SyncDetails }) }
$form.Controls.AddRange(@($syncDot, $syncLabel))
$btnSync = New-Button 'Sync now' 452 668 92 32 $form { Start-Sync }
Set-ButtonStyle $btnSync; $btnSync.Font = New-UiFont 9.5

$syncWatch = New-Object System.Windows.Forms.Timer
$syncWatch.Interval = 500
$syncWatch.Add_Tick({ if ($script:syncProc.HasExited) { $syncWatch.Stop(); Complete-Sync } })
# While the window is open, sync every 15 minutes.
$syncEvery = New-Object System.Windows.Forms.Timer
$syncEvery.Interval = 15 * 60 * 1000
$syncEvery.Add_Tick({ Start-Sync })

# ---------- menus ----------
function Add-Item($items, [string]$text, [scriptblock]$click) {
    $i = New-Object System.Windows.Forms.ToolStripMenuItem($text)
    if ($click) { $i.Add_Click($click) }
    [void]$items.Add($i)
    $i
}

$menu = New-Object System.Windows.Forms.MenuStrip
$menu.Renderer = $MenuRenderer
$menu.BackColor = $Theme.Back
$menu.ForeColor = $Theme.Text
$menu.Padding = New-Object System.Windows.Forms.Padding(10, 4, 0, 2)
$mProject = Add-Item $menu.Items '&Project' $null
$mSettings = Add-Item $menu.Items '&Settings' $null

$context = New-Object System.Windows.Forms.ContextMenuStrip
$context.Renderer = $MenuRenderer
$repoItems = New-Object System.Collections.ArrayList
$historyItems = New-Object System.Collections.ArrayList
$shareItems = New-Object System.Collections.ArrayList
foreach ($items in @($mProject.DropDownItems, $context.Items)) {
    [void](Add-Item $items 'Open folder' { $d = Get-NodeDir $tree.SelectedNode; if ($d) { Open-Folder $d } })
    [void](Add-Item $items 'Edit instructions (CLAUDE.md)' { $d = Get-NodeDir $tree.SelectedNode; if ($d) { Edit-File (Join-Path $d 'CLAUDE.md') "# $($tree.SelectedNode.Text)`r`n" } })
    [void](Add-Item $items 'Open memory folder' { $d = Get-NodeDir $tree.SelectedNode; if ($d) { Open-Folder (Join-Path (Get-DataDir $d) 'memory') } })
    [void]$items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    [void]$repoItems.Add((Add-Item $items 'Resume a cloud session (claude.ai/code)...' { Start-Session $tree.SelectedNode 'teleport' }))
    [void]$repoItems.Add((Add-Item $items 'Open on GitHub' { Open-GitHubPage }))
    [void](Add-Item $items 'Link to a GitHub repo...' { Set-ProjectRepo })
    [void]$historyItems.Add((Add-Item $items 'Sync chat history across computers' { Switch-HistorySync }))
    [void]$shareItems.Add((Add-Item $items 'Share the text of its chats (where the chats themselves stay here)' { Switch-ShareText }))
    [void]$items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    [void](Add-Item $items 'Rename (F2)' { Rename-Selected })
    [void](Add-Item $items 'Remove (Del)' { Remove-Selected })
    [void](Add-Item $items 'Move up' { Move-Selected -1 })
    [void](Add-Item $items 'Move down' { Move-Selected 1 })
}
$tree.ContextMenuStrip = $context

function Update-MenuState {
    $p = Get-Project $tree.SelectedNode
    $owner = if ($p) { Get-RepoProject (Expand-ProjectPath $p.path) }
    foreach ($i in $repoItems) { $i.Enabled = [bool]$owner }
    foreach ($i in $shareItems) { $i.Enabled = [bool]$p -and $p.syncHistory -eq $false; $i.Checked = [bool]$p -and [bool]$p.shareText }
    foreach ($i in $historyItems) { $i.Enabled = [bool]$p; $i.Checked = [bool]$p -and $p.syncHistory -ne $false }
}
$context.Add_Opening({ Update-MenuState })
$mProject.Add_DropDownOpening({ Update-MenuState })

$mSettings.Add_DropDownOpening({ try { $backgroundItem.Checked = Test-SyncTask } catch { } })
[void](Add-Item $mSettings.DropDownItems 'Clean up the memory...' { Invoke-CleanUp })
[void](Add-Item $mSettings.DropDownItems 'DeepSeek key...' { Set-DeepSeekKey })
[void](Add-Item $mSettings.DropDownItems 'Set up this computer (install or sign in to an AI)...' { Start-Setup })
[void]$mSettings.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void](Add-Item $mSettings.DropDownItems 'Claude Code settings (settings.json)' { Edit-File (Join-Path $ClaudeHome 'settings.json') "{}`r`n" })
[void](Add-Item $mSettings.DropDownItems 'Instructions for all projects (global CLAUDE.md)' { Edit-File (Join-Path $ClaudeHome 'CLAUDE.md') "# About me and how I like to work (applies to every project)`r`n`r`n" })
[void](Add-Item $mSettings.DropDownItems 'Skills folder' { Open-Folder (Join-Path $ClaudeHome 'skills') })
[void](Add-Item $mSettings.DropDownItems 'Connectors (claude.ai, in browser)' { Start-Process 'https://claude.ai/settings/connectors' })
[void](Add-Item $mSettings.DropDownItems 'Cloud sessions (claude.ai/code, in browser)' { Start-Process 'https://claude.ai/code' })
[void](Add-Item $mSettings.DropDownItems 'Usage (claude.ai, in browser)' { Start-Process 'https://claude.ai/settings/usage' })
[void]$mSettings.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void](Add-Item $mSettings.DropDownItems 'Sync with GitHub now (F5)' { Start-Sync })
$backgroundItem = Add-Item $mSettings.DropDownItems 'Sync in the background, also while this app is closed (this computer)' { Switch-BackgroundSync }
[void](Add-Item $mSettings.DropDownItems 'Last sync details' { Show-SyncDetails })
[void](Add-Item $mSettings.DropDownItems 'This app on GitHub' {
    Open-AppPage
})
[void](Add-Item $mSettings.DropDownItems 'App folder' { Open-Folder $AppRoot })
[void]$mSettings.DropDownItems.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void](Add-Item $mSettings.DropDownItems 'Wiki: index (wiki\index.md)' { Edit-File (Join-Path $RepoRoot 'wiki\index.md') "# Wiki index`r`n" })
[void](Add-Item $mSettings.DropDownItems 'Wiki folder' { Open-Folder (Join-Path $RepoRoot 'wiki') })
[void](Add-Item $mSettings.DropDownItems 'Raw sources: drop files here (raw\sources)' { Open-Folder (Join-Path $RepoRoot 'raw\sources') })
$form.Controls.Add($menu)
$form.MainMenuStrip = $menu

# ---------- behaviour ----------
function Update-Buttons {
    $n = $tree.SelectedNode
    $p = Get-Project $n
    $dir = if ($p) { Expand-ProjectPath $p.path }
    $session = if ($dir) { Get-LastChat $n }
    $btnNew.Enabled = [bool]$dir
    $btnRes.Enabled = [bool]$dir
    $btnCont.Enabled = [bool]$session
    $btnRename.Enabled = [bool]$n
    $btnRemove.Enabled = [bool]$n
    if (-not $dir) {
        $infoName.Text = if ($n) { $n.Text } else { 'No project selected' }
        $infoPath.Text = if ($n) { "$($n.Nodes.Count) project(s) in this category" } else { '' }
        $infoFacts.Text = 'Pick a project to start a session, or add one with + Project.'
        return
    }
    $owner = Get-RepoProject $dir
    $facts = @()
    if (-not (Test-Path -LiteralPath $dir)) { $facts += $(if ($owner) { 'Not on this computer yet (downloads on first use)' } else { 'Folder not found on this computer' }) }
    elseif ($session) { $facts += "Last: $($Agents[[string]$session.agent].Name), $(Format-ChatTime $session.ended)" }
    else { $facts += 'No sessions yet' }
    if ($owner) { $facts += "GitHub: $($owner.repo)" }
    if ($p.syncHistory -eq $false) { $facts += $(if ($p.shareText) { 'only the text of its chats syncs' } else { 'chats stay on this PC' }) }
    $infoName.Text = $n.Text
    $infoPath.Text = $dir
    $infoFacts.Text = $facts -join $sepText
}

$tree.Add_AfterSelect({ Update-Buttons })
# Right-click selects the item first, so the menu acts on what was clicked.
$tree.Add_NodeMouseClick({ param($s, $e)
    if ($e.Button -eq 'Right') { $tree.SelectedNode = $e.Node }
    elseif ($e.Node.Level -eq 0 -and $e.X -gt $tree.ClientSize.Width - 64) { $e.Node.Toggle() }   # the chevron
})
$tree.Add_NodeMouseDoubleClick({ param($s, $e)
    if ($e.Button -eq 'Left' -and (Get-Project $e.Node)) { if (Get-LastChat $e.Node) { Open-Chats $e.Node } else { New-Session $e.Node } }
})
$tree.Add_KeyDown({ param($s, $e)
    if ($e.KeyCode -eq 'Return' -and (Get-Project $tree.SelectedNode)) { $e.SuppressKeyPress = $true; New-Session $tree.SelectedNode }
    elseif ($e.KeyCode -eq 'F2') { Rename-Selected }
    elseif ($e.KeyCode -eq 'Delete') { Remove-Selected }
})
$form.Add_KeyDown({ param($s, $e)
    if ($e.KeyCode -eq 'F5') { $e.Handled = $true; Start-Sync }
    elseif ($e.Control -and $e.KeyCode -eq 'F') { $e.SuppressKeyPress = $true; Open-Chats $tree.SelectedNode -All }
})
$form.Add_FormClosing({
    if ($quietRun) { return }
    Save-Local
    # One last sync, which carries on after the window has closed.
    if (-not ($script:syncProc -and -not $script:syncProc.HasExited)) { Start-Sync }
})
# Coming back to the window: refresh "Last used", and sync if the last one is over 5 minutes old
# (1 minute with the desktop app, where no terminal tab sends the chat when it ends).
$form.Add_Load({ Complete-DarkWindow $this })
$form.Add_Activated({
    Update-ChatCache
    Update-LastUsed
    Update-Buttons
    if (((Get-Date) - $script:syncStarted).TotalMinutes -gt $(if ((Get-OpenIn) -eq 'desktop') { 1 } else { 5 })) { Start-Sync }
})
