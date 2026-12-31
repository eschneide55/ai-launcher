# The glass window of the AI Launcher, second half: what its page (ui\ui.js) gets and asks. It takes the place of the plain window's
# functions of the same name (Classic.ps1, Sessions.ps1); what the launcher does with projects, chats and sessions stays in
# Claude-Launcher.ps1. Dot-sourced after all of these. Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
$form = $glass                                             # the launcher's functions set its cursor and open dialogs on it
$tree = New-Object System.Windows.Forms.TreeView           # only holds the list; the page shows it
$btnSync = New-Object System.Windows.Forms.Button
$plainFont = $null
$script:hiddenCats = @()
$DefaultHotkey = 'Ctrl+Alt+L'
$startedAt = [DateTime]::UtcNow
$script:homeJson = @{ chats = '[]'; cards = '{}' }         # as the memory gave it: passed on without taking it apart
$script:chatByRef = @{}
$script:syncLine = @{ type = 'sync'; text = 'Not synced yet'; ok = $false; bad = $false; run = $false }
$script:backgroundOn = $settings.syncTask -ne 'off'
. (Join-Path $PSScriptRoot 'Helpers.ps1')                  # programs in the background: ask several, usage, dropped files
. (Join-Path $PSScriptRoot 'Watch.ps1')                    # tells when a chat is done
. (Join-Path $PSScriptRoot 'Auto.ps1')                     # says and does what the user asks for
. (Join-Path $PSScriptRoot 'Know.ps1')                     # the web of all notes, and the skills

function Send-Page($message) { if ($glass.Ready) { $glass.Post((ConvertTo-Json -InputObject $message -Compress -Depth 8)) } }

# ---------- the dialogs, asked on the page ----------
$script:asked = 0; $script:askSkills = @()
function Ask-Page($question) {
    if (-not $glass.Ready) { return $null }
    if (-not $glass.Visible) { $glass.Up() }
    $script:asked++; $script:reply = $null
    $question.type = 'ask'; $question.id = $script:asked
    [void]$glass.Ask((ConvertTo-Json -InputObject $question -Compress -Depth 8))
    $script:reply
}
function Show-Message([string]$text, [string]$buttons = 'OK', [string]$icon = 'Information') {
    $r = Ask-Page @{ kind = 'message'; text = $text; buttons = $buttons; icon = $icon }
    if ($r) { [string]$r } elseif ($buttons -eq 'YesNo') { 'No' } else { 'OK' }
}
function Read-Text([string]$title, [string]$caption, [string]$value, [switch]$Secret) { Ask-Page @{ kind = 'text'; title = $title; caption = $caption.TrimEnd(':'); value = $value; secret = [bool]$Secret } }
# The AIs with their models, as the page offers them.
function Get-AgentList { Use-Once { Read-AgentList } }
function Read-AgentList {
    $models = { param($ai, $n) @(foreach ($m in @(Get-AgentModels $ai $n)) { @{ id = [string]$m.Id; text = [string]$m.Text } }) }
    foreach ($id in $Agents.Keys) {
        $a = @{ id = $id; name = $Agents[$id].Name; problem = [string](Get-AgentProblem $id); models = @(& $models $id 0); modelsOf = @{} }
        if ($id -eq 'codex') { foreach ($n in @(Get-AccountNumbers 'codex')) { if ($n -gt 1) { $a.modelsOf["$n"] = @(& $models 'codex' $n) } } }   # another plan, other models
        $a
    }
}
# $account: the one offered first (0: the one in use). $keep: this is about an old chat of that AI; with it the chat itself goes on, any other AI gets its record.
function Select-Agent([string]$heading, [string]$about, [string]$agent, [string]$model, [bool]$handoff, [int]$account = 0, [string]$keep = '') {
    if (-not $Agents.Contains($agent)) { $agent = 'claude' }
    $list = @(Get-AgentList); $skills = @($script:askSkills | Where-Object { $_ } | Select-Object -Unique); $script:askSkills = @()
    Send-Accounts
    $r = Ask-Page @{ kind = 'agent'; heading = $heading; about = $about; agent = $agent; model = $model; handoff = $handoff; account = $account; keep = $keep; skills = $skills; agents = $list }
    if ($r) { @{ agent = [string]$r.agent; model = [string]$r.model; brief = [bool]$r.brief; account = [int]$r.account; skills = @($r.skills | Where-Object { $_ } | ForEach-Object { [string]$_ }) } }
}
function Add-Project {
    $node = $tree.SelectedNode
    if (-not $node) { [void](Show-Message 'Create or select a category first.'); return }
    $category = if ($node.Level -eq 0) { $node } else { $node.Parent }
    $r = Ask-Page @{ kind = 'project'; category = $category.Text; root = $ProjectRoot }
    if ($r) { New-Project $category ([string]$r.name) ([string]$r.dir) ([string]$r.purpose) ([string]$r.repo) }
}

