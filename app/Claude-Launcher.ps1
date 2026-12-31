# AI Launcher ('Claude Projects' until 2026-12-27): projects in categories, with buttons to start or continue sessions
# with Claude, Codex, agy or DeepSeek (Sessions.ps1), over one memory for all of them (brain\brain.mjs).
# (The file keeps its old name: shortcuts on every computer and the company's Update-Tools.ps1 point to it.)
# The agent company Company (a 3D campus) is a separate app with its own shortcut: Office-Server.ps1.
# Synced through GitHub (Sync.ps1): the workspace ~\Claude (wiki, project folders, project list), linked repos and chat history.
# Each session runs through Session.ps1. See README.md.
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
# -Tray: start without showing the window. -Classic: the plain window (Classic.ps1). For tests: -NoShow (plain, not shown), -Snapshot
# <png> with -SnapshotOf (a picture, taken off screen), -NoRun (glass, off screen, returns to the caller); none of these syncs or saves.
param([switch]$NoShow, [string]$Snapshot, [ValidateSet('main', 'agent', 'chats', 'accounts')][string]$SnapshotOf = 'main', [string]$SnapshotSearch = '', [switch]$Tray, [switch]$Classic, [switch]$NoRun)
$isGlass = -not $Classic -and -not $NoShow
$quietRun = $NoShow -or $Snapshot -or $NoRun   # tests: no syncing, nothing saved
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Accounts.ps1')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic
[System.Windows.Forms.Application]::EnableVisualStyles()
$settings = Read-LocalSettings
if ($isGlass) {
    try {
        . (Join-Path $PSScriptRoot 'Glass.ps1')
        Import-GlassWindow
        if (-not $quietRun) {
            $script:onlyOne = [GlassWindow]::Only('AI-Launcher')   # a second start shows the window that is there already
            if (-not $script:onlyOne) { return }
        }
        $glass = Open-GlassWindow (-not $Tray)
        if (-not $quietRun) { $glass.Listen('AI-Launcher') }
    } catch {
        if ($quietRun) { throw }
        Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Classic"
        return
    }
}
. (Join-Path $PSScriptRoot 'Theme.ps1')

# A message in the app's dark style. $buttons: OK or YesNo (No is the default). Returns 'OK', 'Yes' or 'No'.
function Show-Message([string]$text, [string]$buttons = 'OK', [string]$icon = 'Information') {
    $d = New-Object System.Windows.Forms.Form
    $d.Text = $AppName; $d.Font = New-UiFont 10; $d.ShowIcon = $false; $d.ShowInTaskbar = $false
    $d.FormBorderStyle = 'FixedDialog'; $d.MaximizeBox = $false; $d.MinimizeBox = $false
    $d.StartPosition = if ($form -and $form.Visible) { 'CenterParent' } else { 'CenterScreen' }
    $mark = New-Object System.Windows.Forms.Label
    $mark.Text = [string][char]0x25CF; $mark.Font = New-UiFont 14; $mark.SetBounds(16, 14, 24, 28)
    $mark.ForeColor = switch ($icon) { 'Error' { $Theme.Bad } 'Warning' { $Theme.Accent } 'Question' { $Theme.Accent } default { $Theme.Muted } }
    $label = New-Object System.Windows.Forms.Label
    $label.Text = $text; $label.UseMnemonic = $false; $label.AutoSize = $true
    $label.MaximumSize = New-Object System.Drawing.Size(420, 0); $label.Location = New-Object System.Drawing.Point(44, 18)
    $d.Controls.AddRange(@($mark, $label))
    $h = [Math]::Max(48, $label.GetPreferredSize((New-Object System.Drawing.Size(420, 0))).Height) + 18
    $d.ClientSize = New-Object System.Drawing.Size(484, ($h + 62))
    $names = if ($buttons -eq 'YesNo') { @('Yes', 'No') } else { @('OK') }
    $x = 484 - 16 - 103 * $names.Count
    foreach ($nm in $names) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $nm; $b.DialogResult = $nm; $b.SetBounds(($x + 8), ($h + 12), 95, 34)
        Set-ButtonStyle $b $(if ($nm -eq 'OK') { 'primary' } else { 'normal' })
        $d.Controls.Add($b); $x += 103
        $d.AcceptButton = $b; $d.CancelButton = $b   # the last one: OK, or No
    }
    $d.Add_Load({ Set-Theme $this; Complete-DarkWindow $this })
    $d.Add_Shown({ $this.AcceptButton.Focus() })
    $r = if ($form -and $form.Visible) { $d.ShowDialog($form) } else { $d.ShowDialog() }
    $d.Dispose()
    [string]$r
}

try { $config = Read-Config }
catch {
    # Stop here so a broken file is never overwritten with an empty list.
    [void](Show-Message "Could not read the project list:`n$ConfigFile`n`n$($_.Exception.Message)`n`nThe previous version is in projects.json.bak, and every version is on GitHub." 'OK' 'Error')
    return
}

# ---------- projects ----------
function Get-Project($node) { if ($node -and $node.Level -eq 1) { $node.Tag } }
function Get-NodeDir($node) { $p = Get-Project $node; if ($p) { Expand-ProjectPath $p.path } }
function Get-AllProjectNodes { foreach ($c in $tree.Nodes) { foreach ($n in $c.Nodes) { $n } } }
function Get-AllProjects { foreach ($n in Get-AllProjectNodes) { $n.Tag } }
function Get-RepoProject([string]$dir) { if ($dir) { Get-Once "repo $dir" { Find-RepoProject @(Get-Once 'projects' { Get-AllProjects }) $dir } } }

function Get-LastSession([string]$dir) {
    Get-ChildItem -LiteralPath (Get-DataDir $dir) -Filter *.jsonl -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
}

