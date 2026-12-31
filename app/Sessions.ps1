# The two windows around a session, used by Claude-Launcher.ps1 (dot-sourced after Theme.ps1): which AI and model a new
# session gets (Select-Agent), and the chats of all AIs to go on with (Show-Chats). The chats come from the memory
# (brain\brain.mjs). Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.

$Agents = [ordered]@{
    claude   = @{ Name = 'Claude';   Color = ConvertTo-Color '#D97757' }
    codex    = @{ Name = 'Codex';    Color = ConvertTo-Color '#6FA8DC' }
    agy      = @{ Name = 'agy';      Color = ConvertTo-Color '#8FC27F' }
    deepseek = @{ Name = 'DeepSeek'; Color = ConvertTo-Color '#A08CF0' }
}
$AgyModelFile = Join-Path $RepoRoot '.brain\agy-models.txt'

# The models an AI offers, as @{ Id; Text }. An empty id is the AI's own setting. Codex and agy say themselves what they
# have (Codex in a file it keeps, agy when asked: Update-AgyModels), so new models appear here without a change.
$script:codexModels = @{}
function Get-AgentModels([string]$agent, [int]$account = 0) {
    $list = @(@{ Id = ''; Text = 'Default' })
    switch ($agent) {
        'claude' { foreach ($m in 'opus', 'sonnet', 'haiku', 'fable') { $list += @{ Id = $m; Text = $m.Substring(0, 1).ToUpper() + $m.Substring(1) + ' (newest)' } } }
        'deepseek' { $list = @(@{ Id = 'deepseek-flash[1m]'; Text = 'DeepSeek Flash' }, @{ Id = 'deepseek-v4-pro'; Text = 'DeepSeek V4 Pro (costs more)' }) }
        'codex' {
            $found = @(); $f = [IO.FileInfo](Join-Path (Get-CodexHome $account) 'models_cache.json'); $was = $script:codexModels[$f.FullName]
            if ($was -and $was.at -eq $f.LastWriteTimeUtc) { $found = $was.list }   # a big file, read again only when it changed
            else {
                try {
                    $j = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json
                    $found = @($j.models | Where-Object { $_.visibility -eq 'list' } | ForEach-Object { @{ Id = [string]$_.slug; Text = [string]$_.display_name } })
                    $script:codexModels[$f.FullName] = @{ at = $f.LastWriteTimeUtc; list = $found }
                } catch { }
            }
            if (-not $found) { $found = @($CodexModels.Keys | ForEach-Object { @{ Id = $CodexModels[$_]; Text = $_ } }) }
            $list += $found
        }
        'agy' {
            try { foreach ($l in [IO.File]::ReadAllLines($AgyModelFile)) { $p = $l -split "`t"; if ($p.Count -eq 2 -and $p[0] -match '^[\w.-]+$') { $list += @{ Id = $p[0]; Text = $p[1] } } } } catch { }
        }
    }
    $list
}
# Asking agy takes a few seconds, so it is done in the background once a day, for the next time.
function Update-AgyModels {
    $exe = Get-AgentExe 'agy'
    if (-not $exe -or ((Test-Path -LiteralPath $AgyModelFile) -and (Get-Item -LiteralPath $AgyModelFile).LastWriteTime -gt (Get-Date).AddDays(-1))) { return }
    [void][IO.Directory]::CreateDirectory((Split-Path $AgyModelFile))
    $cmd = "`$m = @(& '$($exe.Replace("'", "''"))' models 2>`$null | Where-Object { `$_ -match '^[\w.-]+\t' }); if (`$m) { [IO.File]::WriteAllLines('$($AgyModelFile.Replace("'", "''"))', [string[]]`$m) }"
    $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe'
    $psi.Arguments = '-NoProfile -NonInteractive -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    try { [void][System.Diagnostics.Process]::Start($psi) } catch { }
}
# Why an AI cannot be started here; '' when it can.
function Get-AgentProblem([string]$agent) {
    if (-not (Get-AgentExe $agent)) { return "$($Agents[$agent].Name) is not installed on this computer: Settings > Set up this computer." }
    if ($agent -eq 'deepseek' -and -not @(Get-AccountNumbers 'deepseek').Count) { return 'DeepSeek needs your key from platform.deepseek.com: Accounts and plans, DeepSeek.' }
    ''
}

