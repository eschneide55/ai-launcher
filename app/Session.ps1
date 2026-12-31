# One session with an AI in a terminal tab, started by the launcher or the office:
# get the project's latest from GitHub, run the session, and when it exits send the changes and the chat back.
# -Tool: claude (Claude Code), codex, agy (Google Antigravity) or deepseek (Claude Code on DeepSeek's service, with the
# user's own key). A new session starts with a briefing from the memory (brain.mjs, brief); with -Handoff <chat> it gets
# the record of a chat instead, whichever AI that was with, and goes on from there. -NoBrief starts without either.
# -Tool codex runs Codex (ChatGPT plan) instead: it reads AGENTS.md, and CLAUDE.md where a folder has no AGENTS.md.
# With -Desktop it opens the session in the Claude desktop app instead and closes; the launcher's own syncs
# then send the chat.
# With -Browser the session runs in this tab as always, with Remote Control on, and opens at claude.ai/code in the browser:
# files, slides and sync work as in the terminal, for as long as the tab stays open.
# With -Account <n> it runs on that account of the AI (Accounts.ps1); without it on the computer's own sign-in. When that plan runs out in the
# middle and another account has room, the same chat goes on there, with the same model, in this tab (Plan-Full.ps1).
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
param(
    [Parameter(Mandatory = $true)][string]$Dir,
    [ValidateSet('new', 'continue', 'resume', 'teleport')][string]$Mode = 'new',
    [string]$Model = '',
    [switch]$Desktop,
    [switch]$Browser,
    [string]$Session = '',   # with -Mode resume: the chat to open (its id); without it the AI shows its own list
    [string]$Agent = '',     # run as this role (HQ: a file in .claude\agents); terminal only
    [ValidateSet('claude', 'codex', 'agy', 'deepseek')][string]$Tool = 'claude',
    [string]$Handoff = '',      # a new session that goes on with this chat (its ref or id in the memory)
    [string]$Task = '',         # does what this file says (also with -Mode resume)
    [string]$Look = '',         # a file with paths, one per line: Claude may read these without asking (files dropped on the launcher)
    [int]$Account = 0,          # which account of this AI (0 = the computer's own sign-in)
    [switch]$NoBrief,
    [string]$Skills = '',       # skills for this chat (folders of app\skills, with commas between them); '=' in front: only these, not those of the project
    [string]$PromptFile = '',   # start with this file's text as the first message, with any AI (also with -Mode resume)
    [switch]$DryRun   # only print the claude command
)
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Accounts.ps1')
$settings = Read-LocalSettings   # (the names of the accounts)
$sync = Join-Path $AppRoot 'Sync.ps1'

Set-Location -LiteralPath $Dir
$project = $null
try { $project = Get-ConfigProjects (Read-Config) | Where-Object { Test-SamePath (Expand-ProjectPath $_.path) $Dir } | Select-Object -First 1 } catch { }
$toolName = @{ claude = 'Claude'; codex = 'Codex'; agy = 'agy'; deepseek = 'DeepSeek' }[$Tool]
if ($project) { $Host.UI.RawUI.WindowTitle = "$toolName - $($project.name)" }
if ($Agent) { $Host.UI.RawUI.WindowTitle = "Company - $Agent ($toolName)" }