# ---------- what the page shows ----------
function Get-NodeId($node) { if ($node) { if ($node.Level -eq 0) { "#$($node.Index)" } else { [string]$node.Tag.path } } else { '' } }
function Select-Node([string]$id) {
    if ($id -match '^#(\d+)$') { if ([int]$Matches[1] -lt $tree.Nodes.Count) { $tree.SelectedNode = $tree.Nodes[[int]$Matches[1]] } }
    else { $n = Get-AllProjectNodes | Where-Object { $_.Tag.path -eq $id } | Select-Object -First 1; if ($n) { $tree.SelectedNode = $n } }
}
function Get-ProjectFacts($p) {
    $dir = Expand-ProjectPath $p.path; $owner = Get-RepoProject $dir
    if (-not (Test-Path -LiteralPath $dir)) { if ($owner) { 'Not on this computer yet (downloads on first use)' } else { 'Folder not found on this computer' } }
    if ($owner) { "GitHub: $($owner.repo)" }
    if ($p.syncHistory -eq $false) { if ($p.shareText) { 'only the text of its chats syncs' } else { 'chats stay on this computer' } }
}
function Get-Options { @{ hotkey = $script:hotkey; tray = $settings.tray -ne 'off'; calm = $settings.calm -eq 'on'; clear = $settings.clear -ne 'off'; glass = [string]$glass.Look; notify = $settings.notify -ne 'off'; aloud = $settings.notify -eq 'aloud'; autoKey = $script:autoKey; speak = $settings.speak -ne 'off'; hears = [bool](Get-EarsConfig); asked = [string]$settings.asked; autostart = (Test-Path -LiteralPath $AutostartFile); background = [bool]$script:backgroundOn } }
function Send-State { Use-Once { Send-WholeState } }
function Send-WholeState {
    if (-not $glass.Ready) { return }
    $cats = @(foreach ($c in $tree.Nodes) { @{ name = [string]$c.Text; projects = @(foreach ($n in $c.Nodes) { $p = $n.Tag; @{ name = [string]$n.Text; path = [string]$p.path; github = [bool](Get-RepoProject (Expand-ProjectPath $p.path)); sync = $p.syncHistory -ne $false; share = [bool]$p.shareText; facts = @(Get-ProjectFacts $p); start = (Get-PageStart $n) } }) } })
    $rest = ConvertTo-Json -Compress -Depth 8 -InputObject @{ type = 'state'; categories = $cats; selected = (Get-NodeId $tree.SelectedNode); openIn = (Get-OpenIn); running = @($script:running); unread = @($script:unread.Values); options = (Get-Options); noBrain = -not (Test-Brain); accounts = (Get-AccountViews) }
    $glass.Post($rest.Substring(0, $rest.Length - 1) + ',"chats":' + $script:homeJson.chats + ',"cards":' + $script:homeJson.cards + '}')
}
function Update-Buttons { Send-State }
# What a click on New session starts, for its button.
function Get-PageStart($node) { $s = Get-Start $node; @{ agent = $s.agent; model = $s.model; account = $(if (@(Get-AccountNumbers $s.agent).Count -gt 1) { Get-AccountName $s.agent (Get-AccountNow $s.agent $s.model ([int]$s.account)) } else { '' }) } }