function Draw-Row($g, $bounds, [bool]$selected) {
    $g.SmoothingMode = 'AntiAlias'
    $bg = New-Object System.Drawing.SolidBrush($Theme.Card); $g.FillRectangle($bg, $bounds); $bg.Dispose()
    if ($selected) { Fill-Rounded $g $Theme.AccentDim (New-Object System.Drawing.RectangleF(($bounds.X + 2), ($bounds.Y + 2), ($bounds.Width - 4), ($bounds.Height - 4))) 6 }
}
$rowLeft = [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, SingleLine, EndEllipsis, NoPrefix'
$rowRight = [System.Windows.Forms.TextFormatFlags]'Right, VerticalCenter, SingleLine, NoPrefix'

# Which AI, which model. Returns @{ agent; model; brief }, or $null when cancelled. $about says what it is for.
function Select-Agent([string]$heading, [string]$about, [string]$agent, [string]$model, [bool]$handoff, [int]$account = 0, [string]$keep = '', [string]$SnapshotFile = '') {
    if (-not $Agents.Contains($agent)) { $agent = 'claude' }
    $script:pickAgent = $agent; $script:pickModel = $model; $script:pickModels = @()
    $d = New-Dialog $heading 452
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $about; $l.UseMnemonic = $false; $l.AutoEllipsis = $true; $l.ForeColor = $Theme.Muted; $l.SetBounds(12, 12, 436, 22)
    $d.Controls.Add($l)
    $script:pickButtons = @()
    $x = 12
    foreach ($id in $Agents.Keys) {
        $b = New-Button $Agents[$id].Name $x 42 104 50 $d { $script:pickAgent = [string]$this.Tag; $script:pickModel = ''; & $script:pickShow }
        $b.Tag = $id; $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0; $b.Cursor = 'Hand'; $b.AccessibleDescription = 'agent'
        $b.Add_Paint({ param($s, $e)
            $g = $e.Graphics; $g.SmoothingMode = 'AntiAlias'; $g.Clear($Theme.Back)
            $on = $s.Tag -eq $script:pickAgent; $c = $Agents[[string]$s.Tag].Color
            Fill-Rounded $g $(if ($on) { $Theme.Hover } else { $Theme.Card }) (New-Object System.Drawing.RectangleF(1, 1, ($s.Width - 3), ($s.Height - 3))) 8 $(if ($on) { $c } else { $Theme.Line })
            $dot = New-Object System.Drawing.SolidBrush($c); $g.FillEllipse($dot, 12, ($s.Height / 2 - 4), 8, 8); $dot.Dispose()
            [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Text, $s.Font, (New-Object System.Drawing.Rectangle(26, 0, ($s.Width - 28), $s.Height)), $(if ($on) { $Theme.Text } else { $Theme.Muted }), $rowLeft)
        })
        $script:pickButtons += $b; $x += 111
    }
    $list = New-Object System.Windows.Forms.ListBox
    $list.SetBounds(12, 104, 436, 232); $list.DrawMode = 'OwnerDrawFixed'; $list.ItemHeight = 29; $list.IntegralHeight = $false
    $list.Add_DrawItem({ param($s, $e)
        if ($e.Index -lt 0) { return }
        Draw-Row $e.Graphics $e.Bounds (($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0)
        $m = $script:pickModels[$e.Index]
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $m.Text, $e.Font, (New-Object System.Drawing.Rectangle(($e.Bounds.X + 12), $e.Bounds.Y, ($e.Bounds.Width - 180), $e.Bounds.Height)), $Theme.Text, $rowLeft)
        $note = if ($m.Id) { $m.Id } else { "as set in $($Agents[$script:pickAgent].Name)" }
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $note, $fontSmall, (New-Object System.Drawing.Rectangle(($e.Bounds.Right - 190), $e.Bounds.Y, 180, $e.Bounds.Height)), $Theme.Faint, $rowRight)
    })
    $list.Add_SelectedIndexChanged({ if ($list.SelectedIndex -ge 0) { $script:pickModel = $script:pickModels[$list.SelectedIndex].Id } })
    $list.Add_DoubleClick({ if ($d.AcceptButton.Enabled) { $d.DialogResult = 'OK' } })
    $d.Controls.Add($list)
    $brief = New-Object System.Windows.Forms.CheckBox
    $brief.Text = if ($handoff) { 'Gets the record of the old chat (about 2,000 tokens)' } else { 'Start with a briefing from the memory (about 300 tokens)' }
    $brief.Checked = $true; $brief.Enabled = -not $handoff; $brief.SetBounds(14, 344, 434, 24); $brief.Font = New-UiFont 9.5
    $d.Controls.Add($brief)
    $hint = New-Object System.Windows.Forms.Label
    $hint.SetBounds(12, 372, 436, 30); $hint.ForeColor = $Theme.Bad; $hint.Font = $fontSmall; $hint.UseMnemonic = $false
    $d.Controls.Add($hint)
    Add-OkCancel $d
    $d.AcceptButton.Text = 'Start'
    $script:pickShow = {
        $script:pickModels = @(Get-AgentModels $script:pickAgent)
        $want = $script:pickModel
        $list.BeginUpdate(); $list.Items.Clear(); foreach ($m in $script:pickModels) { [void]$list.Items.Add($m.Text) }; $list.EndUpdate()
        $i = 0; for ($k = 0; $k -lt $script:pickModels.Count; $k++) { if ($script:pickModels[$k].Id -eq $want) { $i = $k } }
        if ($list.Items.Count) { $list.SelectedIndex = $i }
        $problem = Get-AgentProblem $script:pickAgent
        $hint.Text = $problem; $d.AcceptButton.Enabled = -not $problem
        foreach ($b in $script:pickButtons) { $b.Invalidate() }
    }
    & $script:pickShow
    if ($SnapshotFile) { Save-Picture $d $SnapshotFile; return $null }
    $d.ActiveControl = $list
    $r = $d.ShowDialog($form)
    $answer = if ($r -eq 'OK') { @{ agent = $script:pickAgent; model = $script:pickModel; brief = $brief.Checked } } else { $null }
    $d.Dispose()
    $answer
}