# What a new session is told at the start, as a file in .brain\start: the briefing, or the record of the chat it goes on
# with. Every AI finds `brain` (app\bin) on its path to look up more.
$env:Path = (Join-Path $AppRoot 'bin') + ';' + $env:Path
$startFile = ''
# The skills: those given now, those this chat had before (Claude Code does not keep what it was told at the start), those of the project.
$skillsOf = { param($id) if ($id -match '^[0-9a-f-]{36}$') { Join-Path $KeyDir "skills\$id.txt" } }
$onlyThese = $Skills.StartsWith('=')                                       # chosen one by one: then those of the project do not come by themselves
$skillIds = @($Skills.TrimStart('=') -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($Mode -eq 'resume' -and $Session -and (& $skillsOf $Session)) { try { $skillIds += @([IO.File]::ReadAllText((& $skillsOf $Session)) -split ',') } catch { } }
if ($project -and -not $Agent -and -not $onlyThese) { $skillIds += @($project.skills | Where-Object { $_ }) }
$skillIds = @($skillIds | Where-Object { $_ } | Select-Object -Unique)
$skillText = if ($Agent) { '' } else { Get-SkillText $skillIds }
function Save-ChatSkills([string]$id) { $f = & $skillsOf $id; if ($f -and $skillText -and -not $DryRun) { try { [void][IO.Directory]::CreateDirectory((Split-Path $f)); [IO.File]::WriteAllText($f, ($skillIds -join ',')) } catch { } } }
function New-StartFile {
    $dirStart = Join-Path $RepoRoot '.brain\start'
    if ($Agent -or $Mode -ne 'new' -or ($NoBrief -and -not $Handoff)) {
        if (-not $skillText -or $Mode -notin 'new', 'resume') { return '' }
        [void][IO.Directory]::CreateDirectory($dirStart); $f = Join-Path $dirStart ((Get-Date).ToString('yyyyMMdd-HHmmss') + "-$PID.md"); [IO.File]::WriteAllText($f, $skillText); return $f
    }
    [void][IO.Directory]::CreateDirectory($dirStart)
    Get-ChildItem -LiteralPath $dirStart -File | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-3) } | Remove-Item -Force -ErrorAction SilentlyContinue
    $f = Join-Path $dirStart ((Get-Date).ToString('yyyyMMdd-HHmmss') + "-$PID.md")
    [void](Invoke-Brain @('index'))
    $r = if ($Handoff) { Invoke-Brain @('handoff', $Handoff, '--out', $f) } else { Invoke-Brain @('brief', '--dir', $Dir, '--out', $f) }
    if ($r.Code -eq 0 -and (Test-Path -LiteralPath $f)) { if ($skillText) { [IO.File]::AppendAllText($f, "`n$skillText") }; return $f }
    Write-Host "Started without $(if ($Handoff) { 'the old chat' } else { 'a briefing' }): $($r.Err)" -ForegroundColor Yellow
    ''
}
function Sync-Before {
    if ($DryRun) { return }
    Write-Host 'Getting the latest from GitHub...' -ForegroundColor DarkGray
    try { & $sync -Only $Dir } catch { Write-Host "Sync failed: $($_.Exception.Message)" -ForegroundColor Yellow }
    Write-Host ''
}
function Sync-After {
    Clear-RunningSession
    Write-Host ''
    Write-Host 'Sending changes and this chat to GitHub...' -ForegroundColor DarkGray
    try { & $sync -Only $Dir } catch { Write-Host "Sync failed: $($_.Exception.Message)" -ForegroundColor Yellow }
    [void](Invoke-Brain @('index'))
    Write-Host 'Done. You can close this tab.' -ForegroundColor DarkGray
}
if (-not $DryRun -and -not $Agent -and $Tool -ne 'claude') { Set-RunningSession $Tool $Dir $Session $(if ($Tool -eq 'codex') { Get-CodexHome $Account }) }   # the launcher shows it as open
# Windows PowerShell hands an argument with quotes in it to a program in pieces unless they are escaped.
function ConvertTo-Safe([string]$t) { ($t -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1' }
$doTask = if ($Task) { "Read $Task and do what it says." } elseif ($PromptFile -and (Test-Path -LiteralPath $PromptFile)) {
    $t = [IO.File]::ReadAllText($PromptFile).Trim()
    if ($t.Length -gt 8000) { "Read $PromptFile and do what it says." } else { ConvertTo-Safe $t }
} else { '' }
# An old chat of Codex or agy is told of new skills in a message; Claude and DeepSeek get them beside the chat.
if ($Mode -eq 'resume' -and $Skills.TrimStart('=') -and $skillText -and $Tool -in 'codex', 'agy') { $doTask = (ConvertTo-Safe "From now on this chat has these skills.`n$skillText") + $(if ($doTask) { "`n$doTask" } else { "`nSay in one line that you have them." }) }
$goOn = 'Go on with the chat that was handed over to you (its record is in your instructions).' + $(if ($doTask) { " $doTask" })

# ---------- the plan ran out: the same chat goes on with another account ----------
# Plan-Full.ps1 finds out (for Claude as a hook of the session, for Codex from the guard below) and writes $moveFile: { to, session, ... }.
# The guard ends the AI in this tab when that file is there; the loops below then start it again on the other account.
$moveFile = Join-Path $KeyDir "moves\$PID.json"
$env:AI_LAUNCHER_SESSION = "$PID"; $env:AI_LAUNCHER_ACCOUNT = "$Account"
$canMove = -not $DryRun -and -not $Agent -and -not $Desktop -and $Tool -in 'claude', 'codex' -and $Account -gt 0 -and @(Get-AccountNumbers $Tool).Count -gt 1 -and (Get-AccountChoice $Tool).auto
function Start-Guard {
    if (-not $canMove) { return $null }
    Remove-Item -LiteralPath $moveFile -Force -ErrorAction SilentlyContinue
    $g = [powershell]::Create()
    [void]$g.AddScript({
        param($file, $me, $tool, $planFull)
        while ($true) {
            Start-Sleep -Milliseconds 700
            if ($tool -eq 'codex') { & $planFull -Codex $me }   # comes back when it has written the file
            if (Test-Path -LiteralPath $file) {
                Start-Sleep -Milliseconds 900   # the AI finishes writing its line about the limit
                foreach ($p in @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $me" | Where-Object { $_.Name -in 'claude.exe', 'cswap.exe', 'node.exe', 'cmd.exe' })) { & taskkill.exe /PID $p.ProcessId /T /F 2>&1 | Out-Null }
                return
            }
        }
    }).AddArgument($moveFile).AddArgument($PID).AddArgument($Tool).AddArgument((Join-Path $PSScriptRoot 'Plan-Full.ps1'))
    [void]$g.BeginInvoke(); $g
}
# Ends the guard and gives what it found: the account to go on with. $null: the session ended by itself.
function Stop-Guard($g) {
    if (-not $g) { return $null }
    try { [void]$g.BeginStop($null, $null) } catch { }
    if (-not (Test-Path -LiteralPath $moveFile)) { return $null }
    try { $m = [IO.File]::ReadAllText($moveFile) | ConvertFrom-Json } catch { $m = $null }
    Remove-Item -LiteralPath $moveFile -Force -ErrorAction SilentlyContinue
    if (-not $m -or -not $m.session) { return $null }
    # The AI was ended in the middle of its picture: normal screen, cursor, no mouse, no paste marks, no key reports.
    $esc = [char]27; [Console]::Write("$esc[?1049l$esc[?25h$esc[?1000l$esc[?1002l$esc[?1003l$esc[?1006l$esc[?1004l$esc[?2004l$esc[?2031l$esc[?9001l$esc[<u$esc[>4;0m$esc[0m`r`n")
    $script:Account = [int]$m.to; $env:AI_LAUNCHER_ACCOUNT = "$($m.to)"
    $line = "$(Get-AccountName $Tool ([int]$m.from)) is full. This chat goes on with $(Get-AccountName $Tool ([int]$m.to)), same model."
    Write-Host $line -ForegroundColor Cyan
    Send-Note "$toolName goes on with another plan" $line
    $m
}
$goOnThere = 'Go on where you stopped. The plan ran out in the middle, and this chat now runs on another account with the same model.'

if ($Tool -eq 'codex' -and -not $Agent) {
    # Codex takes the start text and the rule that a folder's CLAUDE.md counts as its AGENTS.md from a profile file
    # (codex -p <name> reads ~\.codex\<name>.config.toml on top of the user's own settings, which stay as they are).
    Sync-Before
    $startFile = New-StartFile
    $profileName = 'ai-launcher-' + ((Get-HistoryKey (Compress-ProjectPath $Dir)).ToLower() -replace '-+', '-').Trim('-')
    $toml = "# Made by the AI Launcher (app\Session.ps1) at each start.`nproject_doc_fallback_filenames = ['CLAUDE.md']`n"
    if ($startFile) { $toml += "developer_instructions = '''`n" + [IO.File]::ReadAllText($startFile).Replace("'''", "' ' '") + "'''`n" }
    $wasHome = $env:CODEX_HOME; $baseToml = $toml; $effort = ''
  for ($turn = 0; $turn -lt 9; $turn++) {
    $toml = $baseToml; $env:CODEX_HOME = $wasHome; $codexHome = Get-CodexHome $Account
    if ($Mode -eq 'resume' -and $Session -and $Account -le 1 -and -not $DryRun -and @(Get-AccountNumbers 'codex').Count -gt 1) { Copy-CodexChat $Session 1 }
    if ($Account -gt 1) {
        # A further account has a folder without the user's own settings and rules: they go along in the profile.
        $mine = Get-CodexOwnSettings $Account; $rules = ''
        try { $rules = [IO.File]::ReadAllText((Join-Path $env:USERPROFILE '.codex\AGENTS.md')).Trim() } catch { }
        if ($rules -and $rules.Length -lt 20000) {
            $said = if ($startFile) { [IO.File]::ReadAllText($startFile) } else { '' }
            $toml = "# Made by the AI Launcher (app\Session.ps1) at each start.`nproject_doc_fallback_filenames = ['CLAUDE.md']`ndeveloper_instructions = '''`n" + "$rules`n`n$said".Replace("'''", "' ' '") + "'''`n"
        }
        $toml += (@($mine.top) + @($mine.rest) -join "`n") + "`n"
        if (-not $DryRun) { if ($Mode -eq 'resume' -and $Session) { Copy-CodexChat $Session $Account }; $env:CODEX_HOME = $codexHome }   # (in this order: with CODEX_HOME set, account 1 would be looked for there)
    }
    if (-not $DryRun -and (Test-Path -LiteralPath $codexHome)) { [IO.File]::WriteAllText((Join-Path $codexHome "$profileName.config.toml"), $toml) }
    $a = @('--search', '-p', $profileName)
    if ($Model) { $a += @('-m', $Model) }
    if ($effort) { $a += @('-c', "model_reasoning_effort=$effort") }
    switch ($Mode) {
        'continue' { $a = @('resume', '--last') + $a }
        'resume' { $a = @('resume') + $(if ($Session) { @($Session) }) + $a }
        'teleport' { Write-Host 'Cloud sessions are a Claude feature; starting a new Codex session.' -ForegroundColor Yellow }
    }
    if ($turn) { $a += $goOnThere } elseif ($Handoff -and $startFile) { $a += $goOn } elseif ($doTask) { $a += $doTask }
    if ($DryRun) { $(if ($Account -gt 1) { "[CODEX_HOME=$codexHome] " }) + 'codex ' + (($a | ForEach-Object { Format-Argument $_ }) -join ' '); return }
    $js = Get-AgentExe 'codex'
    if ($turn) { Set-RunningSession 'codex' $Dir $Session $codexHome }
    $guard = Start-Guard
    if ($js) { & $NodeExe $js @a } else { Write-Host 'Codex is not installed on this computer: npm install -g @openai/codex, then codex login.' -ForegroundColor Red }
    $move = Stop-Guard $guard
    if (-not $move) { break }
    $Mode = 'resume'; $Session = [string]$move.session; if ($move.model) { $Model = [string]$move.model }; if ($move.effort) { $effort = [string]$move.effort }
  }
    $env:CODEX_HOME = $wasHome
    Sync-After
    return
}

if ($Tool -eq 'agy') {
    Sync-Before
    $startFile = New-StartFile
    $a = @(); $wasSsh = $env:SSH_CONNECTION
    if ($Account -gt 1) { $a += "--gemini_dir=$(Get-AccountDir 'agy' $Account)" }
    if ($Model) { $a += @('--model', $Model) }
    switch ($Mode) {
        'continue' { $a += '--continue' }
        'resume' { if ($Session) { $a += @('--conversation', $Session) } else { $a += '--continue' } }
    }
    # agy has no place for a start text, so its first message tells it to read the file.
    if ($skillText) { $a += @('--add-dir', $SkillsDir) }
    if ($startFile -and $Mode -ne 'new') { $startFile = '' }              # (an old chat was told above)
    if ($startFile) {
        $a += @('--add-dir', (Split-Path $startFile))
        $a += @('-i', $(if ($Handoff) { "Read $startFile and go on with the chat it records. $doTask".Trim() } elseif ($doTask) { "Read $startFile and CLAUDE.md in this folder (your briefing and the rules here). Then: $doTask" } else { "Read $startFile and CLAUDE.md in this folder (your briefing and the rules here), then say in one line that you are ready." }))
    }
    if ($doTask -and -not $startFile) { $a += @($(if ($Task) { '--add-dir'; Split-Path $Task }), '-i', $doTask) | ForEach-Object { $_ } }
    if ($DryRun) { 'agy ' + (($a | ForEach-Object { Format-Argument $_ }) -join ' '); return }
    $exe = Get-AgentExe 'agy'
    if ($Account -gt 1) { $env:SSH_CONNECTION = $GoogleOverSsh }   # then it keeps to the sign-in in that folder
    if ($exe) { & $exe @a } else { Write-Host 'agy (Google Antigravity) is not installed on this computer. In the launcher: Settings > Set up this computer.' -ForegroundColor Red }
    $env:SSH_CONNECTION = $wasSsh
    Sync-After
    return
}

if ($Tool -eq 'codex') {
    # A role of the company on Codex (the office starts these). Codex: new, continue the last session in this folder, or pick one; --search turns on web search. Codex reads
    # AGENTS.md; with the fallback it also reads a folder's CLAUDE.md (tested 2026-12-19), so the workspace rules apply.
    $codexArgs = @('--search', '-c', "project_doc_fallback_filenames=['CLAUDE.md']")
    if ($Model) { $codexArgs += @('-m', $Model) }
    switch ($Mode) {
        'continue' { $codexArgs = @('resume', '--last') + $codexArgs }
        'resume' { $codexArgs = @('resume') + $codexArgs }
        'teleport' { Write-Host 'Cloud sessions are a Claude feature; starting a new Codex session.' -ForegroundColor Yellow }
    }
    if ($Agent -and $Mode -eq 'new') {
        $codexArgs += "You are the Company role $Agent. Read .claude/agents/$Agent.md (your role) and CLAUDE.md (the company rules), then say in one line that you are ready and wait for the Chef."
    }
    $js = Join-Path $env:APPDATA 'npm\node_modules\@openai\codex\bin\codex.js'
    $node = Get-Command node.exe -ErrorAction SilentlyContinue
    $nodeExe = if ($node) { $node.Source } else { Join-Path $env:ProgramFiles 'nodejs\node.exe' }
    if ($DryRun) { 'codex ' + (($codexArgs | ForEach-Object { Format-Argument $_ }) -join ' '); return }
    Write-Host 'Getting the latest from GitHub...' -ForegroundColor DarkGray
    try { & $sync -Only $Dir } catch { Write-Host "Sync failed: $($_.Exception.Message)" -ForegroundColor Yellow }
    Write-Host ''
    if ((Test-Path -LiteralPath $js) -and (Test-Path -LiteralPath $nodeExe)) { & $nodeExe $js @codexArgs }
    else { Write-Host 'Codex is not installed on this computer: npm install -g @openai/codex, then codex login.' -ForegroundColor Red }
    Write-Host ''
    Write-Host 'Sending changes to GitHub...' -ForegroundColor DarkGray
    try { & $sync -Only $Dir } catch { Write-Host "Sync failed: $($_.Exception.Message)" -ForegroundColor Yellow }
    Write-Host 'Done. You can close this tab. (Codex keeps this chat in ~\.codex\sessions on this computer.)' -ForegroundColor DarkGray
    return
}

# DeepSeek answers through Claude Code (Get-DeepSeekVars): set for this tab only and taken back when the session ends.
if ($Tool -eq 'deepseek') {
    $Desktop = $false; $Browser = $false   # both need Claude's own service
    if (-not $Model) { $Model = 'deepseek-flash[1m]' }
    $key = Get-SealedKey (Get-KeyName $Account)
    if (-not $key -and -not $DryRun) { Write-Host 'No DeepSeek key on this computer yet. In the launcher: Accounts and plans, DeepSeek.' -ForegroundColor Red; Clear-RunningSession; return }
    $dsVars = Get-DeepSeekVars $Account $Model
    foreach ($v in $dsVars.Keys) { Set-Item "Env:$v" $dsVars[$v] }
}

# The arguments without how the chat was started (new, --continue, --resume <id>) and without the model, which the chat keeps.
function Remove-StartArgs([string[]]$list) {
    for ($i = 0; $i -lt $list.Count; $i++) {
        if ($list[$i] -in '--continue', '--teleport') { continue }
        if ($list[$i] -eq '--resume') { if ($i + 1 -lt $list.Count -and $list[$i + 1] -notlike '--*') { $i++ }; continue }
        if ($list[$i] -in '--model', '--session-id') { $i++; continue }
        $list[$i]
    }
}
$claudeArgs = @()
if ($Desktop) { $claudeArgs += '--desktop' }
elseif ($Browser) {
    # Named after the project until the first message; then Claude Code titles it by what it is about.
    $prefix = if ($project) { $project.name } else { Split-Path $Dir -Leaf }
    $claudeArgs += @('--remote-control', '--remote-control-session-name-prefix', ($prefix -replace '[^A-Za-z0-9]+', '-').Trim('-'))
}
switch ($Mode) {
    'continue' { $claudeArgs += '--continue' }
    'resume' { $claudeArgs += '--resume'; if ($Session) { $claudeArgs += $Session } }
    'teleport' { $claudeArgs += '--teleport' }   # pick a cloud session from claude.ai/code and continue it here
}
# The desktop app takes neither a model nor extra folders from the command line.
if ($Model -and -not $Desktop) { $claudeArgs += @('--model', $Model) }
if ($Agent -and -not $Desktop) { $claudeArgs += @('--agent', $Agent) }
# Extra folders Claude may read without asking, such as course slides in Google Drive.
if ($project -and -not $Desktop) {
    foreach ($d in $project.extraDirs) {
        $e = Expand-ProjectPath $d
        if ($e -and (Test-Path -LiteralPath $e)) { $claudeArgs += @('--add-dir', $e) }
    }
}

if (-not $Agent -and -not $Desktop) {
    Sync-Before
    $startFile = New-StartFile
    $may = @(if (Test-Brain) { 'Bash(brain:*)' })                        # looking things up in the memory needs no question
    if ($Look -and (Test-Path -LiteralPath $Look)) {                      # nor does reading exactly the files the user handed over
        foreach ($f in [IO.File]::ReadAllLines($Look)) { if ($f -match '^([A-Za-z]):\\(.+)$' -and $f -notmatch '[(),*?\[\]{}!]') { $may += "Read(//$($Matches[1].ToLower())/$($Matches[2].Replace('\', '/').TrimEnd('/'))$(if (Test-Path -LiteralPath $f -PathType Container) { '/**' }))" } }
    }
    if ($skillText -and $SkillsDir -match '^([A-Za-z]):\\(.+)$') { $may += "Read(//$($Matches[1].ToLower())/$($Matches[2].Replace('\', '/'))/**)" }
    if ($may) { $claudeArgs += "--allowedTools=$($may -join ',')" }
    if ($canMove) {
        # A hook for this session only: Claude Code calls it when a turn ends because the plan is full. The user's own hooks stay.
        $hook = @{ type = 'command'; command = 'powershell.exe'; args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'Plan-Full.ps1')); timeout = 90 }
        $hookFile = Join-Path $KeyDir 'session-settings.json'
        [IO.File]::WriteAllText($hookFile, (ConvertTo-Json -Depth 8 -InputObject @{ hooks = @{ StopFailure = @(@{ matcher = 'rate_limit|billing_error'; hooks = @($hook) }) } }))
        $claudeArgs += @('--settings', $hookFile)
    }
    if ($skillText -and $Mode -eq 'new' -and -not $Browser) { $Session = [guid]::NewGuid().ToString(); $claudeArgs += @('--session-id', $Session) }   # so that it has them again when it goes on another day
    if ($Session) { Save-ChatSkills $Session }
    $keepArgs = @($claudeArgs)                                             # what stays the same when the chat changes the account
    if ($startFile) { $claudeArgs += @('--append-system-prompt-file', $startFile) }
    if ($startFile -and $Handoff) { $claudeArgs += $goOn } elseif ($doTask) { $claudeArgs += $doTask }
}
elseif ($doTask -and -not $Desktop -and $Mode -eq 'new') { $claudeArgs += $doTask }
# Another Claude account: cswap starts Claude Code as that one, in this tab only (the computer's own sign-in, when it is that one, directly).
$cswap = if ($Account -gt 0 -and $Tool -eq 'claude' -and -not $Desktop -and -not $Agent) { Find-Cswap } else { '' }
if ($DryRun) { $(if ($cswap) { "cswap run $Account -- " } else { 'claude ' }) + (($claudeArgs | ForEach-Object { Format-Argument $_ }) -join ' '); return }

if ($Agent -or $Desktop) { Sync-Before }

# The Claude Code installer does not always put its folder on the PATH.
if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { $env:Path += ';' + (Join-Path $env:USERPROFILE '.local\bin') }
$global:LASTEXITCODE = 1
if ($Browser -and -not $Desktop -and (Get-Command claude -ErrorAction SilentlyContinue)) {
    Write-Host 'Opening in the browser. Claude runs in this tab: keep it open, and end the session with /exit.' -ForegroundColor DarkGray
    # A job, because this tab is busy with the session: it waits for the session's address and opens it.
    [void](Start-Job -ArgumentList (Join-Path $PSScriptRoot 'Common.ps1'), $Dir, ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()) -ScriptBlock {
        param($common, $dir, $since)
        . $common
        Start-Process (Get-BrowserLink $dir $since)
    })
}
if ($Browser -and $cswap) { Write-Host "This session runs on $(Get-AccountName 'claude' $Account): the browser has to be signed in to claude.ai with the same account." -ForegroundColor DarkGray }
if (Get-Command claude -ErrorAction SilentlyContinue) {
    for ($turn = 0; $turn -lt 9; $turn++) {
        if ($cswap -and $canMove -and $NodeExe) { [void](Invoke-Tool $NodeExe @($AccountReader, 'trust', $Dir, "$Account")) }
        $guard = Start-Guard
        if ($cswap) { & $cswap run $Account '--' @claudeArgs } else { & claude @claudeArgs }
        $move = Stop-Guard $guard
        if (-not $move) { break }
        # The same chat again: Claude Code keeps its model; effort and permission mode are told, as they belong to the session that ended.
        $claudeArgs = @('--resume', [string]$move.session) + @(Remove-StartArgs $keepArgs)
        if ($move.effort) { $claudeArgs += @('--effort', [string]$move.effort) }
        if ($move.mode -in 'acceptEdits', 'auto', 'plan', 'default') { $claudeArgs += @('--permission-mode', [string]$move.mode) }
        if ($skillText) { $f = Join-Path $RepoRoot ".brain\start\skills-$PID.md"; [IO.File]::WriteAllText($f, $skillText); $claudeArgs += @('--append-system-prompt-file', $f) }
        $claudeArgs += $goOnThere
    }
}
else { Write-Host 'Claude Code is not installed on this computer. Run Install.ps1 in the app folder.' -ForegroundColor Red }
$code = $LASTEXITCODE
if ($Tool -eq 'deepseek') { foreach ($v in $dsVars.Keys) { Remove-Item "Env:$v" -ErrorAction SilentlyContinue } }

if ($Desktop) {
    if ($code -eq 0) { Start-Sleep -Seconds 2; exit 0 }
    Write-Host ''
    Write-Host 'The Claude desktop app did not open. Check that:' -ForegroundColor Yellow
    Write-Host '  - the app is installed (https://claude.com/download)'
    Write-Host '  - Claude Code is signed in and up to date: run  claude auth login  and  claude update'
    Write-Host 'Or choose Browser or CLI at the top of the AI Launcher.'
    [void](Read-Host 'Press Enter to close')
    exit 0
}

Sync-After