# ---------- accounts and plans (Accounts.ps1) ----------
$script:accountProc = $null; $script:accountsSeen = ''; $script:accountsAsked = [DateTime]::MinValue
function Get-AccountViews { Use-Once { Read-AccountViews } }
function Read-AccountViews { $v = @{ at = [long](Read-Accounts).at; reading = [bool]$script:accountProc }; foreach ($ai in $AccountAIs) { $v[$ai] = Get-AccountView $ai }; $v }
function Send-Accounts([string]$open = '') { Send-Page @{ type = 'accounts'; accounts = (Get-AccountViews); open = $open; nr = [int]$script:accountNr } }
# Asks how full they are: when the window comes up and every five minutes while it is looked at; a sign-in window writes the same file.
function Update-Accounts([int]$olderThan = 300, [switch]$Force) {
    if ($script:accountProc) { if (-not $script:accountProc.HasExited) { return }; $script:accountProc.Dispose(); $script:accountProc = $null; Send-Accounts }
    $f = Get-Item -LiteralPath $AccountsFile -ErrorAction SilentlyContinue; $stamp = if ($f) { "$($f.LastWriteTimeUtc.Ticks)" } else { '' }
    if ($stamp -ne $script:accountsSeen) { $script:accountsSeen = $stamp; Send-Accounts }
    if ($quietRun) { return }
    $age = if ($f) { ([DateTime]::UtcNow - $f.LastWriteTimeUtc).TotalSeconds } else { 1e9 }
    if ($Force -or ($age -gt $olderThan -and ((Get-Date) - $script:accountsAsked).TotalSeconds -gt 60)) { $script:accountsAsked = Get-Date; $script:accountProc = Start-AccountRead; if ($script:accountProc) { Send-Accounts } }
}
function Read-DeepSeekKey([int]$n) {
    $key = Read-Text 'DeepSeek key' 'Key from platform.deepseek.com (sealed for this Windows user)' '' -Secret
    if (-not $key) { return }
    if (-not $n) { $all = @(Get-AccountNumbers 'deepseek'); $n = 1; while ($n -in $all) { $n++ } }
    Set-SealedKey (Get-KeyName $n) $key
}
# One click under Accounts. what: use, auto, name, add, signin, remove, computer, refresh
function Set-PageAccount($m) {
    $ai = [string]$m.ai; $n = [int]$m.n; $script:accountNr = [int]$m.nr; if ($ai -notin $AccountAIs) { Send-Accounts; return }
    $c = Get-AccountChoice $ai; $open = ''
    if ([string]$m.what -in 'use', 'name', 'signin', 'remove', 'computer' -and $n -notin @(Get-AccountNumbers $ai)) { Send-Accounts; return }
    switch ([string]$m.what) {
        'use' { $c.use = $n; Save-Local }
        'auto' { $c.auto = [bool]$m.value; Save-Local }
        'name' {
            $t = ([string]$m.value).Trim()
            if (-not $t) { $c.names.Remove("$n"); Save-Local } elseif ($t -match $AccountNamePattern) { $c.names["$n"] = $t; Save-Local } else { Send-Page @{ type = 'toast'; text = 'A name has at most 24 letters, digits and spaces, and no @.' } }
        }
        { $_ -in 'add', 'signin' } {
            if ($ai -eq 'deepseek') { Read-DeepSeekKey $(if ($_ -eq 'signin') { $n } else { 0 }); $open = $ai; Update-Accounts -Force }
            else { Start-AccountWindow $ai $(if ($_ -eq 'signin') { $n } else { 0 }); Send-Page @{ type = 'toast'; text = 'Sign in in the window that opens. The account shows up here when it says that it worked.' } }
        }
        'remove' { Remove-Account $ai $n; Save-Local; Update-Accounts -Force }
        'computer' {
            $busy = @(Get-RunningSessions | Where-Object { $_.agent -eq 'claude' }).Count
            $say = if ($busy) { "$busy Claude session$(if ($busy -gt 1) { 's are' } else { ' is' }) open on this computer. Those that run on its own sign-in change with it." } else { 'It then counts in every terminal, and for the company when it works on this computer.' }
            if ((Show-Message "Sign this computer in as $(Get-AccountName $ai $n)?`n`n$say Sessions from the launcher take the account chosen there anyway." 'YesNo' 'Question') -eq 'Yes') { Set-ComputerAccount $n; Update-Accounts -Force }
            $open = $ai
        }
        'refresh' { Update-Accounts -Force }
    }
    Send-Accounts $open
}
function Update-LastUsed { }
function Show-OpenIn { }
function Set-OpenIn([string]$where) { if ($where -in 'browser', 'desktop', 'terminal') { $settings.app = $where; Save-Local } }
function Show-Launch { Send-Page @{ type = 'launch' } }
function Set-SyncStatus([string]$text, [bool]$bad, [string]$details) {
    $script:syncDetails = $details
    $script:syncLine = @{ type = 'sync'; text = $text; bad = $bad; run = $text -like 'Syncing*'; ok = $text -like 'Synced*' }
    Send-Page $script:syncLine
}