# Draws a window into a picture without showing it (tests).
function Save-Picture($d, [string]$file) {
    $d.StartPosition = 'Manual'; $d.Location = New-Object System.Drawing.Point(-3000, -3000)
    $d.Show(); [System.Windows.Forms.Application]::DoEvents()
    $bmp = New-Object System.Drawing.Bitmap($d.Width, $d.Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $ok = [CpNative]::Picture($d.Handle, $g); $g.Dispose()
    if ($ok) { $bmp.Save($file) } else { Write-Warning "Windows gave no picture of '$($d.Text)'." }
    $bmp.Dispose(); $d.Close(); $d.Dispose()
}

function Format-ChatTime([string]$iso) {
    try { $t = ([datetime]$iso).ToLocalTime() } catch { return '' }
    $days = ((Get-Date).Date - $t.Date).Days
    if ($days -eq 0) { "today $($t.ToString('HH:mm'))" } elseif ($days -eq 1) { "yesterday $($t.ToString('HH:mm'))" } elseif ($days -lt 300) { $t.ToString('ddd d MMM, HH:mm') } else { $t.ToString('d MMM yyyy') }
}

# The chats of all AIs: of one project, or of everything ($project = ''). What was chosen comes back as
# @{ chat; how = 'continue' | 'other' }, or $null.
function Show-Chats([string]$project, [string]$SnapshotFile = '', [string]$SnapshotSearch = '') {
    if (-not (Test-Brain)) { [void](Show-Message "The list of old chats needs Node on this computer.`nSettings > Set up this computer installs it." 'OK' 'Warning'); return $null }
    $form.Cursor = 'WaitCursor'
    try { [void](Invoke-Brain @('index')) } finally { $form.Cursor = 'Default' }
    $script:chatRows = @(); $script:chatHow = ''
    $d = New-Dialog $(if ($project) { "Old sessions: $project" } else { 'Search all chats' }) 600
    $d.ClientSize = New-Object System.Drawing.Size(760, 600)
    $find = New-Object System.Windows.Forms.TextBox
    $find.SetBounds(12, 14, 560, 28); $find.Font = New-UiFont 11; $find.Text = $SnapshotSearch
    $everywhere = New-Object System.Windows.Forms.CheckBox
    $everywhere.Text = 'All projects'; $everywhere.SetBounds(590, 14, 160, 28); $everywhere.Checked = -not $project; $everywhere.Enabled = [bool]$project
    $count = New-Object System.Windows.Forms.Label
    $count.SetBounds(12, 46, 736, 20); $count.ForeColor = $Theme.Faint; $count.Font = $fontSmall
    $list = New-Object System.Windows.Forms.ListBox
    $list.SetBounds(12, 68, 736, 370); $list.DrawMode = 'OwnerDrawFixed'; $list.ItemHeight = 46; $list.IntegralHeight = $false
    $list.Add_DrawItem({ param($s, $e)
        if ($e.Index -lt 0) { return }
        $g = $e.Graphics; $b = $e.Bounds; $c = $script:chatRows[$e.Index]
        Draw-Row $g $b (($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0)
        $a = $Agents[[string]$c.agent]; if (-not $a) { $a = $Agents['claude'] }
        $dot = New-Object System.Drawing.SolidBrush($a.Color); $g.FillEllipse($dot, ($b.X + 12), ($b.Y + 11), 9, 9); $dot.Dispose()
        [System.Windows.Forms.TextRenderer]::DrawText($g, [string]$c.title, $fontProject, (New-Object System.Drawing.Rectangle(($b.X + 28), ($b.Y + 3), ($b.Width - 180), 24)), $Theme.Text, $rowLeft)
        [System.Windows.Forms.TextRenderer]::DrawText($g, (Format-ChatTime $c.ended), $fontSmall, (New-Object System.Drawing.Rectangle(($b.Right - 160), ($b.Y + 3), 148, 24)), $Theme.Muted, $rowRight)
        $w = [System.Windows.Forms.TextRenderer]::MeasureText($a.Name, $fontSmall).Width
        [System.Windows.Forms.TextRenderer]::DrawText($g, $a.Name, $fontSmall, (New-Object System.Drawing.Rectangle(($b.X + 28), ($b.Y + 23), ($w + 4), 18)), $a.Color, $rowLeft)
        $more = @($(if ($c.model) { [string]$c.model }), $(if ($c.project) { [string]$c.project } else { 'no project' }), "$($c.turns) messages", $(if (-not $c.here) { 'from another computer' })) | Where-Object { $_ }
        [System.Windows.Forms.TextRenderer]::DrawText($g, ($more -join $sepText), $fontSmall, (New-Object System.Drawing.Rectangle(($b.X + 34 + $w), ($b.Y + 23), ($b.Width - $w - 50), 18)), $Theme.Faint, $rowLeft)
    })
    $about = New-Object System.Windows.Forms.Label
    $about.SetBounds(12, 446, 736, 92); $about.UseMnemonic = $false; $about.ForeColor = $Theme.Muted; $about.Font = New-UiFont 9
    $d.Controls.AddRange(@($find, $everywhere, $count, $list, $about))
    $go = New-Button 'Continue' 12 552 150 36 $d { $script:chatHow = 'continue'; $d.DialogResult = 'OK' }
    $other = New-Button 'Continue with another AI...' 170 552 216 36 $d { $script:chatHow = 'other'; $d.DialogResult = 'OK' }
    $file = New-Button 'File under a project...' 394 552 190 36 $d { Show-FileMenu $file }
    $close = New-Button 'Close' 648 552 100 36 $d $null
    $close.DialogResult = 'Cancel'; $d.CancelButton = $close; $d.AcceptButton = $go
    $script:chatLoad = {
        $a = @('chats'); if ($find.Text.Trim()) { $a += ($find.Text.Trim() -replace '^-+', '') }
        if ($project -and -not $everywhere.Checked) { $a += @('--project', $project) }
        $rows = Read-Brain $a
        $script:chatRows = @($rows | Where-Object { $_ })
        $list.BeginUpdate(); $list.Items.Clear(); foreach ($c in $script:chatRows) { [void]$list.Items.Add([string]$c.title) }; $list.EndUpdate()
        $count.Text = "$($script:chatRows.Count) chat$(if ($script:chatRows.Count -ne 1) { 's' })" + $(if ($find.Text.Trim()) { " with `"$($find.Text.Trim())`"" } else { ', newest first' }) + $sepText + 'type to search what was said in them'
        if ($list.Items.Count) { $list.SelectedIndex = 0 } else { & $script:chatShow }
    }
    $script:chatShow = {
        $c = if ($list.SelectedIndex -ge 0) { $script:chatRows[$list.SelectedIndex] }
        $about.Text = if ($c) { "You asked: $($c.first)`n`nLast answer: $($c.last)" } else { '' }
        foreach ($b in $go, $other, $file) { $b.Enabled = [bool]$c }
    }
    $list.Add_SelectedIndexChanged({ & $script:chatShow })
    $list.Add_DoubleClick({ if ($list.SelectedIndex -ge 0) { $script:chatHow = 'continue'; $d.DialogResult = 'OK' } })
    $wait = New-Object System.Windows.Forms.Timer; $wait.Interval = 350
    $wait.Add_Tick({ $wait.Stop(); & $script:chatLoad })
    $find.Add_TextChanged({ $wait.Stop(); $wait.Start() })
    $find.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Down' -and $list.Items.Count) { $e.SuppressKeyPress = $true; $list.Focus() } })
    $everywhere.Add_CheckedChanged({ & $script:chatLoad })
    & $script:chatLoad
    if ($SnapshotFile) { Save-Picture $d $SnapshotFile; return $null }
    $d.ActiveControl = if ($project) { $list } else { $find }
    $r = $d.ShowDialog($form)
    $wait.Stop(); $wait.Dispose()
    $answer = if ($r -eq 'OK' -and $list.SelectedIndex -ge 0) { @{ chat = $script:chatRows[$list.SelectedIndex]; how = $script:chatHow } } else { $null }
    $d.Dispose()
    $answer
}

# A chat that was started in the wrong folder can be filed under a project: app\chat-topics.json (synced) says so, and
# the memory, the lists and the sync follow it. The chat itself does not move.
function Show-FileMenu($button) {
    $m = New-Object System.Windows.Forms.ContextMenuStrip
    $m.Renderer = $MenuRenderer
    foreach ($n in Get-AllProjectNodes) {
        $i = New-Object System.Windows.Forms.ToolStripMenuItem([string]$n.Text); $i.Tag = [string]$n.Tag.path
        $i.Add_Click({ Set-ChatProject ([string]$script:chatRows[$list.SelectedIndex].id) ([string]$this.Tag); & $script:chatLoad })
        [void]$m.Items.Add($i)
    }
    $m.Show($button, (New-Object System.Drawing.Point(0, $button.Height)))
}
function Set-ChatProject([string]$id, [string]$path) {
    $f = Join-Path $AppRoot 'chat-topics.json'
    $map = @{}
    try { (Get-Content -LiteralPath $f -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $map[$_.Name] = [string]$_.Value } } catch { }
    $map[$id] = $path
    # one line per chat, each with its comma, sorted: lines from two computers merge (union in .gitattributes)
    $map.Remove('_')
    $lines = @($map.Keys | Sort-Object | ForEach-Object { '  ' + (ConvertTo-Json $_) + ': ' + (ConvertTo-Json $map[$_]) + ',' })
    [IO.File]::WriteAllText($f, "{`r`n" + ($lines -join "`r`n") + "`r`n  `"_`": `"end`"`r`n}`r`n")
    $form.Cursor = 'WaitCursor'
    try { [void](Invoke-Brain @('index')) } finally { $form.Cursor = 'Default' }
}
