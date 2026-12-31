# The launcher tells when a chat is done or needs the user, and marks it until it was looked at. It works from the list
# of running sessions (Get-RunningSessions in Common.ps1), so nothing has to be set up in the AIs. agy does not say when it is done.
# Dot-sourced by Page.ps1. Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
$UnreadFile = Join-Path $KeyDir 'unread.json'
$NotesDir = Join-Path $KeyDir 'notes'                      # Send-Note: what a session in a terminal has to say
$script:unread = [ordered]@{}                              # chat id -> what the page shows of it
$script:watched = @{}                                      # chat id -> how it was at the last look
$script:noticeFor = ''; $script:trayIcons = $null

function Read-Unread { try { foreach ($u in @([IO.File]::ReadAllText($UnreadFile) | ConvertFrom-Json)) { if ($u -and $u.id) { $script:unread[[string]$u.id] = @{ id = [string]$u.id; agent = [string]$u.agent; project = [string]$u.project; name = [string]$u.name; what = [string]$u.what; text = [string]$u.text; at = [long]$u.at } } } } catch { } }
function Save-Unread {
    if (-not $quietRun) { try { [void][IO.Directory]::CreateDirectory($KeyDir); [IO.File]::WriteAllText($UnreadFile, (ConvertTo-Json -InputObject @($script:unread.Values) -Depth 4)) } catch { } }
    Update-TrayIcon; if ($glass.Visible) { Send-Page @{ type = 'unread'; unread = @($script:unread.Values) } }
}
function Set-ChatRead([string]$id) { if ($script:unread.Contains($id)) { $script:unread.Remove($id); Save-Unread } }