# The chats and the open items of every project come from the memory in the background, so that nothing waits for them.
$script:homeProc = $null; $script:homeAgain = $false
function Update-ChatCache([switch]$Force) {
    if (-not (Test-Brain)) { return }
    if ($script:homeProc) { if ($Force) { $script:homeAgain = $true }; return }
    if (-not $Force -and ((Get-Date) - $script:chatCacheAt).TotalSeconds -lt 20) { return }
    $psi = New-Object System.Diagnostics.ProcessStartInfo $NodeExe
    $psi.Arguments = "`"$BrainFile`" home --json"; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    try { $script:homeProc = [System.Diagnostics.Process]::Start($psi) } catch { return }
    $script:homeText = $script:homeProc.StandardOutput.ReadToEndAsync()
    $homeWatch.Start()
}
function Receive-Home([string]$text) {
    $i = $text.IndexOf("`n"); if ($i -lt 0) { return }     # two lines: the chats, the cards
    $chats = $text.Substring(0, $i).Trim(); $cards = $text.Substring($i + 1).Trim()
    try { $rows = ConvertFrom-Json $chats; [void](ConvertFrom-Json $cards) } catch { return }
    $script:homeJson = @{ chats = $chats; cards = $cards }; $script:chatCacheAt = Get-Date
    $new = @{}; foreach ($c in $rows) { $script:chatByRef[[string]$c.ref] = $c; if ($c.project -and -not $new.ContainsKey([string]$c.project)) { $new[[string]$c.project] = $c } }
    $script:chatCache = $new
    Send-State
}
$homeWatch = New-Object System.Windows.Forms.Timer
$homeWatch.Interval = 60
$homeWatch.Add_Tick({
    if (-not $script:homeText.IsCompleted) { return }
    $homeWatch.Stop(); $t = if ($script:homeText.IsFaulted) { '' } else { $script:homeText.Result }
    $script:homeProc.Dispose(); $script:homeProc = $null
    Receive-Home $t
    if ($script:homeAgain) { $script:homeAgain = $false; Update-ChatCache -Force }
})
function Start-Indexing { Update-ChatCache -Force }         # after a sync: 'home' brings the index up to date first

# ---------- which AIs are at work (Get-RunningSessions in Common.ps1) ----------
$script:running = @(); $script:runningKey = ''
function Update-Running {
    $dirs = @(foreach ($p in Get-AllProjects) { @{ path = [string]$p.path; dir = (Expand-ProjectPath $p.path) } })
    $now = @(foreach ($r in @(Get-RunningSessions)) {
        $own = $dirs | Where-Object { Test-InsidePath $r.dir $_.dir } | Sort-Object { $_.dir.Length } -Descending | Select-Object -First 1
        if ($own) { @{ agent = $r.agent; project = $own.path; status = $r.status; name = $r.name; id = $r.id; dir = $r.dir; file = $r.file; prompted = $r.prompted } }
    })
    try { Update-Watch $now } catch { $script:pageError = "$($_.Exception.Message)`n$($_.ScriptStackTrace)" }
    $key = ($now | ForEach-Object { "$($_.agent)|$($_.project)|$($_.status)|$($_.name)|$($_.id)" }) -join "`n"
    if ($key -eq $script:runningKey) { return }
    $script:runningKey = $key; $script:running = $now
    if ($glass.Visible) { Send-Page @{ type = 'running'; running = @($now) } }
}
$runWatch = New-Object System.Windows.Forms.Timer
$runWatch.Interval = 2500
# Also while the window is away: a chat that is done is told then above all.
$runWatch.Add_Tick({
    if ($glass.Visible -or $settings.notify -ne 'off') { try { Update-Running } catch { } }
    if ($glass.Visible) { try { Update-Accounts } catch { } }
    Update-Ears
})