# The newest chat of a project, whichever AI it was with, from the memory; without Node, the newest file of Claude's.
$script:chatCache = @{}; $script:chatCacheAt = [DateTime]::MinValue
function Update-ChatCache([switch]$Force) {
    if (-not $Force -and ((Get-Date) - $script:chatCacheAt).TotalSeconds -lt 20) { return }
    $script:chatCacheAt = Get-Date
    $new = @{}
    foreach ($c in @(Read-Brain @('chats', '--limit', '400'))) { if ($c -and $c.project -and -not $new.ContainsKey([string]$c.project)) { $new[[string]$c.project] = $c } }
    $script:chatCache = $new
}
function Get-LastChat($node) {
    $p = Get-Project $node
    if (-not $p) { return }
    $c = $script:chatCache[[string]$p.name]
    if ($c) { return $c }
    $f = Get-LastSession (Expand-ProjectPath $p.path)
    if ($f) { [pscustomobject]@{ id = $f.BaseName; agent = 'claude'; ended = $f.LastWriteTime.ToString('o'); title = ''; here = $true; ref = "c:$($f.BaseName.Substring(0, 8))" } }
}

# ---------- starting a session ----------
function Get-OpenIn { if ($settings.app -in 'browser', 'desktop') { $settings.app } else { 'terminal' } }   # where Claude opens on this computer
$CodexModels = [ordered]@{ 'Codex Astra' = 'gpt-6.3-astra'; 'Codex Sol' = 'gpt-6.2-sol' }   # HQ\scripts\Update-Tools.ps1 keeps these names current; used when Codex has no list of its own yet
. (Join-Path $PSScriptRoot 'Sessions.ps1')