# The last thing the AI said, in short: from the end of the file of the chat.
function Get-LastWords($s) {
    try {
        if ($s.agent -eq 'codex') {
            $m = [regex]::Matches((Read-Piece $s.file 300000), '"last_agent_message":("(?:[^"\\]|\\.)*")'); if ($m.Count) { $t = ConvertFrom-Json "[$($m[$m.Count - 1].Groups[1].Value)]" | Select-Object -First 1 }
        } else {
            $f = Join-Path (Get-DataDir $s.dir) "$($s.id).jsonl"; $lines = (Read-Piece $f 400000) -split "`n"
            for ($i = $lines.Count - 1; $i -ge 0 -and -not $t; $i--) {
                if ($lines[$i] -notlike '{*' -or $lines[$i] -notlike '*"type":"assistant"*' -or $lines[$i] -like '*"isSidechain":true*') { continue }
                try { $j = ConvertFrom-Json $lines[$i]; $t = (@($j.message.content | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join ' ').Trim() } catch { }
            }
        }
    } catch { }
    $t = ([string]$t -replace '```[\s\S]*?```', ' ' -replace '[*_`#>|]+', '' -replace '\[([^\]]+)\]\([^)]+\)', '$1' -replace '\s+', ' ').Trim()
    if ($t.Length -gt 180) { $t = $t.Substring(0, 180) -replace '\s+\S*$', ''; $t += '...' }
    $t
}
# Is the user looking at this session: its tab is in front, and somebody is there.
function Test-Looking($s, [int]$seconds = 45) {
    if (-not $s.name) { return $false }
    [Desk]::IdleSeconds() -lt $seconds -and (Get-TabName ([Desk]::LookedAt())) -eq (Get-TabName $s.name)
}
function Get-TabName([string]$t) { ($t -replace '^[^\p{L}\p{N}]+', '').Trim() }

# Looks at the sessions as they are now ($now: from Update-Running, with 'path' of the project).
function Update-Watch($now) {
    $changed = $false; $ids = @{}
    foreach ($s in $now) {
        if (-not $s.id) { continue }
        $ids[$s.id] = $true; $was = $script:watched[$s.id]; $u = $script:unread[$s.id]
        # A turn counts as done at the second look: between two questions in a row a session is idle for a moment.
        $done = $was -and $s.status -eq 'idle' -and $was.status -eq 'idle' -and $was.fresh
        $script:watched[$s.id] = @{ status = $s.status; fresh = [bool]($was -and $was.status -ne 'idle' -and $s.status -eq 'idle') }
        if ($done -or ($s.status -eq 'waiting' -and $was -and $was.status -ne 'waiting')) {
            if (-not (Test-Looking $s)) {
                $what = if ($done) { 'done' } else { 'asks' }
                $text = if ($done) { Get-LastWords $s } else { 'It asks for a permission.' }
                $script:unread[$s.id] = @{ id = $s.id; agent = $s.agent; project = $s.project; name = $s.name; what = $what; text = $text; at = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
                $changed = $true; Show-Notice $script:unread[$s.id]
            }
        } elseif ($u -and ($s.status -eq 'busy' -or $s.prompted -gt $u.at -or (Test-Looking $s 10))) { $script:unread.Remove($s.id); $changed = $true }
    }
    foreach ($id in @($script:watched.Keys)) { if (-not $ids[$id]) { $script:watched.Remove($id); if ($script:unread.Contains($id)) { $script:unread.Remove($id); $changed = $true } } }   # the user has ended it
    if ($changed) { Save-Unread }
    Read-Notes
}
# What sessions in a terminal left to say (the change to another plan).
function Read-Notes {
    foreach ($f in @(Get-ChildItem -LiteralPath $NotesDir -Filter *.json -File -ErrorAction SilentlyContinue)) {
        try { $n = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json; if ($f.LastWriteTime -gt (Get-Date).AddMinutes(-10)) { Show-Balloon ([string]$n.title) ([string]$n.text) ''; if ($glass.Visible) { Send-Page @{ type = 'toast'; text = [string]$n.text } } } } catch { }
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
    }
}
function Show-Balloon([string]$title, [string]$text, [string]$id) {
    if ($settings.notify -eq 'off' -or -not $glass.Tray) { return }
    $script:noticeFor = $id
    try { $glass.Tray.ShowBalloonTip(8000, $title, $(if ($text) { $text } else { ' ' }), 'None') } catch { }
}
function Show-Notice($u) {
    if ($settings.notify -eq 'off') { return }
    $p = Get-AllProjects | Where-Object { [string]$_.path -eq $u.project } | Select-Object -First 1
    $title = "$($Agents[$u.agent].Name) $(if ($u.what -eq 'done') { 'is done' } else { 'needs you' }): $($p.name)"
    if (-not $glass.ContainsFocus) { Show-Balloon $title "$(if ($u.name) { "$($u.name)`n" })$($u.text)" $u.id }
    if ($settings.notify -eq 'aloud') { Start-Speech "$title. $(if ($u.what -eq 'done') { ($u.text -split '(?<=[.!?])\s')[0] })" '' }
}

# ---------- the terminal tab of a session ----------
# Windows Terminal names a tab after what runs in it; Claude Code writes the name of the chat there. Gives $false when no tab has that name.
function Show-SessionTab($s) {
    $want = Get-TabName $s.name
    if (-not $want) { $p = Get-AllProjects | Where-Object { [string]$_.path -eq $s.project } | Select-Object -First 1; $want = "$(@{ claude = 'Claude'; codex = 'Codex'; agy = 'agy'; deepseek = 'DeepSeek' }[$s.agent]) - $($p.name)" }
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    $isTab = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ControlTypeProperty, [Windows.Automation.ControlType]::TabItem)
    foreach ($h in [Desk]::Terminals()) {
        try {
            foreach ($t in [Windows.Automation.AutomationElement]::FromHandle($h).FindAll('Descendants', $isTab)) {
                if ((Get-TabName $t.Current.Name) -ne $want) { continue }
                $t.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select(); [Desk]::BringUp($h); return $true
            }
        } catch { }
    }
    $false
}
# From a notice, the page or Auto: the session comes to the front and counts as read.
function Open-Running([string]$id) {
    $s = $script:running | Where-Object { $_.id -eq $id } | Select-Object -First 1
    if ($s -and (Show-SessionTab $s)) { Set-ChatRead $id; return }
    Set-ChatRead $id
    if ($s) { Select-Node $s.project; if (-not $glass.Visible) { $glass.Up() }; Send-State; Send-Page @{ type = 'toast'; text = 'Its terminal tab was not found. It may run in another window or in the Claude app.' } }
}

# ---------- the icon in the tray ----------
function Update-TrayIcon {
    if (-not $glass.Tray) { return }
    if (-not $script:trayIcons) {
        $b = (New-Object System.Drawing.Icon($glass.Icon, 32, 32)).ToBitmap(); $g = [System.Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'
        $edge = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 12, 10, 34)); $dot = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 255, 120, 205))
        $g.FillEllipse($edge, 15, 0, 17, 17); $g.FillEllipse($dot, 17, 2, 13, 13); $g.Dispose()
        $script:trayIcons = @{ plain = $glass.Tray.Icon; dot = [System.Drawing.Icon]::FromHandle($b.GetHicon()) }
    }
    $n = $script:unread.Count
    $glass.Tray.Icon = if ($n) { $script:trayIcons.dot } else { $script:trayIcons.plain }
    $glass.Tray.Text = if ($n) { "$AppName`: $n chat$(if ($n -gt 1) { 's' }) not read" } else { $AppName }
}