$syncWatch = New-Object System.Windows.Forms.Timer
$syncWatch.Interval = 500
$syncWatch.Add_Tick({ if ($script:syncProc.HasExited) { $syncWatch.Stop(); Complete-Sync } })
$syncEvery = New-Object System.Windows.Forms.Timer          # every 15 minutes, as long as the window is open
$syncEvery.Interval = 15 * 60 * 1000
$syncEvery.Add_Tick({ if ($glass.Visible) { Start-Sync } })

# ---------- tray, hotkey, start with Windows ----------
$AutostartFile = Join-Path ([Environment]::GetFolderPath('Startup')) "$AppName.lnk"
$script:hotkey = ''; $script:autoKey = ''
# The second hotkey brings up Auto, listening. When another program has it, there is none; the page then does not name it.
function Set-AutoKey { $want = if ($settings.autoKey -eq 'off') { '' } elseif ($settings.autoKey) { $settings.autoKey } else { $DefaultAutoKey }; $script:autoKey = if ($want -and $glass.SetHotkey($want, 2)) { $want } else { [void]$glass.SetHotkey('', 2); '' } }
function Read-AutoKey {
    $t = Read-Text 'Hotkey for Auto' "Brings up Auto and listens (such as $DefaultAutoKey; empty for none)" $script:autoKey
    if ($null -eq $t) { return }
    $old = $settings.autoKey; $settings.autoKey = if ($t) { [string]$t } else { 'off' }; Set-AutoKey
    if ($t -and -not $script:autoKey) { $settings.autoKey = $old; Set-AutoKey; [void](Show-Message "$t cannot be the hotkey.`n`nAnother program has it, or it is not one. Write it as Ctrl+Alt+J or Win+Shift+J.") }
    Save-Local
}
$glass.Add_Hotkey2({ if ($glass.Asking) { $glass.Up() } else { $glass.Up(); Send-Page @{ type = 'auto'; listen = $true } } })
function Set-LauncherHotkey([bool]$tell) {
    $want = if ($settings.hotkey -eq 'off') { '' } elseif ($settings.hotkey) { $settings.hotkey } else { $DefaultHotkey }
    $script:hotkey = ''
    if (-not $want) { [void]$glass.SetHotkey(''); return }
    if ($glass.SetHotkey($want)) { $script:hotkey = $want; return }
    if ($tell) { [void](Show-Message "$want cannot be the hotkey.`n`nAnother program has it, or it is not one. Write it as Ctrl+Alt+L or Win+Shift+A.") }
}
function Read-Hotkey {
    $old = $settings.hotkey
    $t = Read-Text 'Hotkey for this window' "From any program (such as $DefaultHotkey; empty for none)" $script:hotkey
    if ($null -eq $t) { return }
    $settings.hotkey = if ($t) { [string]$t } else { 'off' }
    Set-LauncherHotkey $true
    if ($t -and -not $script:hotkey) { $settings.hotkey = $old; Set-LauncherHotkey $false }
    Save-Local
}
function Switch-Setting([string]$name, [string]$value) { $settings[$name] = if ($settings[$name] -eq $value) { '' } else { $value }; Save-Local }
function Switch-Autostart {
    if (Test-Path -LiteralPath $AutostartFile) { Remove-Item -LiteralPath $AutostartFile -Force }
    else { New-AppShortcut $AutostartFile 'Claude-Launcher.ps1' '-Tray' }
}
function Add-TrayIcon {
    $t = New-Object System.Windows.Forms.NotifyIcon
    $t.Icon = $glass.Icon; $t.Text = $AppName
    $m = New-Object System.Windows.Forms.ContextMenuStrip
    $m.Renderer = $MenuRenderer
    foreach ($i in @('Open', { $glass.Up() }), @('Auto', { $glass.Up(); Send-Page @{ type = 'auto'; listen = $false } }), @('Sync now', { Start-Sync }), @('Quit', { $glass.Quit() })) {
        $x = New-Object System.Windows.Forms.ToolStripMenuItem($i[0]); $x.Add_Click($i[1]); [void]$m.Items.Add($x)
    }
    $t.ContextMenuStrip = $m
    $t.Add_MouseClick({ param($s, $e) if ($e.Button -eq 'Left') { $glass.Up() } })
    $t.Visible = $true
    $glass.Tray = $t
    $t.Add_BalloonTipClicked({ if ($script:noticeFor) { Open-Running $script:noticeFor } else { $glass.Up() } })
    Read-Unread; Update-TrayIcon
}