function Show-Launch { }   # the glass window shows that something starts (Page.ps1)
function Set-ChatRead([string]$id) { }   # and which chats were not looked at yet (Watch.ps1)
# Opens a terminal tab (or the Claude desktop app, or the browser) with Session.ps1. $more: further arguments for it. $account: which
# account of the AI (Accounts.ps1); -1 = the one in use.
function Start-Session($node, [string]$mode, [string]$agent = 'claude', [string]$modelId = '', [string[]]$more = @(), [int]$account = -1) {
    $dir = Get-NodeDir $node
    if (-not $dir) { return }
    $more = @($more | Where-Object { $_ })   # an empty element would stop Start-Process
    # The desktop app and the browser are for Claude; a cloud session and the other AIs need the terminal. The desktop app also
    # takes no start text, so a handoff or a task does not go there.
    $openIn = if ($agent -eq 'claude' -and $mode -ne 'teleport') { Get-OpenIn } else { 'terminal' }
    $desktop = $openIn -eq 'desktop' -and -not @($more | Where-Object { $_ -in '-Handoff', '-Task', '-PromptFile', '-Terminal' }).Count
    $more = @($more | Where-Object { $_ -ne '-Terminal' })
    if ($mode -eq 'teleport' -and -not (Get-RepoProject $dir)) {
        [void](Show-Message "A cloud session continues inside a copy of its GitHub repo.`nLink this project to that repo first (Project > Link to a GitHub repo).")
        return
    }
    if (-not (Confirm-Folder $node)) { return }
    $session = Join-Path $AppRoot 'Session.ps1'
    $shellArgs = @('-ExecutionPolicy', 'Bypass', '-File', "`"$session`"", '-Dir', "`"$dir`"", '-Mode', $mode, '-Tool', $agent) + $more
    if ($desktop) { $shellArgs += '-Desktop' }
    else {
        $shellArgs = @('-NoExit') + $shellArgs
        if ($openIn -eq 'browser') { $shellArgs += '-Browser' }
        if ($modelId) { $shellArgs += @('-Model', "`"$modelId`"") }
        if ($account -lt 0) { $account = Get-AccountNow $agent }
        if ($account -gt 0 -and @(Get-AccountNumbers $agent).Count -gt 1) { $shellArgs += @('-Account', $account) }
    }
    if (Get-Command wt.exe -ErrorAction SilentlyContinue) {
        # '-w claude' reuses one named terminal window, so each session opens as a tab in it.
        Start-Process wt.exe -ArgumentList (@('-w', 'claude', 'new-tab', '-d', "`"$dir`"", 'powershell') + $shellArgs)
    } else {
        Start-Process powershell -WorkingDirectory $dir -ArgumentList $shellArgs
    }
    Show-Launch
    Save-Local
}

# ---------- same as last time ----------
# What the last new session of a project ran on, or of any project when this one had none yet.
function Get-Start($node) {
    $p = Get-Project $node; $s = if ($p) { $settings.starts[[string]$p.path] }
    if (-not $s) { $s = @{ agent = [string]$settings.agent; model = $(if ($settings.model -eq 'Default') { '' } else { [string]$settings.model }); account = 0; brief = $true } }
    if (-not $Agents.Contains([string]$s.agent)) { $s.agent = 'claude' }
    $s
}
function Set-Start($node, [string]$agent, [string]$model, [int]$account, [bool]$brief) {
    $p = Get-Project $node; if (-not $p) { return }
    # the account only when it is not the one in use anyway, so that a later change under Plans counts here too
    if ($account -eq (Get-AccountNow $agent)) { $account = 0 }
    $settings.starts[[string]$p.path] = @{ agent = $agent; model = $model; account = $account; brief = $brief }; $settings.agent = $agent; $settings.model = $model; Save-Local
}
# A text as the first message of a session: in a file, because it can be long and have quotes (Session.ps1, -PromptFile).
function New-PromptArgument([string]$text, [string[]]$look = @()) {
    if (-not $text.Trim()) { return }
    $d = Join-Path $RepoRoot '.brain\start'; [void][IO.Directory]::CreateDirectory($d); $f = Join-Path $d "say-$([guid]::NewGuid().ToString('N').Substring(0, 12))"
    [IO.File]::WriteAllText("$f.md", $text.Trim()); '-PromptFile'; "`"$f.md`""
    if ($look.Count) { [IO.File]::WriteAllLines("$f.txt", $look); '-Look'; "`"$f.txt`"" }
}

function New-SkillArgument([string[]]$ids, [bool]$only = $false) { $ids = @($ids | Where-Object { $_ -match '^[a-z0-9-]+$' } | Select-Object -Unique); if ($ids.Count -or $only) { '-Skills'; "`"$(if ($only) { '=' })$($ids -join ',')`"" } }

# New session: the window that asks for the AI and the model, with what the last session of this project had; -Same: just that, without asking
#. -Text: its first message; -Look: files it may read without asking; -Skills: skills for this one chat (those of
# the project come by themselves, Session.ps1).
function New-Session($node, [switch]$Same, [string]$Text = '', [string[]]$Look = @(), [string[]]$Skills = @()) {
    if (-not (Get-NodeDir $node)) { return }
    $was = Get-Start $node; $only = $false
    if ($isGlass) { $script:askSkills = @(Get-ProjectSkills $node) + $Skills }
    if ($Same -and -not (Get-AgentProblem $was.agent)) { $pick = $was }
    else {
        $pick = Select-Agent 'New session' $node.Text $was.agent $was.model $false $was.account
        if (-not $pick) { return }
        Set-Start $node $pick.agent $pick.model ([int]$pick.account) ([bool]$pick.brief)
        if ($pick.ContainsKey('skills')) { $Skills = @($pick.skills); $only = [bool]@(Get-ProjectSkills $node).Count }
    }
    Start-Session $node 'new' $pick.agent $pick.model (@($(if (-not $pick.brief) { '-NoBrief' })) + @(New-PromptArgument $Text $Look) + @(New-SkillArgument $Skills ([bool]$only))) (Get-AccountNow $pick.agent $pick.model ([int]$pick.account))
}

function Get-PickedAccount($pick) { if ($null -ne $pick.account -and [int]$pick.account -gt 0) { [int]$pick.account } else { -1 } }
# The account a chat goes on with: the one it ran on. When that is full or signed out, another one of the same AI that has the same model
#. agy's chats cannot move.
function Get-ResumeAccount($node, $chat) {
    $ai = [string]$chat.agent; $model = [string]$chat.model
    if ($ai -eq 'deepseek' -or @(Get-AccountNumbers $ai).Count -lt 2 -or ($ai -eq 'claude' -and (Get-OpenIn) -eq 'desktop')) { return (Get-AccountNow $ai $model) }
    $was = Get-ChatAccount $ai ([string]$chat.id) $(if ($ai -eq 'claude') { Join-Path (Get-DataDir (Get-NodeDir $node)) "$($chat.id).jsonl" })
    if (-not $was) { return (Get-AccountNow $ai $model) }
    if ($ai -eq 'agy') { return $was }
    $to = Get-AccountNow $ai $model $was
    if ($to -ne $was) { Send-Note "$($Agents[$ai].Name) goes on with another plan" "$(Get-AccountName $ai $was) has no room, so this chat goes on with $(Get-AccountName $ai $to), same model." }
    $to
}
# 'claude-opus-5-6' in the list of models of the window that asks: 'opus'.
function Get-ModelChoice([string]$ai, [string]$model) {
    $ids = @(Get-AgentModels $ai | ForEach-Object { [string]$_.Id } | Where-Object { $_ })
    foreach ($i in $ids) { if ($i -eq $model) { return $i } }
    foreach ($i in $ids) { if ($model -and "-$model-" -like "*-$($i -replace '\[1m\]$', '')-*") { return $i } }
    ''
}
# What a chat runs on when it goes on as last time: Claude Code keeps the model of a chat by itself, the others are told.
function Get-SameModel($chat) { switch ([string]$chat.agent) { 'claude' { '' } 'agy' { Get-ModelChoice 'agy' ([string]$chat.model) } 'deepseek' { Get-ModelChoice 'deepseek' ([string]$chat.model) } default { [string]$chat.model } } }

# Go on with a chat as last time: same AI, model and account. $switch: ask first for another model or account, or another AI. A chat this
# computer has only as text, or that another AI takes over, goes on as a new session that gets its record. $text: what it is told first.
function Resume-Chat($node, $chat, [bool]$switch, [string]$text = '', [string[]]$look = @(), [string[]]$skills = @()) {
    if (-not $chat) { return }
    $open = $script:running | Where-Object { $_.id -and $_.id -eq [string]$chat.id } | Select-Object -First 1
    if ($open -and $isGlass) {   # it is open in a tab: twice at the same time would mix up the chat
        if (Show-SessionTab $open) { Set-ChatRead ([string]$chat.id); if ($text -or $switch -or $skills.Count) { Send-Page @{ type = 'toast'; text = 'This chat is open. Go on in its tab, or end it there first.' } }; return }
    }
    $otherAgent = $false; $how = $null
    if ($isGlass) { $script:askSkills = @(Get-ProjectSkills $node) + $skills }
    if ($switch) {
        $how = Select-Agent 'Go on with this chat' ([string]$chat.title) ([string]$chat.agent) (Get-ModelChoice ([string]$chat.agent) ([string]$chat.model)) $true (Get-ChatAccount ([string]$chat.agent) ([string]$chat.id) (Join-Path (Get-DataDir (Get-NodeDir $node)) "$($chat.id).jsonl")) ([string]$chat.agent)
        if (-not $how) { return }
        $otherAgent = $how.agent -ne [string]$chat.agent; if ($how.ContainsKey('skills')) { $skills = @($how.skills) }
    }
    if ($chat.project) { $own = Get-AllProjectNodes | Where-Object { $_.Text -eq $chat.project } | Select-Object -First 1; if ($own) { $node = $own } }
    if (-not (Get-NodeDir $node)) { [void](Show-Message "This chat belongs to no project. Select the project it should go on in, or file it under one first."); return }
    if (-not $otherAgent -and $chat.here) {
        if (-not $chat.project -and $chat.cwd -and $chat.agent -ne 'agy') {
            # Claude and Codex look for a chat in the folder it was started in, so this one goes on by its record.
            if ((Show-Message "This chat was started outside the projects ($($chat.cwd)).`n`nGo on with it in '$($node.Text)'? The new session gets the record of the old one." 'YesNo' 'Question') -ne 'Yes') { return }
        } elseif (Test-Moved $node $chat) { }
        else {
            $model = if ($how -and $how.model -ne (Get-ModelChoice ([string]$chat.agent) ([string]$chat.model))) { $how.model } else { Get-SameModel $chat }
            $account = if ($how -and $how.account -and $chat.agent -ne 'agy') { [int]$how.account } else { Get-ResumeAccount $node $chat }
            Set-ChatRead ([string]$chat.id)
            Start-Session $node 'resume' ([string]$chat.agent) $model (@('-Session', [string]$chat.id) + @(New-PromptArgument $text $look) + @(New-SkillArgument $skills)) $account; return
        }
    }
    $pick = if ($how) { $how } else { Select-Agent 'Continue from the record' "Goes on with: $($chat.title)" ([string]$chat.agent) (Get-ModelChoice ([string]$chat.agent) ([string]$chat.model)) $true }
    if ($pick) { Start-Session $node 'new' $pick.agent $pick.model (@('-Handoff', [string]$chat.ref) + @(New-PromptArgument $text $look) + @(New-SkillArgument $skills)) (Get-PickedAccount $pick) }
}
# A Claude or DeepSeek chat filed under a project it was not started in cannot be opened from there.
function Test-Moved($node, $chat) {
    if ($chat.agent -notin 'claude', 'deepseek') { return $false }
    -not (Test-Path -LiteralPath (Join-Path (Get-DataDir (Get-NodeDir $node)) "$($chat.id).jsonl"))
}
function Open-Chats($node, [switch]$All) {
    $p = if ($All) { '' } else { [string](Get-Project $node).name }
    $r = Show-Chats $p
    Update-ChatCache; Update-LastUsed; Update-Buttons
    if ($r) { Resume-Chat $node $r.chat ($r.how -eq 'other') }
}

# ---------- the memory ----------
# The safe part of the clean-up at once; what needs judgement can go to an AI, which gets just the list.
function Invoke-CleanUp {
    if (-not (Test-Brain)) { [void](Show-Message 'The memory needs Node on this computer: Settings > Set up this computer.' 'OK' 'Warning'); return }
    $form.Cursor = 'WaitCursor'
    try { $r = Read-Brain @('tidy', '--fix'); $s = Read-Brain @('stats') } finally { $form.Cursor = 'Default' }
    if (-not $r) { [void](Show-Message 'The clean-up did not finish. In a terminal, app\bin\brain tidy says why.' 'OK' 'Warning'); return }
    $did = @($r.did); $todo = @($r.todo)
    $text = "Memory: $((@($s.kinds) | ForEach-Object { "$($_.n) $($_.kind)" }) -join ', '); index $($s.mb) MB.`n`n" +
        $(if ($did) { "Done:`n" + (($did | ForEach-Object { "- $_" }) -join "`n") } else { 'Everything was clean already.' })
    if (-not $todo) { [void](Show-Message "$text`n`nNothing left to look at."); return }
    $short = @($todo | Select-Object -First 6 | ForEach-Object { if ($_.Length -gt 110) { "- $($_.Substring(0, 110))..." } else { "- $_" } })
    if ($todo.Count -gt 6) { $short += "- and $($todo.Count - 6) more" }
    if ((Show-Message "$text`n`nTo look at:`n$($short -join "`n")`n`nLet an AI work through this list now?" 'YesNo' 'Question') -ne 'Yes') { return }
    $node = Get-AllProjectNodes | Where-Object { $_.Tag.path -eq '~\Claude\General' } | Select-Object -First 1
    if (-not $node) { $node = Get-AllProjectNodes | Select-Object -First 1 }
    $pick = Select-Agent 'Clean up the memory' 'A small, cheap model is enough for this.' $settings.agent $settings.model $false
    if (-not $pick) { return }
    $f = Join-Path $RepoRoot '.brain\start\tidy.md'
    [void][IO.Directory]::CreateDirectory((Split-Path $f))
    [IO.File]::WriteAllText($f, "# Clean up the wiki`n`nWork through this list in $RepoRoot\wiki. The rules are in wiki/MAINTENANCE.md (Lint, Ingest). Read a chat with ``brain read <ref>``, not its file. Fix what is clear; ask the user before you delete a page or change a decision. At the end run ``brain tidy`` again and log it with ``brain log`` as lint.`n`n" + (($todo | ForEach-Object { "- $_" }) -join "`n") + "`n")
    Start-Session $node 'new' $pick.agent $pick.model @('-NoBrief', '-Task', "`"$f`"") (Get-PickedAccount $pick)
}
function Set-DeepSeekKey {
    $key = Read-Text 'DeepSeek key' 'Key from platform.deepseek.com (sealed for this Windows user; empty removes it):' '' -Secret
    if ($null -eq $key) { return }
    Set-SealedKey 'deepseek' $key
    [void](Show-Message $(if ($key) { 'Saved on this computer. DeepSeek bills this key for every session.' } else { 'Removed.' }))
}
function Start-Setup {
    Start-Process powershell -ArgumentList @('-NoExit', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $AppRoot 'Install.ps1')`"")
}
function Switch-ShareText {
    $p = Get-Project $tree.SelectedNode
    if (-not $p) { return }
    if ($p.shareText) { $p.Remove('shareText') } else { $p.shareText = $true }
    Save-Config
    Update-Buttons
}

# The folder is missing on this computer: download its GitHub repo, or create it.
function Confirm-Folder($node) {
    $dir = Get-NodeDir $node
    if (Test-Path -LiteralPath $dir) { return $true }
    $owner = Get-RepoProject $dir
    if ($owner -and -not $owner.main) {   # folders of this repo come with it; one still missing is simply created
        $ownerDir = Expand-ProjectPath $owner.path
        if ((Show-Message "Not on this computer yet:`n$dir`n`nDownload $($owner.repo) from GitHub into`n$ownerDir ?" 'YesNo' 'Question') -ne 'Yes') { return $false }
        if (-not (Invoke-Clone $owner.repo $ownerDir)) { return $false }
        if (Test-Path -LiteralPath $dir) { Update-Buttons; return $true }
        [void](Show-Message "Downloaded, but this folder is not in the repo:`n$dir" 'OK' 'Warning')
        return $false
    }
    if ((Show-Message "Folder not found on this computer:`n$dir`n`nCreate it?" 'YesNo' 'Question') -ne 'Yes') { return $false }
    try { New-Item -ItemType Directory -Force -Path $dir -ErrorAction Stop | Out-Null; $true }
    catch { [void](Show-Message "Could not create the folder:`n$($_.Exception.Message)" 'OK' 'Warning'); $false }
}

function Invoke-Clone([string]$repo, [string]$dir) {
    if (Test-HasFiles $dir) { [void](Show-Message "The folder is not empty, so $repo cannot be downloaded into it:`n$dir" 'OK' 'Warning'); return $false }
    $form.Cursor = 'WaitCursor'
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $dir) | Out-Null
        $r = Invoke-Git (Split-Path $dir) @('clone', '-q', "https://github.com/$repo.git", $dir)
    } finally { $form.Cursor = 'Default' }
    if ($r.Code -ne 0) { [void](Show-Message "Could not download ${repo}:`n$(Get-GitError $r)" 'OK' 'Warning'); return $false }
    $true
}

function Edit-File([string]$file, [string]$template) {
    if (-not (Test-Path -LiteralPath $file)) {
        New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
        [IO.File]::WriteAllText($file, $template)
    }
    Start-Process notepad.exe -ArgumentList "`"$file`""
}

function Open-GitHubPage {
    $owner = Get-RepoProject (Get-NodeDir $tree.SelectedNode)
    if ($owner) { Start-Process "https://github.com/$($owner.repo)" }
}
function Open-AppPage {
    $url = (Invoke-Git $AppRoot @('remote', 'get-url', 'origin')).Out -replace '\.git$', ''
    if ($url -match '^https://') { Start-Process $url } else { [void](Show-Message 'This app folder is not linked to GitHub.') }
}

function Open-Folder([string]$dir) {
    if (Test-Path -LiteralPath $dir) { Start-Process explorer.exe -ArgumentList "`"$dir`"" }
    else { [void](Show-Message "Nothing there yet:`n$dir") }
}

# ---------- the list ----------
function Add-ProjectNode($category, $project) {
    $n = $category.Nodes.Add([string]$project.name)
    $n.Tag = $project
    $n.NodeFont = $plainFont
    $n
}

function Import-Tree($cfg, [string]$selectPath) {
    $tree.BeginUpdate()
    $tree.Nodes.Clear()
    $script:hiddenCats = @()
    foreach ($c in $cfg.categories) {
        # The company's own folders (HQ) are worked on from the Office. They stay in projects.json,
        # which Sync.ps1 needs to keep their chats, but not in this list.
        if ([string]$c.name -eq $CompanyName) {
            $script:hiddenCats += @{ name = [string]$c.name; projects = @(foreach ($p in $c.projects) { ConvertTo-ProjectRecord $p }) }
            continue
        }
        $cn = $tree.Nodes.Add([string]$c.name)
        foreach ($p in $c.projects) { [void](Add-ProjectNode $cn (ConvertTo-ProjectRecord $p)) }
    }
    $tree.ExpandAll()
    $tree.EndUpdate()
    $start = Get-AllProjectNodes | Where-Object { $_.Tag.path -eq $selectPath } | Select-Object -First 1
    if ($start) { $tree.SelectedNode = $start } elseif ($tree.Nodes.Count) { $tree.SelectedNode = $tree.Nodes[0] }
    Update-LastUsed
    Update-Buttons
}

# Writes projects.json and sends it to GitHub, so the other computers get the change.
function Save-Config {
    if ($quietRun) { return }
    $cats = @($script:hiddenCats) + @(foreach ($c in $tree.Nodes) {
        @{ name = $c.Text; projects = @(foreach ($n in $c.Nodes) { $n.Tag['name'] = $n.Text; $n.Tag }) }
    })
    try { Save-ConfigFile (ConvertTo-ConfigJson $cats) }
    catch { [void](Show-Message "Could not save the project list:`n$($_.Exception.Message)" 'OK' 'Warning'); return }
    Start-Sync
}

function Save-Local {
    if ($quietRun) { return }
    $p = Get-Project $tree.SelectedNode
    if ($p) { $settings.last = $p.path }
    try { Save-LocalSettings $settings } catch { }
}

# Only folders made under ~\Claude may be recycled: never one that holds the app or another project,
# and never a copy of a GitHub repo (or a folder inside one), which may hold work not yet sent.
function Test-Recyclable([string]$dir) {
    $full = [IO.Path]::GetFullPath($dir).TrimEnd('\')
    if (-not $full.StartsWith("$ProjectRoot\", 'OrdinalIgnoreCase')) { return $false }
    if (-not (Test-Path -LiteralPath $full)) { return $false }
    if ((Test-Path -LiteralPath (Join-Path $full '.git')) -or (Get-RepoProject $full)) { return $false }
    foreach ($keep in @($AppRoot, (Join-Path $ProjectRoot 'General')) + @(Get-AllProjects | ForEach-Object { Expand-ProjectPath $_.path })) {
        if ("$($keep.TrimEnd('\'))\".StartsWith("$full\", 'OrdinalIgnoreCase')) { return $false }
    }
    $true
}

# ---------- dialogs ----------
function New-Button([string]$text, [int]$x, [int]$y, [int]$w, [int]$h, $parent, [scriptblock]$click) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.SetBounds($x, $y, $w, $h)
    if ($click) { $b.Add_Click($click) }
    $parent.Controls.Add($b)
    $b
}

function New-Field([string]$caption, [int]$y, [int]$w, $parent) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $caption; $l.AutoSize = $true; $l.Location = New-Object System.Drawing.Point(12, $y)
    $t = New-Object System.Windows.Forms.TextBox
    $t.SetBounds(12, ($y + 22), $w, 26)
    $parent.Controls.AddRange(@($l, $t))
    $t
}

function New-Dialog([string]$title, [int]$height) {
    $d = New-Object System.Windows.Forms.Form
    $d.Text = $title; $d.Font = $form.Font; $d.ClientSize = New-Object System.Drawing.Size(460, $height)
    $d.FormBorderStyle = 'FixedDialog'; $d.MaximizeBox = $false; $d.MinimizeBox = $false; $d.StartPosition = 'CenterParent'
    $d.ShowIcon = $false
    $d.Add_Load({ Set-Theme $this; Complete-DarkWindow $this })
    $d
}

function Add-OkCancel($d) {
    $y = $d.ClientSize.Height - 46
    $ok = New-Button 'OK' 252 $y 95 34 $d $null
    $cancel = New-Button 'Cancel' 353 $y 95 34 $d $null
    $ok.DialogResult = 'OK'; $cancel.DialogResult = 'Cancel'
    $d.AcceptButton = $ok; $d.CancelButton = $cancel
}

# One line of text; $null when cancelled.
function Read-Text([string]$title, [string]$caption, [string]$value, [switch]$Secret) {
    $d = New-Dialog $title 115
    $box = New-Field $caption 10 436 $d
    $box.UseSystemPasswordChar = [bool]$Secret
    $box.Text = $value
    Add-OkCancel $d
    if ($d.ShowDialog($form) -eq 'OK') { $box.Text.Trim() } else { $null }
}

function Add-Category {
    $name = Read-Text 'New category' 'Name:' ''
    if (-not $name) { return }
    $n = $tree.Nodes.Add($name)
    $tree.SelectedNode = $n
    Save-Config
    Add-Project
}

function Add-Project {
    $node = $tree.SelectedNode
    if (-not $node) { [void](Show-Message 'Create or select a category first.'); return }
    $category = if ($node.Level -eq 0) { $node } else { $node.Parent }

    $d = New-Dialog "New project in '$($category.Text)'" 303
    $name = New-Field 'Name:' 10 436 $d
    $folder = New-Field 'Folder (created if missing; or browse to an existing one):' 68 340 $d
    $repo = New-Field 'GitHub repo to download into it (optional, owner/name or link):' 126 436 $d
    $purpose = New-Field 'What is it for? (goes into its CLAUDE.md, optional)' 184 436 $d
    $script:autoFolder = ''
    $name.Add_TextChanged({
        # Follow the name until the folder is edited by hand.
        if ($folder.Text -eq $script:autoFolder) {
            $safe = ($name.Text -replace '[\\/:*?"<>|]', '').Trim().TrimEnd('.')
            $script:autoFolder = if ($safe) { Join-Path $ProjectRoot $safe } else { '' }
            $folder.Text = $script:autoFolder
        }
    })
    [void](New-Button 'Browse...' 358 89 90 28 $d {
        $pick = New-Object System.Windows.Forms.FolderBrowserDialog
        $pick.SelectedPath = $env:USERPROFILE
        if ($pick.ShowDialog() -eq 'OK') {
            $folder.Text = $pick.SelectedPath
            if (-not $name.Text) { $name.Text = Split-Path $pick.SelectedPath -Leaf }
        }
    })
    Add-OkCancel $d
    if ($d.ShowDialog($form) -ne 'OK') { return }
    if (-not $name.Text.Trim() -or -not $folder.Text.Trim()) { [void](Show-Message 'A name and a folder are both needed.'); return }
    New-Project $category $name.Text.Trim() $folder.Text.Trim() $purpose.Text.Trim() $repo.Text.Trim()
}

function New-Project($category, [string]$name, [string]$dir, [string]$purpose, [string]$repoText) {
    $project = [ordered]@{ name = $name; path = '' }
    try {
        if (-not [IO.Path]::IsPathRooted($dir)) { throw 'Give the full folder path, such as C:\...' }
        $dir = [IO.Path]::GetFullPath($dir).TrimEnd('\')
        $project.path = Compress-ProjectPath $dir
        if ($repoText) {
            $repoName = ConvertTo-RepoName $repoText
            if (-not $repoName) { throw "'$repoText' is not a GitHub repo. Write it as owner/name." }
            $project.repo = $repoName
            if (-not (Test-HasFiles $dir)) { if (-not (Invoke-Clone $repoName $dir)) { return } }
            elseif (-not (Test-Path -LiteralPath (Join-Path $dir '.git'))) {
                throw "The folder already has files and is not a copy of $repoName.`nPick a new or empty folder, or leave the repo empty and link it later."
            }
        } else {
            New-Item -ItemType Directory -Force -Path $dir -ErrorAction Stop | Out-Null
            $md = Join-Path $dir 'CLAUDE.md'
            if (-not (Test-Path -LiteralPath $md)) {
                if (-not $purpose) { $purpose = '(describe what this project is for)' }
                [IO.File]::WriteAllText($md, "# $name`r`n`r`nPurpose: $purpose`r`n`r`nRules:`r`n- What we learn and decide goes into the wiki (see the CLAUDE.md at the top of the repo), not into this folder's notes or global memory. Give this project a page in wiki\projects\ if it has none yet.`r`n")
            }
        }
    } catch { [void](Show-Message "Could not create the project:`n$($_.Exception.Message)" 'OK' 'Warning'); return }
    $tree.SelectedNode = Add-ProjectNode $category $project
    Save-Config
}

# Link a project to a GitHub repo: download it into an empty folder, or put the folder on GitHub as a new private repo.
function Set-ProjectRepo {
    $p = Get-Project $tree.SelectedNode
    if (-not $p) { [void](Show-Message 'Select a project first.'); return }
    $dir = Expand-ProjectPath $p.path
    $suggest = [string]$p.repo
    if (-not $suggest) {
        $login = (Invoke-Gh $AppRoot @('api', 'user', '--jq', '.login')).Out
        $slug = ((Split-Path $dir -Leaf) -replace '[^A-Za-z0-9_.-]+', '-').Trim('-').ToLower()
        if ($login) { $suggest = "$login/$slug" }
    }
    $text = Read-Text 'Link to a GitHub repo' 'GitHub repo (owner/name or link; empty to unlink):' $suggest
    if ($null -eq $text) { return }
    if (-not $text) {
        if ($p.Contains('repo')) { $p.Remove('repo'); Save-Config; Update-Buttons }
        return
    }
    $repoName = ConvertTo-RepoName $text
    if (-not $repoName) { [void](Show-Message "'$text' is not a GitHub repo. Write it as owner/name." 'OK' 'Warning'); return }

    $form.Cursor = 'WaitCursor'
    $exists = (Invoke-Gh $AppRoot @('repo', 'view', $repoName, '--json', 'name')).Code -eq 0
    $form.Cursor = 'Default'
    $isClone = Test-Path -LiteralPath (Join-Path $dir '.git')
    if (-not (Test-HasFiles $dir)) {
        if (-not $exists) { [void](Show-Message "$repoName was not found on GitHub (or this account cannot see it)." 'OK' 'Warning'); return }
        if (-not (Invoke-Clone $repoName $dir)) { return }
    } elseif ($exists -and -not $isClone) {
        [void](Show-Message "The folder already has files and is not a copy of $repoName, so it cannot be linked.`n`nPick an empty folder for it, or a new repo name to put this folder on GitHub." 'OK' 'Warning')
        return
    } elseif ($exists) {
        if ((Invoke-Git $dir @('remote', 'get-url', 'origin')).Code -ne 0) {
            [void](Invoke-Git $dir @('remote', 'add', 'origin', "https://github.com/$repoName.git"))
        }
    } else {
        $q = "$repoName does not exist on GitHub yet.`n`nCreate it as a private repo and upload this folder to it?`n$dir"
        if ((Show-Message $q 'YesNo' 'Question') -ne 'Yes') { return }
        $form.Cursor = 'WaitCursor'
        try {
            if (-not $isClone) {
                [void](Invoke-Git $dir @('init', '-q', '-b', 'main'))
                [void](Invoke-Git $dir @('add', '-A'))
                [void](Invoke-Git $dir @('commit', '-q', '-m', 'First version'))
            }
            $r = Invoke-Gh $dir @('repo', 'create', $repoName, '--private', '--source', $dir, '--remote', 'origin', '--push')
        } finally { $form.Cursor = 'Default' }
        if ($r.Code -ne 0) { [void](Show-Message "Could not create ${repoName}:`n$($r.Err)" 'OK' 'Warning'); return }
    }
    $p.repo = $repoName
    Save-Config
    Update-Buttons
}

function Switch-HistorySync {
    $p = Get-Project $tree.SelectedNode
    if (-not $p) { return }
    if ($p.syncHistory -eq $false) { $p.Remove('syncHistory') } else { $p.syncHistory = $false }
    Save-Config
    Update-Buttons
}

function Rename-Selected {
    $n = $tree.SelectedNode
    if (-not $n) { return }
    $name = Read-Text 'Rename (the folder keeps its name)' 'Name:' $n.Text
    if ($name) { $n.Text = $name; Save-Config }
}

function Remove-Selected {
    $n = $tree.SelectedNode
    if (-not $n) { return }
    if ($n.Level -eq 0) {
        $q = "Remove the category '$($n.Text)' and its $($n.Nodes.Count) project(s) from the list?`n`nNo folders or files are deleted."
        if ((Show-Message $q 'YesNo' 'Question') -ne 'Yes') { return }
        $n.Remove(); Save-Config
    } else {
        $dir = Get-NodeDir $n
        if ((Show-Message "Remove '$($n.Text)' from the list (on every computer)?" 'YesNo' 'Question') -ne 'Yes') { return }
        $n.Remove(); Save-Config
        if ((Test-Recyclable $dir) -and (Show-Message "Also move its folder to the Recycle Bin?`n$dir`n`nNo keeps the folder and its files." 'YesNo' 'Warning') -eq 'Yes') {
            try { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($dir, 'OnlyErrorDialogs', 'SendToRecycleBin') }
            catch { [void](Show-Message "Could not move the folder:`n$($_.Exception.Message)" 'OK' 'Warning') }
        }
    }
    Update-Buttons
}

function Move-Selected([int]$step) {
    $n = $tree.SelectedNode
    if (-not $n) { return }
    # Assign inside each branch: "$list = if ..." would copy the collection into a fixed-size array.
    if ($n.Level -eq 0) { $list = $tree.Nodes } else { $list = $n.Parent.Nodes }
    $to = $n.Index + $step
    if ($to -lt 0 -or $to -ge $list.Count) { return }
    $n.Remove(); $list.Insert($to, $n); $tree.SelectedNode = $n
    Save-Config
}

# ---------- syncing with GitHub (in the background) ----------
$script:syncProc = $null
$script:syncAgain = $false
$script:syncStarted = [DateTime]::MinValue
$script:syncDetails = 'No sync yet.'
$syncResultFile = Join-Path $env:TEMP "claude-projects-sync-$PID.json"

function Start-Sync {
    if ($quietRun) { return }
    if ($script:syncProc -and -not $script:syncProc.HasExited) { $script:syncAgain = $true; return }
    Remove-Item -LiteralPath $syncResultFile -ErrorAction SilentlyContinue
    $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe'
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $AppRoot 'Sync.ps1')`" -Quiet -ResultFile `"$syncResultFile`""
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    try { $script:syncProc = [System.Diagnostics.Process]::Start($psi) }
    catch { Set-SyncStatus "Sync could not start" $true $_.Exception.Message; return }
    $script:syncStarted = Get-Date
    Set-SyncStatus 'Syncing with GitHub...' $false $script:syncDetails
    $btnSync.Enabled = $false
    $syncWatch.Start()
}

# The last sync of this window, and what the background sync (the scheduled task, Sync-Task.ps1) last said.
function Show-SyncDetails {
    $background = try { Get-SyncTaskLine } catch { '' }
    [void](Show-Message (($script:syncDetails, $background | Where-Object { $_ }) -join "`n`n"))
}

# The background sync of this computer, on or off (the user's choice is kept in local.json: syncTask).
function Switch-BackgroundSync {
    try {
        if (Test-SyncTask) { [void](Update-SyncTask -Remove); $settings.syncTask = 'off' }
        else { [void](Update-SyncTask); $settings.syncTask = $SyncTaskVersion }
        Save-Local
    } catch { [void](Show-Message "The background sync could not be changed: $($_.Exception.Message)") }
}

function Set-SyncStatus([string]$text, [bool]$bad, [string]$details) {
    $syncLabel.Text = $text
    $syncLabel.ForeColor = if ($bad) { $Theme.Bad } else { $Theme.Muted }
    $syncDot.ForeColor = if ($bad) { $Theme.Bad } elseif ($text -like 'Syncing*') { $Theme.Accent } else { $Theme.Good }
    $script:syncDetails = $details
}

# What the sync brought goes into the memory, without holding up the window.
function Start-Indexing {
    if (-not (Test-Brain)) { return }
    $psi = New-Object System.Diagnostics.ProcessStartInfo $NodeExe
    $psi.Arguments = "`"$BrainFile`" index"; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    try { [void][System.Diagnostics.Process]::Start($psi) } catch { }
}

function Complete-Sync {
    $btnSync.Enabled = $true
    $result = $null
    try { $result = Get-Content -LiteralPath $syncResultFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { }
    Remove-Item -LiteralPath $syncResultFile -ErrorAction SilentlyContinue
    $when = (Get-Date).ToString('HH:mm')
    if (-not $result) {
        Set-SyncStatus 'Sync failed (click for details)' $true "The sync stopped without a result. See sync.log in:`n$AppRoot"
    } else {
        $lines = @($result.notes) + @($result.problems | ForEach-Object { "Problem: $_" }) | Where-Object { $_ }
        $details = "Last sync: $when`n`n" + $(if ($lines) { $lines -join "`n" } else { 'Everything was already in step.' })
        if (@($result.problems).Count) { Set-SyncStatus "Sync at ${when}: $(@($result.problems).Count) problem(s), click" $true $details }
        else { Set-SyncStatus "Synced with GitHub at $when" $false $details }
        if ($result.listChanged) {
            try { Import-Tree (Read-Config) ([string](Get-Project $tree.SelectedNode).path) }
            catch { Set-SyncStatus 'Project list from GitHub is unreadable, click' $true $_.Exception.Message }
        }
    }
    Start-Indexing
    Update-Buttons
    if ($script:syncAgain) { $script:syncAgain = $false; Start-Sync }
}

# ---------- the start ----------
# What can wait until the window is there: the list of agy's models, shortcuts, the background sync.
function Start-Housekeeping {
    if ($quietRun) { return }
    Update-AgyModels
    # Shortcuts: replaces those of the day this app was called Company, and once per computer renews both.
    try {
        if ($settings.shortcuts -ne '5') { [void](Update-AppShortcuts -Refresh); $settings.shortcuts = '5'; Save-LocalSettings $settings }
        else { [void](Update-AppShortcuts) }
    } catch { }
    # Background sync: registered once per computer, and again when the task is gone or its
    # version changed; 'off' is the user's choice (Settings) and is left alone.
    try {
        if ($settings.syncTask -ne 'off' -and ($settings.syncTask -ne $SyncTaskVersion -or -not (Test-SyncTask))) {
            $firstTime = -not $settings.syncTask
            [void](Update-SyncTask)
            $settings.syncTask = $SyncTaskVersion; Save-LocalSettings $settings
            if ($firstTime) { [void](Show-AppNotice "${AppName}: background sync is on" 'This computer now syncs with GitHub every 5 minutes, also while this app is closed. Switch it off in the app under Settings.') }
        }
    } catch { }
}

if ($isGlass) {
    . (Join-Path $PSScriptRoot 'Page.ps1')
    Import-Tree $config $settings.last
    Update-ChatCache
    if ($NoRun) { return }
    if ($Snapshot) { Save-GlassPicture $Snapshot $SnapshotOf; return }
    Add-TrayIcon
    Set-LauncherHotkey $false; Set-AutoKey
    try { Update-Running } catch { }
    Send-State
    $runWatch.Start(); $syncEvery.Start()
    $later = New-Object System.Windows.Forms.Timer
    $later.Interval = 2500
    $later.Add_Tick({ $later.Stop(); Start-Housekeeping; if ($glass.Visible) { Update-All } })
    $later.Start()
    if (-not $glass.Failed) { [System.Windows.Forms.Application]::Run() }
    if ($glass.Failed) { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Classic" }
    return
}

. (Join-Path $PSScriptRoot 'Classic.ps1')
Update-ChatCache
Import-Tree $config $settings.last
Start-Housekeeping
$form.ActiveControl = $tree
if (-not $quietRun) { $syncEvery.Start() }

if ($Snapshot -and $SnapshotOf -eq 'agent') { [void](Select-Agent 'New session' 'General' $settings.agent $settings.model $false -SnapshotFile $Snapshot); return }
if ($Snapshot -and $SnapshotOf -eq 'chats') { [void](Show-Chats '' $Snapshot $SnapshotSearch); return }
if ($Snapshot) {
    # For checking the layout: a picture of the window without showing it on screen.
    Save-Picture $form $Snapshot
    return
}
if (-not $NoShow) { [void]$form.ShowDialog() }