# The app came from another computer or was changed here while this window sat in the tray: start it anew, so that it is never an old one.
function Test-NewerApp {
    $f = @(Get-ChildItem -LiteralPath $AppRoot, (Join-Path $AppRoot 'ui') -File | Where-Object { $_.Extension -in '.ps1', '.cs', '.js', '.mjs', '.css', '.html' } | Where-Object { $_.LastWriteTimeUtc -gt $startedAt })
    $f.Count -gt 0
}
function Restart-Launcher([string]$with = '') {
    $script:onlyOne.ReleaseMutex(); $script:onlyOne.Dispose()
    Start-Process (Join-Path $env:SystemRoot 'System32\conhost.exe') -WorkingDirectory $AppRoot -ArgumentList "--headless powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$(Join-Path $AppRoot 'Claude-Launcher.ps1')`" $with"
    $glass.Quit()
}

# ---------- what the page asks ----------
$menuDoes = @{
    folder = { $d = Get-NodeDir $tree.SelectedNode; if ($d) { Open-Folder $d } }
    instructions = { $d = Get-NodeDir $tree.SelectedNode; if ($d) { Edit-File (Join-Path $d 'CLAUDE.md') "# $($tree.SelectedNode.Text)`r`n" } }
    memory = { $d = Get-NodeDir $tree.SelectedNode; if ($d) { Open-Folder (Join-Path (Get-DataDir $d) 'memory') } }
    teleport = { Start-Session $tree.SelectedNode 'teleport' }
    github = { Open-GitHubPage }
    link = { Set-ProjectRepo }
    history = { Switch-HistorySync }
    share = { Switch-ShareText }
    rename = { Rename-Selected }
    remove = { Remove-Selected }
    up = { Move-Selected -1 }
    down = { Move-Selected 1 }
    addProject = { Add-Project }
    addCategory = { Add-Category }
    cleanup = { Invoke-CleanUp }
    setup = { Start-Setup }
    hotkey = { Read-Hotkey }
    autoKey = { Read-AutoKey }
    notify = { $settings.notify = if ($settings.notify -eq 'off') { '' } else { 'off' }; Save-Local }
    aloud = { $settings.notify = if ($settings.notify -eq 'aloud') { '' } else { 'aloud' }; Save-Local }
    speak = { Switch-Setting 'speak' 'off'; if ($settings.speak -eq 'off') { Stop-Speech } }
    tray = { Switch-Setting 'tray' 'off'; $glass.ToTray = $settings.tray -ne 'off' }
    calm = { Switch-Setting 'calm' 'on' }
    clear = { Switch-Setting 'clear' 'off'; $glass.SetLook($settings.clear -ne 'off') }
    autostart = { Switch-Autostart }
    claudeSettings = { Edit-File (Join-Path $ClaudeHome 'settings.json') "{}`r`n" }
    globalRules = { Edit-File (Join-Path $ClaudeHome 'CLAUDE.md') "# About me and how I like to work (applies to every project)`r`n`r`n" }
    skills = { Open-Folder (Join-Path $ClaudeHome 'skills') }
    connectors = { Start-Process 'https://claude.ai/settings/connectors' }
    cloud = { Start-Process 'https://claude.ai/code' }
    usage = { Start-Process 'https://claude.ai/settings/usage' }
    background = { Switch-BackgroundSync; $script:backgroundOn = $settings.syncTask -ne 'off' }
    syncDetails = { Show-SyncDetails }
    appGithub = { Open-AppPage }
    appFolder = { Open-Folder $AppRoot }
    wikiIndex = { Edit-File (Join-Path $RepoRoot 'wiki\index.md') "# Wiki index`r`n" }
    wiki = { Open-Folder (Join-Path $RepoRoot 'wiki') }
    sources = { Open-Folder (Join-Path $RepoRoot 'raw\sources') }
    quit = { $glass.Quit() }
}
function Get-PageChat([string]$ref) { $script:chatByRef[$ref] }
function Receive-Page([string]$json, [string[]]$files = @()) {
    $m = ConvertFrom-Json $json
    # What may come at any time, also while the page asks something.
    switch ([string]$m.do) {
        'ready' { $glass.Ready = $true; if ($glass.Asking) { $glass.Answer($null) }; Send-Skills; Send-State; $glass.TellSize(); Send-Page $script:syncLine; return }
        'reply' { if ([int]$m.id -eq $script:asked) { $script:reply = $m.value; $glass.Answer('') }; return }
        'window' { switch ([string]$m.what) { 'min' { $glass.WindowState = 'Minimized' } 'max' { $glass.WindowState = if ($glass.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' } } 'close' { $glass.Close() } 'size' { $glass.SizeFrom([string]$m.edge) } 'move' { $glass.MoveFrom() } }; return }
        'browse' {
            $pick = New-Object System.Windows.Forms.FolderBrowserDialog
            $pick.SelectedPath = $env:USERPROFILE
            if ($pick.ShowDialog($glass) -eq 'OK') { Send-Page @{ type = 'folder'; dir = $pick.SelectedPath } }
            return
        }
    }
    if ($glass.Asking) { return }
    switch ([string]$m.do) {
        'select' { Select-Node ([string]$m.path); return }
        'openIn' { Set-OpenIn ([string]$m.to); return }
        'account' { Set-PageAccount $m; return }
        'usage' { Start-Usage; return }
        'ask' { if ($m.path) { Select-Node ([string]$m.path) }; Start-Asking $m; return }
        'several' { Send-Page @{ type = 'several'; agents = @(Get-AgentList) }; return }
        'graph' { Start-Graph; return }
        'webFind' { Find-InGraph ([string]$m.q); return }
        'note' { Send-NoteText ([string]$m.id); return }
        'obsidian' { Open-InObsidian ([string]$m.file); return }
        'skills' { [void](Get-Skills -Again); Send-Skills; return }
        'skill' { Send-SkillText ([string]$m.id); return }
        'skillOpen' { Open-SkillFile ([string]$m.id); return }
        'skillFor' { Set-ProjectSkill ([string]$m.path) ([string]$m.id) ([bool]$m.on); return }
        'askStop' { Stop-Helper 'ask'; return }
        'askGo' { Resume-Asked ([string]$m.key) }
        'auto' { Start-Auto ([string]$m.text); return }
        'autoGo' { Invoke-AutoPlan; return }
        'autoStop' { $script:autoPlan = $null; Stop-Helper 'auto'; Stop-Speech; return }
        'ears' { [void](Start-Ears); return }
        'speech' { Stop-Speech; Start-Hearing ([string]$m.wav); return }
        'files' { Receive-Files ([string]$m.path) $files }
        'tab' { Open-Running ([string]$m.id); return }
        'read' { Set-ChatRead ([string]$m.id); return }
        'sync' { Start-Sync; return }
        'search' {
            $a = @('chats', ([string]$m.q -replace '^-+', ''), '--json'); if ($m.project) { $a += @('--project', [string]$m.project) }
            $r = Invoke-Brain $a; $rows = '[]'
            if ($r.Code -eq 0) { try { foreach ($c in (ConvertFrom-Json $r.Out)) { $script:chatByRef[[string]$c.ref] = $c }; $rows = $r.Out.Trim() } catch { } }
            $q = ConvertTo-Json -Compress -InputObject ([string]$m.q)
            $glass.Post("{`"type`":`"chats`",`"q`":$q,`"rows`":$rows}"); return
        }
        'new' { Select-Node ([string]$m.path); New-Session $tree.SelectedNode -Same:([bool]$m.same) -Skills @($m.skills | Where-Object { $_ } | ForEach-Object { [string]$_ }) }
        'last' { Select-Node ([string]$m.path); Resume-Chat $tree.SelectedNode (Get-LastChat $tree.SelectedNode) ([bool]$m.other) }
        'resume' { Resume-Chat $tree.SelectedNode (Get-PageChat ([string]$m.ref)) ([bool]$m.other) '' @() @($m.skills | Where-Object { $_ } | ForEach-Object { [string]$_ }) }
        'file' { if (Get-AllProjectNodes | Where-Object { $_.Tag.path -eq [string]$m.path }) { Set-ChatProject ([string]$m.id) ([string]$m.path); Update-ChatCache -Force } }
        'page' { $f = [IO.Path]::GetFullPath((Join-Path $RepoRoot ([string]$m.file))); if ((Test-InsidePath $f $RepoRoot) -and $f -like '*.md' -and (Test-Path -LiteralPath $f)) { Edit-File $f '' } }
        'noBrain' { [void](Show-Message "The list of old chats needs Node on this computer.`n`nSettings, Set up this computer installs it.") }
        'menu' { if ($menuDoes.ContainsKey([string]$m.name)) { & $menuDoes[[string]$m.name] } }
    }
    Send-State
}
$glass.Add_Page({ param($s, $e)
    try { Receive-Page $e.Json $e.Files }
    catch { $script:pageError = "$($_.Exception.Message)`n$($_.ScriptStackTrace)"; [void](Show-Message "That did not work.`n`n$($_.Exception.Message)") }
})

# Coming back to the window: what is new, and a sync if the last one is over 5 minutes old (1 minute with the desktop app,
# where no terminal tab sends the chat when it ends).
function Update-All {
    Update-ChatCache
    try { Update-Running } catch { }
    try { Update-Accounts 90 } catch { }
    if (((Get-Date) - $script:syncStarted).TotalMinutes -gt $(if ((Get-OpenIn) -eq 'desktop') { 1 } else { 5 })) { Start-Sync }
}
$glass.Add_Activated({ if (-not $quietRun) { Update-All } })
$glass.Add_Shown2({ if (-not $quietRun -and (Test-NewerApp)) { Restart-Launcher } else { Send-Page @{ type = 'show' }; Send-State } })
$glass.Add_Hidden2({
    if ($quietRun) { return }
    Save-Local; Start-Sync
    if (-not $settings.trayTold) {
        $settings.trayTold = 'yes'; Save-Local
        $glass.Tray.ShowBalloonTip(8000, "$AppName is still here", "$(if ($script:hotkey) { "$($script:hotkey) or a click on its icon brings it up" } else { 'A click on its icon brings it up' }). To end it: Quit in the icon's menu.", 'None')
    }
})
$glass.Add_FormClosing({ param($s, $e)
    if ($quietRun -or $e.Cancel) { return }
    Save-Local
    if (-not ($script:syncProc -and -not $script:syncProc.HasExited)) { Start-Sync }   # one last sync, which carries on alone
})
$glass.Add_FormClosed({ Stop-Ears; [System.Windows.Forms.Application]::ExitThread() })
$glass.Add_BrokeDown({ $glass.Quit() })                    # Claude-Launcher.ps1 then opens the plain window
$glass.ToTray = $settings.tray -ne 'off' -and -not $quietRun

# For checking the layout: a picture of the window without showing it on screen.
function Wait-Page([scriptblock]$until, [double]$seconds = 15) {
    $end = (Get-Date).AddSeconds($seconds)
    while (-not (& $until) -and (Get-Date) -lt $end) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 15 }
}
function Save-GlassPicture([string]$file, [string]$of) {
    Wait-Page { $glass.Ready -and -not $script:homeProc }
    try { Update-Running } catch { }
    if ($of -eq 'chats') { [void]$glass.Web.ExecuteScriptAsync("document.getElementById('findChats').click()") } elseif ($of -eq 'agent') { [void]$glass.Web.ExecuteScriptAsync("document.getElementById('new').click()") } elseif ($of -eq 'accounts') { [void]$glass.Web.ExecuteScriptAsync("document.getElementById('plans').click()") }
    $shot = New-Object System.Windows.Forms.Timer; $shot.Interval = 3500
    $shot.Add_Tick({ $shot.Stop(); $glass.Picture($file); $glass.Quit() })
    $shot.Start(); Wait-Page { $glass.IsDisposed } 12
}
