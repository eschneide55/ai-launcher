# Shared by Claude-Launcher.ps1, Session.ps1, Sync.ps1 and Install.ps1 (dot-sourced).
# Keep every .ps1 here ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.

$AppRoot = $PSScriptRoot                               # <repo>\app
$RepoRoot = Split-Path $AppRoot                       # the repo (~\Claude): wiki, raw sources, project folders
$ConfigFile = Join-Path $AppRoot 'projects.json'      # the project list, the same on every computer
$LocalFile = Join-Path $AppRoot 'local.json'          # this computer only: chosen model, last project, terminal or desktop app
$HistoryDir = Join-Path $RepoRoot 'raw\chats'         # the repo ai-chats: compact chat history of all computers
$ClaudeHome = Join-Path $env:USERPROFILE '.claude'
$ProjectRoot = $RepoRoot
$AppName = 'AI Launcher'                              # the launcher ('Claude Projects' until 2026-12-27)
$OldAppName = 'Claude Projects'                       # its old shortcuts are replaced; the sync task keeps its old name
$KeyDir = Join-Path $env:LOCALAPPDATA 'AI-Launcher'   # this computer and this Windows user only: sealed keys
$CompanyName = 'Company'                             # the agent company (HQ) and its own app, the Office

# ---------- paths ----------
# projects.json writes paths inside the user folder as ~\..., so the list works whatever the Windows user name.
function Expand-ProjectPath([string]$path) {
    if ($path -eq '~') { return $env:USERPROFILE }
    if ($path -match '^~[\\/]') { return Join-Path $env:USERPROFILE $path.Substring(2) }
    $path
}

function Compress-ProjectPath([string]$path) {
    $full = $path.TrimEnd('\')
    $userHome = $env:USERPROFILE.TrimEnd('\')
    if ($full -ieq $userHome) { return '~' }
    if ($full.StartsWith("$userHome\", [StringComparison]::OrdinalIgnoreCase)) { return '~\' + $full.Substring($userHome.Length + 1) }
    $full
}

function Test-SamePath([string]$a, [string]$b) { $a.TrimEnd('\') -ieq $b.TrimEnd('\') }

function Test-InsidePath([string]$dir, [string]$root) {
    $d = $dir.TrimEnd('\'); $r = $root.TrimEnd('\')
    ($d -ieq $r) -or $d.StartsWith("$r\", [StringComparison]::OrdinalIgnoreCase)
}

function Test-HasFiles([string]$dir) {
    (Test-Path -LiteralPath $dir) -and [bool](Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Select-Object -First 1)
}

# Claude Code keeps each folder's sessions and memory under a name made from the folder's full path.
function Get-DataDir([string]$dir) { Join-Path $ClaudeHome ('projects\' + ($dir -replace '[^A-Za-z0-9]', '-')) }

# The same project's folder in raw\chats, named from the ~ path so that every computer agrees.
function Get-HistoryKey([string]$portablePath) {
    $p = $portablePath
    if ($p -match '^~[\\/]') { $p = $p.Substring(2) } elseif ($p -eq '~') { $p = 'home' }
    $p -replace '[^A-Za-z0-9]', '-'
}

# ---------- project list ----------
function Read-Config { Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }

# ---------- skills (app\skills\<id>\SKILL.md; the tab Skills: Know.ps1) ----------
$SkillsDir = Join-Path $AppRoot 'skills'
function Get-SkillHead([string]$text) {
    $h = @{}; if ($text -match '(?s)\A(?:\uFEFF)?---\r?\n(.*?)\r?\n---') { foreach ($m in [regex]::Matches($Matches[1], '(?m)^([a-z_-]+):[ \t]*(.*?)[ \t]*\r?$')) { $h[$m.Groups[1].Value] = $m.Groups[2].Value.Trim('"', "'") } }
    foreach ($k in 'name', 'title', 'description', 'from', 'licence', 'checked') { if (-not $h[$k]) { $h[$k] = '' } }; $h
}
# What a chat is told of its skills: a line each. It reads the page itself only when the work calls for it, so an unused skill costs about 50 tokens.
function Get-SkillText([string[]]$ids) {
    $l = @(foreach ($id in @($ids | Where-Object { $_ -match '^[a-z0-9-]+$' } | Select-Object -Unique)) { $f = Join-Path $SkillsDir "$id\SKILL.md"; if (Test-Path -LiteralPath $f) { $h = Get-SkillHead ([IO.File]::ReadAllText($f)); "- $($h.title): $($h.description) -> $f" } })
    if ($l.Count) { "## Skills for this chat`n`nThe user gave this chat know-how for certain work. When the work fits one, read its file first and follow it; leave the others unread.`n$($l -join "`n")`n" } else { '' }
}

function Get-ConfigProjects($config) { foreach ($c in $config.categories) { foreach ($p in $c.projects) { $p } } }

# A project from projects.json as an ordered dictionary: name and path first, any other field kept as it is.
function ConvertTo-ProjectRecord($p) {
    $h = [ordered]@{ name = [string]$p.name; path = [string]$p.path }
    foreach ($prop in $p.PSObject.Properties) { if ($prop.Name -notin @('name', 'path')) { $h[$prop.Name] = $prop.Value } }
    $h
}

# The project linked to a GitHub repo whose folder holds $dir (the project itself, or a folder inside it).
# A folder inside this repo (~\Claude) without a repo of its own belongs to this repo: then the result is a
# stand-in with main = $true.
function Find-RepoProject($projects, [string]$dir) {
    $own = $null
    foreach ($p in $projects) { if ($p.repo -and (Test-InsidePath $dir (Expand-ProjectPath $p.path)) -and (-not $own -or $p.path.Length -gt $own.path.Length)) { $own = $p } }
    if ($own) { return $own }
    if ((Test-InsidePath $dir $RepoRoot) -and (Get-MainRepo)) {
        [pscustomobject]@{ name = 'Claude workspace'; path = (Compress-ProjectPath $RepoRoot); repo = (Get-MainRepo); main = $true }
    }
}

# owner/name of this repo on GitHub, looked up once.
$script:mainRepo = $null
function Get-MainRepo {
    if ($null -eq $script:mainRepo) {
        $script:mainRepo = ''
        $url = (Invoke-Git $RepoRoot @('remote', 'get-url', 'origin')).Out
        if ($url) { $n = ConvertTo-RepoName $url; if ($n) { $script:mainRepo = $n } }
    }
    $script:mainRepo
}

# Categories as @{ name; projects = ordered dictionaries }. One line per project keeps changes small,
# so edits made on two computers merge without clashing.
function ConvertTo-ConfigJson($categories) {
    $nl = "`r`n"
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('{' + $nl + '  "categories": [' + $nl)
    $cats = @($categories)
    for ($i = 0; $i -lt $cats.Count; $i++) {
        $projects = @($cats[$i].projects)
        [void]$sb.Append('    {' + $nl + '      "name": ' + (ConvertTo-Json -InputObject ([string]$cats[$i].name) -Compress) + ',' + $nl + '      "projects": [')
        for ($j = 0; $j -lt $projects.Count; $j++) {
            [void]$sb.Append($nl + '        ' + (ConvertTo-Json -InputObject $projects[$j] -Compress -Depth 5))
            if ($j -lt $projects.Count - 1) { [void]$sb.Append(',') } else { [void]$sb.Append($nl + '      ') }
        }
        [void]$sb.Append(']' + $nl + '    }')
        if ($i -lt $cats.Count - 1) { [void]$sb.Append(',') }
        [void]$sb.Append($nl)
    }
    [void]$sb.Append('  ]' + $nl + '}' + $nl)
    $sb.ToString()
}

function Save-ConfigFile([string]$json) {
    [void]($json | ConvertFrom-Json -ErrorAction Stop)   # never write a list that cannot be read back
    if (Test-Path -LiteralPath $ConfigFile) { Copy-Item -LiteralPath $ConfigFile -Destination "$ConfigFile.bak" -Force }
    [IO.File]::WriteAllText($ConfigFile, $json)   # UTF-8 without BOM
}

function Read-LocalSettings {
    # app: where Claude opens: 'browser', 'desktop' or 'terminal' ('' = not chosen yet: terminal). shortcuts: version of the shortcuts made here.
    # officeServer: where the office runs (an ssh host; '' = on this PC), read by Office-Server.ps1 (2026-12-20).
    # syncTask: version of the background sync task registered here, or 'off' (Update-SyncTask, 2026-12-21).
    # agent and model: the AI last chosen in the New session window (2026-12-27).
    # The glass window (2026-12-30): hotkey ('' = Ctrl+Alt+L, 'off'), tray ('off' = closing ends the app), calm ('on' = nothing moves), trayTold (the notice was shown).
    # clear: 'off' = the window is not see-through. accounts: per AI the account in use, whether it changes by itself, names (Accounts.ps1, 2026-12-31).
    # notify: 'off' = no notice when a chat is done (Watch.ps1). autoKey: the hotkey of Auto ('' = Ctrl+Alt+J, 'off'); speak: 'off' = Auto only writes (Auto.ps1).
    # starts: per project what its last new session ran on (agent, model, account, brief), offered again as "same as last time". asked: who was asked last (Ask.ps1).
    $s = [ordered]@{ model = 'Default'; last = ''; app = ''; shortcuts = ''; officeServer = ''; syncTask = ''; agent = 'claude'; hotkey = ''; tray = ''; calm = ''; clear = ''; trayTold = ''; notify = ''; autoKey = ''; speak = ''; asked = ''; accounts = @{}; starts = @{} }
    try {
        $j = Get-Content -LiteralPath $LocalFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        foreach ($k in @('model', 'last', 'app', 'shortcuts', 'officeServer', 'syncTask', 'agent', 'hotkey', 'tray', 'calm', 'clear', 'trayTold', 'notify', 'autoKey', 'speak', 'asked')) { if ($j.$k) { $s[$k] = [string]$j.$k } }
        if ($j.accounts) {
            foreach ($p in $j.accounts.PSObject.Properties) {
                $names = @{}; if ($p.Value.names) { foreach ($x in $p.Value.names.PSObject.Properties) { $names[$x.Name] = [string]$x.Value } }
                $s.accounts[$p.Name] = @{ use = [int]$p.Value.use; auto = $p.Value.auto -ne $false; names = $names }
            }
        }
        if ($j.starts) { foreach ($p in $j.starts.PSObject.Properties) { $s.starts[$p.Name] = @{ agent = [string]$p.Value.agent; model = [string]$p.Value.model; account = [int]$p.Value.account; brief = $p.Value.brief -ne $false } } }
    } catch { }
    $s
}

function Save-LocalSettings($s) { [IO.File]::WriteAllText($LocalFile, (ConvertTo-Json -InputObject $s -Depth 6)) }

# The claude.ai/code address of the Remote Control session started in $dir since $sinceMs (Unix time in ms). Claude Code notes the id in its
# record of the running session (seen in 2.1.358, 2026-12-30; not documented), so without it this gives the list of sessions instead.
# Where Claude Code keeps those records: the user's own folder, and one for each further account (cswap run, Accounts.ps1).
function Get-ClaudeRecordDirs {
    Join-Path $ClaudeHome 'sessions'
    Get-ChildItem -LiteralPath (Join-Path $env:USERPROFILE '.claude-swap-backup\sessions') -Directory -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'sessions' }
}
function Get-BrowserLink([string]$dir, [long]$sinceMs, [int]$seconds = 60, [string[]]$records = @(Get-ClaudeRecordDirs)) {
    $until = (Get-Date).AddSeconds($seconds)
    do {
        foreach ($f in @(@($records | Where-Object { Test-Path -LiteralPath $_ }) | ForEach-Object { Get-ChildItem -LiteralPath $_ -Filter *.json -File -ErrorAction SilentlyContinue } | Sort-Object LastWriteTime -Descending)) {
            try { $j = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json -ErrorAction Stop } catch { continue }   # just being written
            if ([long]$j.startedAt -ge $sinceMs -and $j.bridgeSessionId -match '^[A-Za-z0-9_-]+$' -and (Test-SamePath ([string]$j.cwd) $dir)) { return "https://claude.ai/code/$($j.bridgeSessionId)" }
        }
        if ((Get-Date) -lt $until) { Start-Sleep -Milliseconds 500 }
    } while ((Get-Date) -lt $until)
    'https://claude.ai/code'
}

# ---------- which AIs are at work ----------
# Claude Code keeps a record of every running session (~\.claude\sessions, with 'status': busy, waiting (for a permission) or idle; seen in
# 2.1.358, not documented). For the other AIs Session.ps1 leaves one of its own here. Codex writes down when a turn starts and ends, so its
# state is known too; agy does not say whether it works or waits, so it counts as open.
$RunningDir = Join-Path $KeyDir 'running'
function Set-RunningSession([string]$tool, [string]$dir, [string]$id = '', [string]$codexHome = '') {
    try { [void][IO.Directory]::CreateDirectory($RunningDir); [IO.File]::WriteAllText((Join-Path $RunningDir "$PID.json"), (ConvertTo-Json @{ pid = $PID; tool = $tool; dir = $dir; id = $id; home = $codexHome; at = [DateTime]::UtcNow.ToString('o') })) } catch { }
}
# The end of a file (or its start): a chat can have a hundred megabytes, and the AI is still writing it.
function Read-Piece([string]$file, [int]$bytes, [switch]$Start) {
    $s = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
    try { $n = [int][Math]::Min($bytes, $s.Length); if (-not $Start) { [void]$s.Seek(-$n, 'End') }; $b = New-Object byte[] $n; $got = $s.Read($b, 0, $n); [Text.Encoding]::UTF8.GetString($b, 0, $got) } finally { $s.Dispose() }
}
# The file a running Codex session writes: that of its chat, or the first one made in this folder since the start.
$script:codexFiles = @{}
function Find-CodexFile($r) {
    $key = "$($r.pid)|$($r.at)"; if ($script:codexFiles[$key]) { return $script:codexFiles[$key] }
    if (-not $r.home) { return '' }
    $root = Join-Path ([string]$r.home) 'sessions'; $since = ([datetime]$r.at).ToUniversalTime(); $found = $null
    if ($r.id) { $found = Get-ChildItem -LiteralPath $root -Filter "rollout-*$($r.id).jsonl" -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1 }
    else {
        foreach ($day in @($since.ToLocalTime().Date; (Get-Date).Date) | Select-Object -Unique) {
            foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $root $day.ToString('yyyy\\MM\\dd')) -Filter 'rollout-*.jsonl' -File -ErrorAction SilentlyContinue | Where-Object { $_.CreationTimeUtc -ge $since.AddSeconds(-2) } | Sort-Object CreationTimeUtc)) {
                try { $m = ((Read-Piece $f.FullName 60000 -Start) -split "`n")[0]; if ($m -match '"originator":"codex_exec"' -or $m -match '"subagent"' -or $m -notmatch '"cwd":"((?:[^"\\]|\\.)*)"') { continue }; if (Test-SamePath ($Matches[1] -replace '\\\\', '\') ([string]$r.dir)) { $found = $f; break } } catch { }
            }
            if ($found) { break }
        }
    }
    if ($found) { $script:codexFiles[$key] = $found.FullName; $found.FullName } else { '' }
}
function Get-CodexState($r) {
    $f = Find-CodexFile $r; if (-not $f) { return @{ id = [string]$r.id; status = 'idle'; file = '' } }
    $id = if ([IO.Path]::GetFileNameWithoutExtension($f) -match '([0-9a-f]{8}-[0-9a-f-]{27})$') { $Matches[1] } else { [string]$r.id }
    $on = $false; try { $m = [regex]::Matches((Read-Piece $f 300000), '"type":"event_msg","payload":\{"type":"(task_started|task_complete|turn_aborted)"'); if ($m.Count) { $on = $m[$m.Count - 1].Groups[1].Value -eq 'task_started' } } catch { }
    @{ id = $id; status = $(if ($on) { 'busy' } else { 'idle' }); file = $f }
}
# Something the user should hear of, from a session in a terminal tab: the launcher shows it (Watch.ps1).
function Send-Note([string]$title, [string]$text) {
    try { $d = Join-Path $KeyDir 'notes'; [void][IO.Directory]::CreateDirectory($d); $f = Join-Path $d "$([guid]::NewGuid().ToString('N')).json"; [IO.File]::WriteAllText("$f.new", (ConvertTo-Json @{ title = $title; text = $text })); [IO.File]::Move("$f.new", $f) } catch { }
}
function Clear-RunningSession { Remove-Item -LiteralPath (Join-Path $RunningDir "$PID.json") -Force -ErrorAction SilentlyContinue }
function Read-Records([string]$dir) {
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter *.json -File -ErrorAction SilentlyContinue)) { try { [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json -ErrorAction Stop } catch { } }   # one may just be being written
}
# @{ agent; dir; status = busy | waiting | idle; name; id (of its chat); file; prompted (Unix ms of the last question) } for each.
# $claudeRecords and $ownRecords: other folders, for tests.
function Get-RunningSessions([string[]]$claudeRecords = @(Get-ClaudeRecordDirs), [string]$ownRecords = $RunningDir) {
    $own = @(foreach ($r in @(Read-Records $ownRecords)) {
        $p = Get-Process -Id ([int]$r.pid) -ErrorAction SilentlyContinue
        if ($p -and $p.StartTime.ToUniversalTime() -le ([datetime]$r.at).ToUniversalTime()) { $r } else { Remove-Item -LiteralPath (Join-Path $ownRecords "$($r.pid).json") -Force -ErrorAction SilentlyContinue }
    })
    foreach ($r in @($claudeRecords | ForEach-Object { Read-Records $_ })) {
        if ($r.kind -ne 'interactive' -or -not $r.cwd -or -not (Get-Process -Id ([int]$r.pid) -ErrorAction SilentlyContinue)) { continue }
        $deep = $own | Where-Object { $_.tool -eq 'deepseek' -and (Test-SamePath ([string]$_.dir) ([string]$r.cwd)) }   # DeepSeek runs inside Claude Code
        @{ agent = $(if ($deep) { 'deepseek' } else { 'claude' }); dir = [string]$r.cwd; status = $(if ($r.status -in 'busy', 'waiting') { [string]$r.status } else { 'idle' }); name = [string]$r.name; id = [string]$r.sessionId; file = ''; prompted = [long]$r.promptedAt }
    }
    foreach ($r in $own) {
        if ($r.tool -eq 'codex') { $c = Get-CodexState $r; @{ agent = 'codex'; dir = [string]$r.dir; status = $c.status; name = ''; id = $c.id; file = $c.file; prompted = 0 } }
        elseif ($r.tool -eq 'agy') { @{ agent = 'agy'; dir = [string]$r.dir; status = 'idle'; name = ''; id = [string]$r.id; file = ''; prompted = 0 } }
    }
}

# 'owner/name', a github.com link or a git URL -> 'owner/name'; anything else -> $null.
function ConvertTo-RepoName([string]$text) {
    $t = ([string]$text).Trim()
    if ($t -match '^(?:https?://github\.com/|git@github\.com:)?([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+?)(?:\.git)?/?$') { return "$($Matches[1])/$($Matches[2])" }
    $null
}

# ---------- emergency stop ----------
# Sync.ps1 and Update-ThisPC.ps1 set $script:pauseFile (HQ\PAUSED); everything else leaves it empty.
function Assert-NotPaused {
    if ($script:pauseFile -and (Test-Path -LiteralPath $script:pauseFile)) { throw "PAUSED ($($script:pauseFile) exists): stopped, nothing further was done." }
}

# ---------- safety: unresolved work, backups, results ----------
# A git that was cut off (power, a crash) leaves its locks, and every later one stops at them. They go when they are ten minutes old and no git
# lives that was there when they were written, so nobody holds them any more. (HQ\scripts\Runner-Git.ps1 does the same on the server.)
function Clear-OldLocks([string]$gitDir) {
    $before = [datetime]::UtcNow.AddMinutes(-10)
    $locks = @(@(Get-ChildItem -LiteralPath $gitDir -Filter '*.lock' -File -Force -ErrorAction SilentlyContinue) +
        @(Get-ChildItem -LiteralPath (Join-Path $gitDir 'refs') -Filter '*.lock' -File -Recurse -Force -ErrorAction SilentlyContinue) | Where-Object { $_.LastWriteTimeUtc -le $before })
    foreach ($l in $locks) {
        $held = @(Get-Process -Name 'git' -ErrorAction SilentlyContinue | Where-Object { $q = $_; try { $q.StartTime.ToUniversalTime() -le $l.LastWriteTimeUtc.AddSeconds(2) } catch { [bool](Get-Process -Id $q.Id -ErrorAction SilentlyContinue) } }).Count
        if ($held) { continue }
        Assert-NotPaused
        try { Remove-Item -LiteralPath $l.FullName -Force -ErrorAction Stop; $l.Name } catch { }
    }
}

# What such a git had written only half would be sent as our own work. Only while something from GitHub still waits to be merged: a file that
# merge brings, of which only the beginning is there, or beginning and end with a hole (NUL) between, goes back to how it was saved last, and
# the merge then brings it whole. Returns the names. Somebody may have made it look like that on purpose, so what stood in it is kept in $HalfKept.
$script:HalfKept = ''
function Repair-HalfWritten([string]$dir) {
    $plain = { param([string]$t) $t.Replace("`r", '').TrimEnd([char]0, [char]0xFFFD).Trim() }
    $done = @{}; $nul = [string][char]0
    $ref = (Invoke-Git $dir @('rev-parse', '--symbolic-full-name', '@{u}')).Out
    if (-not $ref) { return }
    $seen = @($ref) + @((Invoke-Git $dir @('log', '-g', '-n', '6', '--format=%H', $ref)).Out -split "`r?`n")   # it may have been fetched again since
    foreach ($c in @($seen | Where-Object { $_ } | Select-Object -Unique)) {
        if ((Invoke-Git $dir @('merge-base', '--is-ancestor', $c, 'HEAD')).Code -ne 1) { continue }   # that one is merged: what differs now is work done since
        foreach ($n in @((Invoke-Git $dir @('diff', '--name-only', '--no-renames', '-z', "HEAD...$c")).Out -split $nul | Where-Object { $_ })) {
            $f = Join-Path $dir $n
            if ($done[$n] -or -not (Test-Path -LiteralPath $f -PathType Leaf) -or (Get-Item -LiteralPath $f -Force).Length -gt 20MB) { continue }
            $r = Invoke-Git $dir @('cat-file', 'blob', "${c}:$n")
            if ($r.Code -ne 0) { continue }   # GitHub took this one away
            $there = & $plain $r.Out; $here = & $plain ([IO.File]::ReadAllText($f, [Text.Encoding]::UTF8))
            $head, $tail = $here, ''
            if ($here.Contains($nul) -and -not $there.Contains($nul)) { $head = & $plain $here.Substring(0, $here.IndexOf($nul)); $tail = $here.Substring($here.LastIndexOf($nul) + 1).TrimStart([char]0xFFFD) }
            if ($head.Length + $tail.Length -ge $there.Length -or -not $there.StartsWith($head, [StringComparison]::Ordinal) -or -not $there.EndsWith($tail, [StringComparison]::Ordinal)) { continue }
            $r = Invoke-Git $dir @('cat-file', 'blob', "HEAD:$n")
            if ($r.Code -eq 0 -and (& $plain $r.Out) -ceq $here) { continue }   # as it was saved last
            if (-not $script:HalfKept) { $script:HalfKept = Join-Path $env:LOCALAPPDATA "AI-Launcher\backup\half-written-$(Get-Date -Format 'yyyyMMdd-HHmmss')" }
            $k = Join-Path $script:HalfKept "$(Split-Path (Split-Path $dir) -Leaf)-$(Split-Path $dir -Leaf)/$n"
            try { New-Item -ItemType Directory -Force -Path (Split-Path $k) -ErrorAction Stop | Out-Null; Copy-Item -LiteralPath $f -Destination $k -Force -ErrorAction Stop } catch { continue }   # never without a copy
            if ($r.Code -ne 0) { Remove-Item -LiteralPath $f -Force }
            elseif ((Invoke-Git $dir @('checkout', '-q', 'HEAD', '--', $n)).Code -ne 0) { continue }
            $done[$n] = $true; $n
        }
    }
}

# A folder with a git repo of its own is only a pointer to git ("link"), and once it is one, each git add looks into that repo and starts what
# its settings name. A run can make one. So in the company's repos the sync never keeps a link: it is taken out of the index (this step looks into nothing), and
# the folder stays on this computer, unsent, until its .git is gone. Returns the folders.
function Remove-GitLinks([string]$dir) {
    foreach ($e in @((Invoke-Git $dir @('ls-files', '-s', '-z')).Out -split [string][char]0)) {
        if ($e -cmatch '^160000 \S+ \d\t(.+)$') { $n = $Matches[1]; if ((Invoke-Git $dir @('update-index', '--force-remove', '--', $n)).Code -eq 0) { $n } }
    }
}

# A repo inside HQ lies where the company's runs work. Its own settings can name programs that git starts (a filter, a merge or ssh command) and
# send it to another place, and the sync is no run that anybody watches. So it works there only if each setting is one of these and the repo
# goes where the project list says. '' = fine, else what is in the way. Read by a git that stands elsewhere.
$GitSettingsFine = '^(core\.(repositoryformatversion|filemode|bare|logallrefupdates|ignorecase|symlinks|precomposeunicode|autocrlf|eol|longpaths|fscache|quotepath)|' +
    'remote\..+\.(url|fetch|tagopt|prune)|branch\..+\.(remote|merge|rebase)|user\.(name|email)|pull\.(rebase|ff)|gc\.auto)$'
function Get-RepoAddress([string]$url) {   # git@github.com:o/n.git and https://github.com/o/n are the same place
    (($url.Trim() -replace '\\', '/') -replace '^(https://([^/@]+@)?|ssh://([^/@]+@)?|[^/@:]+@)', '' -replace '^([^/:]+):(?!/)', '$1/' -replace '(\.git)?/*$', '').ToLowerInvariant()
}
function Get-RepoSettingProblem([string]$dir, [string]$url) {
    $g = Join-Path $dir '.git'; $i = Get-Item -LiteralPath $g -Force -ErrorAction SilentlyContinue
    if (-not $i -or -not $i.PSIsContainer -or ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Test-Path -LiteralPath (Join-Path $g 'commondir'))) { return 'its .git points to another folder' }
    $r = Invoke-Git $AppRoot @('config', '--file', (Join-Path $g 'config'), '--no-includes', '--list', '-z')
    if ($r.Code -ne 0) { return "its settings cannot be read ($(Get-GitError $r))" }
    foreach ($e in @($r.Out -split [string][char]0 | Where-Object { $_ })) {
        $k, $v = $e -split "`n", 2
        if ($k -notmatch $GitSettingsFine) { return "the setting $k in $g\config can start a program or change where its files go" }
        if ($k -ceq 'remote.origin.url' -and (Get-RepoAddress $v) -cne (Get-RepoAddress $url)) { return "it sends to $v instead of $url" }
        if ($k -match '^branch\..+\.remote$' -and $v -cne 'origin') { return "the setting $k in $g\config sends it to $v" }
    }
    ''
}

# While one of the company's runs works, its guard puts back code that is changed by hand, unless the user says he is at it.
function Get-WorkshopHint([string]$dir) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'scripts\hq.sh'))) { return '' }
    ' (say sh scripts/hq.sh workshop 30 there first: while a run works, code that is changed by hand goes back)'
}

# '' when a repo can be committed and merged; otherwise what is wrong and how to get out. Changes nothing, but for what a git that was cut
# off left behind (the two above).
function Get-UnsafeState([string]$dir) {
    $gr = Invoke-Git $dir @('rev-parse', '--git-dir')
    $g = $gr.Out
    if ($gr.Code -ne 0 -or -not $g) { return "git cannot read $dir ($(Get-GitError $gr)). Nothing was changed; do not delete anything there, send this message to the architect" }
    if (-not [IO.Path]::IsPathRooted($g)) { $g = Join-Path $dir $g }
    foreach ($n in @('MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'rebase-merge', 'rebase-apply')) {
        if (Test-Path -LiteralPath (Join-Path $g $n)) { return "a merge, rebase, cherry-pick or revert is unfinished ($n). Finish it, or undo it with git -C `"$dir`" merge --abort (or rebase --abort), then sync again" }
    }
    if (@(Clear-OldLocks $g).Count) { $script:madeWhole = @($script:madeWhole) + @(Repair-HalfWritten $dir | ForEach-Object { Join-Path $dir $_ }) | Where-Object { $_ } }
    if (Test-Path -LiteralPath (Join-Path $g 'index.lock')) { return "index.lock exists: another git program is running or crashed. Close it, then delete $g\index.lock" }
    # A missing commit and a read error look alike from here, so no advice may remove anything (unpublished commits).
    $hd = Invoke-Git $dir @('rev-parse', '-q', '--verify', 'HEAD')
    if ($hd.Code -ne 0) { return "git finds no commit in $dir (an interrupted setup or a read error$(if ($hd.Err) { ': ' + (Get-GitError $hd) })). Nothing was changed; delete nothing there and send this message to the architect" }
    if ((Invoke-Git $dir @('symbolic-ref', '-q', 'HEAD')).Code -ne 0) { return 'it is not on a branch' }
    $u = Invoke-Git $dir @('ls-files', '-u')
    $staged = Invoke-Git $dir @('-c', 'core.quotepath=off', 'diff', '--cached', '--name-only')
    $unstaged = Invoke-Git $dir @('-c', 'core.quotepath=off', 'diff', '--name-only')
    if ($u.Code -ne 0 -or $staged.Code -ne 0 -or $unstaged.Code -ne 0) { return "git cannot read the state of $dir" }
    if ($u.Out) { return "there are unresolved conflicts. Edit the files, then git -C `"$dir`" add them and commit$(Get-WorkshopHint $dir)" }
    # Anything staged was put there by someone else or by an interrupted run: it is never committed or dropped for them.
    $names = @($staged.Out -split "`r?`n" | Where-Object { $_ })
    if ($names) {
        $changed = @($unstaged.Out -split "`r?`n")
        $what = if (@($names | Where-Object { $changed -contains $_ })) { 'staged and then changed again' } else { 'there are staged changes' }
        $list = (@($names | Select-Object -First 5) -join ', ') + $(if ($names.Count -gt 5) { " and $($names.Count - 5) more" })
        return "${what}: $list. Commit them, or unstage them (git -C `"$dir`" reset -q; the files themselves stay), then sync again"
    }
    ''
}

# A git question whose empty answer means something: a failed probe stops the run instead of looking like "nothing".
function Read-Git([string]$dir, [string[]]$arguments) {
    $r = Invoke-Git $dir $arguments
    if ($r.Code -ne 0) { throw "git $($arguments -join ' ') failed in $dir ($(Get-GitError $r))" }
    $r.Out
}

# After a failed merge: undo it, and say exactly what state is left. Nothing is undone while PAUSED.
function Undo-Merge([string]$dir) {
    $head = Join-Path $dir '.git\MERGE_HEAD'
    $hint = "git -C `"$dir`" merge --abort"
    if (-not (Test-Path -LiteralPath $head)) { return 'No merge was started; your commits and files are as before.' }
    if ($script:pauseFile -and (Test-Path -LiteralPath $script:pauseFile)) { return "The merge is left unfinished because of PAUSED. After the pause run: $hint" }
    $r = Invoke-Git $dir @('merge', '--abort')
    if ($r.Code -ne 0 -or (Test-Path -LiteralPath $head)) { return "The merge could NOT be undone ($(Get-GitError $r)). Run: $hint" }
    'The merge was undone; your commits and files are as before.'
}

# An adoption writes this note before it overwrites files and removes it only after success.
function Get-AdoptMarker([string]$dir) {
    $sha = [Security.Cryptography.SHA1]::Create()
    $id = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($dir.TrimEnd('\').ToLowerInvariant()))).Replace('-', '').Substring(0, 10)
    Join-Path $env:LOCALAPPDATA "AI-Launcher\backup\$(Split-Path $dir -Leaf)-$id.adopting"
}
function Get-AdoptState([string]$dir) {
    $m = Get-AdoptMarker $dir
    if (-not (Test-Path -LiteralPath $m)) { return '' }
    $keep = ([IO.File]::ReadAllText($m)).Trim()
    "an earlier adoption of $dir did not finish, so its files may be half replaced. The verified original is $keep. To go on, run: powershell -File app\Sync.ps1 -ResumeAdoption  (it first keeps a verified copy of the folder as it is now, then puts the original back and connects it again). Delete nothing by hand."
}

# Resume an interrupted adoption: first a verified copy of the folder as it is now (edits made since the interruption
# included), then the verified original from before the adoption is put back and the half-made connection removed, so
# the adoption can start again. Throws, before any overwrite, unless the new copy is complete. Returns the new copy.
function Resume-Adoption([string]$dir) {
    $m = Get-AdoptMarker $dir
    if (-not (Test-Path -LiteralPath $m)) { throw "no interrupted adoption of $dir" }
    $keep = ([IO.File]::ReadAllText($m)).Trim()
    if (-not (Test-Path -LiteralPath $keep) -or -not (Test-Path -LiteralPath "$keep.sha256")) { throw "the verified original $keep is missing" }
    Assert-NotPaused
    $now = Join-Path (Split-Path $m) ("{0}-resume-{1}-{2}" -f (Split-Path $dir -Leaf), (Get-Date -Format 'yyyyMMdd-HHmmss'), [guid]::NewGuid().ToString('N').Substring(0, 6))
    Copy-VerifiedBackup $dir $now
    # the original, checked against its own hash list before anything is overwritten
    $sums = @{}
    foreach ($line in [IO.File]::ReadAllLines("$keep.sha256")) { if ($line -match '^([0-9A-F]{64})  (.+)$') { $sums[$Matches[2]] = $Matches[1] } }
    foreach ($rel in $sums.Keys) {
        if ((Get-FileHash -LiteralPath (Join-Path $keep $rel) -Algorithm SHA256 -ErrorAction Stop).Hash -ne $sums[$rel]) { throw "the verified original $keep no longer matches its hash list ($rel); nothing was changed, the copy of now is $now" }
    }
    Assert-NotPaused
    $git = Join-Path $dir '.git'
    if (Test-Path -LiteralPath $git) { Remove-Item -LiteralPath $git -Recurse -Force -ErrorAction Stop }   # made by the adoption; kept in $now
    foreach ($rel in $sums.Keys) {
        $dst = Join-Path $dir $rel
        [void][IO.Directory]::CreateDirectory((Split-Path $dst))
        [IO.File]::Copy((Join-Path $keep $rel), $dst, $true)
    }
    Remove-Item -LiteralPath $m -Force
    $now
}

# '' when every .ps1 in $appDir is on the approved list ("<content id>  app/<name>.ps1"); otherwise what is not.
function Test-ApprovedFiles([string]$appDir, [string]$approvedFile) {
    if (-not (Test-Path -LiteralPath $approvedFile)) { return "the list of approved scripts is missing ($approvedFile)" }
    $t = @{}
    foreach ($line in Get-Content -LiteralPath $approvedFile) {
        if ($line -match '^\s*([0-9A-Fa-f]{64})\s+\*?(app/[\w.-]+\.ps1)\s*$') { $t[$Matches[2]] = $Matches[1].ToUpperInvariant() }
    }
    $bad = @(foreach ($f in Get-ChildItem -LiteralPath $appDir -Filter '*.ps1' -File) {
        if ((Get-ContentId ([IO.File]::ReadAllText($f.FullName))) -ne $t["app/$($f.Name)"]) { $f.Name }
    })
    if ($bad) { return "not the approved version: $($bad -join ', ')" }
    ''
}

# The content of a text file whatever line endings git checked it out with: SHA256 of the trimmed LF text.
function Get-ContentId([string]$text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $bytes = [Text.Encoding]::UTF8.GetBytes($text.TrimStart([char]0xFEFF).Replace("`r`n", "`n").Trim())
    [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')
}

# Copy a folder (hidden files too) and compare every file by SHA256; throws unless the copy is complete.
# The hashes are listed in <to>.sha256, next to the copy, so the copy can be restored as it is.
function Copy-VerifiedBackup([string]$from, [string]$to) {
    $root = (Get-Item -LiteralPath $from -Force -ErrorAction Stop).FullName.TrimEnd('\')
    if ((Test-Path -LiteralPath $to) -or (Test-Path -LiteralPath "$to.sha256")) { throw "the backup folder $to already exists; an earlier copy is never overwritten" }
    [void][IO.Directory]::CreateDirectory($to)
    $sums = New-Object System.Collections.Generic.List[string]
    foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -Force -ErrorAction Stop) {
        $rel = $f.FullName.Substring($root.Length + 1)
        $dst = Join-Path $to $rel
        if ($f.PSIsContainer) { [void][IO.Directory]::CreateDirectory($dst); continue }
        [void][IO.Directory]::CreateDirectory((Split-Path $dst))
        [IO.File]::Copy($f.FullName, $dst, $true)
        $h = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
        if ((Get-FileHash -LiteralPath $dst -Algorithm SHA256 -ErrorAction Stop).Hash -ne $h) { throw "the copy of $rel does not match" }
        $sums.Add("$h  $rel")
    }
    [IO.File]::WriteAllLines("$to.sha256", $sums.ToArray())
}

# '' only for a fresh, successful result of exactly this run of Sync.ps1 in this workspace, with exit code 0.
function Get-SyncVerdict([string]$file, [int]$code, [string]$run, [string]$workspace, [datetime]$since) {
    if (-not (Test-Path -LiteralPath $file)) { return "no result (exit code $code)" }
    try {
        $j = Get-Content -LiteralPath $file -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        if ($j -isnot [System.Management.Automation.PSCustomObject]) { throw 'not an object' }
        if (-not ($j.time -is [string] -or $j.time -is [datetime])) { throw 'no time' }
        $time = [datetime]$j.time
    } catch { return "unreadable result (exit code $code)" }
    if (-not ($j.run -is [string] -and $j.run -ceq $run -and $j.workspace -is [string] -and $j.workspace -eq $workspace)) { return 'the result belongs to another run or workspace' }
    if ($time -lt $since.AddSeconds(-2)) { return 'the result is older than the run' }
    if ($time -gt (Get-Date).AddSeconds(2)) { return 'the result is dated in the future' }
    if (-not ($j.ok -is [bool] -and $j.ok)) { return "failed: $(@($j.problems) -join '; ') (exit code $code)" }
    if ($j.problems -isnot [array] -or @($j.problems).Count) { return "the result says ok but lists problems: $(@($j.problems) -join '; ')" }
    if ($code -ne 0) { return "exit code $code" }
    ''
}

# ---------- git and gh ----------
# Inside Use-Once { ... } a fact about this computer is looked up only once. One lookup is quick, but what the window shows asks for some of them dozens of times.
$script:once = $null
function Use-Once([scriptblock]$work) { if ($null -ne $script:once) { return & $work }; $script:once = @{}; try { & $work } finally { $script:once = $null } }
function Get-Once([string]$onceKey, [scriptblock]$look) {
    if ($null -eq $script:once) { return & $look }
    if (-not $script:once.ContainsKey($onceKey)) { $script:once[$onceKey] = @(& $look) }
    $script:once[$onceKey]
}
function Find-Tool([string]$name, [string[]]$fallbacks) { Get-Once "tool $name" { Search-Tool $name $fallbacks } }
function Search-Tool([string]$name, [string[]]$fallbacks) {
    $c = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    foreach ($f in $fallbacks) { if (Test-Path -LiteralPath $f) { return $f } }
    $null
}

$GitExe = Find-Tool 'git.exe' @("$env:ProgramFiles\Git\cmd\git.exe")
$GhExe = Find-Tool 'gh.exe' @("$env:ProgramFiles\GitHub CLI\gh.exe")

# Quote one argument the way Windows programs split their command line.
function Format-Argument([string]$a) {
    if ($a -ne '' -and $a -notmatch '[\s"]') { return $a }
    '"' + (($a -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"'
}

# Run a program without a window and return its exit code and output. Never prompts: git and gh fail instead.
function Invoke-Tool([string]$exe, [string[]]$arguments, [string]$dir = $AppRoot) {
    if (-not $exe) { return [pscustomobject]@{ Code = -1; Out = ''; Err = 'not installed (run Install.ps1)' } }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = (@($arguments | ForEach-Object { Format-Argument $_ })) -join ' '
    $psi.WorkingDirectory = $dir
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $psi.EnvironmentVariables['GIT_TERMINAL_PROMPT'] = '0'
    $psi.EnvironmentVariables['GCM_INTERACTIVE'] = 'never'
    $psi.EnvironmentVariables['GH_PROMPT_DISABLED'] = '1'
    # What a repo's own folder could make git start by itself (hooks, a file watcher) is never started here: one of the company's runs may
    # have put it there. The folder of hooks is one that cannot exist on Windows. (A repo with Git LFS would need its hooks; none here has it.)
    $psi.EnvironmentVariables['GIT_CONFIG_COUNT'] = '3'
    $psi.EnvironmentVariables['GIT_CONFIG_KEY_0'] = 'core.hooksPath'; $psi.EnvironmentVariables['GIT_CONFIG_VALUE_0'] = '<off>'
    $psi.EnvironmentVariables['GIT_CONFIG_KEY_1'] = 'core.fsmonitor'; $psi.EnvironmentVariables['GIT_CONFIG_VALUE_1'] = 'false'
    $psi.EnvironmentVariables['GIT_CONFIG_KEY_2'] = 'diff.ignoreSubmodules'; $psi.EnvironmentVariables['GIT_CONFIG_VALUE_2'] = 'dirty'   # (a repo that lies in the repo has settings of its own: not looked into)
    # The folder given decides which repo is meant, never an inherited git setting.
    foreach ($n in 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_COMMON_DIR', 'GIT_OBJECT_DIRECTORY', 'GIT_NAMESPACE') { $psi.EnvironmentVariables.Remove($n) }
    try { $p = [System.Diagnostics.Process]::Start($psi) }
    catch { return [pscustomobject]@{ Code = -1; Out = ''; Err = $_.Exception.Message } }
    $err = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    [pscustomobject]@{ Code = $p.ExitCode; Out = $out.Trim(); Err = $err.Result.Trim() }
}

# Some routers now and then fail to look up github.com, so that error alone is retried (nothing was sent
# yet, so repeating is safe). After one command has used up its tries, this run counts as offline.
$script:gitOffline = $false
function Invoke-Git([string]$dir, [string[]]$arguments) {
    for ($try = 1; ; $try++) {
        Assert-NotPaused   # before every attempt, retries included
        $r = Invoke-Tool $GitExe $arguments $dir
        if ($r.Code -eq 0 -or $r.Err -notmatch 'Could not resolve host') { return $r }
        if ($script:gitOffline) { return $r }
        if ($try -ge 4) { $script:gitOffline = $true; return $r }
        Start-Sleep -Seconds 2
    }
}
function Invoke-Gh([string]$dir, [string[]]$arguments) { Invoke-Tool $GhExe $arguments $dir }

# ---------- the memory (app\brain) ----------
# One search index over the wiki and the chats of every AI, made by Node on this computer (brain\brain.mjs). Everything
# else works without it, so a missing Node or a failed call is an answer (Code <> 0), never an error.
$NodeExe = Find-Tool 'node.exe' @("$env:ProgramFiles\nodejs\node.exe")
$BrainFile = Join-Path $AppRoot 'brain\brain.mjs'
function Test-Brain { [bool]($NodeExe -and (Test-Path -LiteralPath $BrainFile)) }
function Invoke-Brain([string[]]$arguments) {
    if (-not (Test-Brain)) { return [pscustomobject]@{ Code = -1; Out = ''; Err = 'Node is not installed on this computer (Settings > Set up this computer)' } }
    Invoke-Tool $NodeExe (@($BrainFile) + $arguments)
}
function Read-Brain([string[]]$arguments) {   # the answer as objects; nothing when it failed
    $r = Invoke-Brain ($arguments + '--json')
    if ($r.Code -eq 0 -and $r.Out) { try { $j = ConvertFrom-Json $r.Out; $j } catch { } }   # ($j: a list comes out item by item)
}

# ---------- the AIs ----------
# How each AI is started is in Session.ps1, which models it offers in Claude-Launcher.ps1.
function Get-AgentExe([string]$agent) {
    switch ($agent) {
        'codex' { $f = Join-Path $env:APPDATA 'npm\node_modules\@openai\codex\bin\codex.js'; if ($NodeExe -and (Test-Path -LiteralPath $f)) { $f } }
        'agy' { Find-Tool 'agy.exe' @((Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe')) }
        default { $c = Find-Tool 'claude.exe' @((Join-Path $env:USERPROFILE '.local\bin\claude.exe')); if ($c) { $c } else { (Get-Command claude -ErrorAction SilentlyContinue | Select-Object -First 1).Source } }
    }
}
# A key is sealed by Windows for this user on this computer (DPAPI) and never written into the workspace.
function Get-SealedKey([string]$name) {
    try { (New-Object Net.NetworkCredential('', (ConvertTo-SecureString ([IO.File]::ReadAllText((Join-Path $KeyDir "$name.key"))).Trim() -ErrorAction Stop))).Password } catch { '' }
}
function Set-SealedKey([string]$name, [string]$key) {
    $f = Join-Path $KeyDir "$name.key"
    if (-not $key.Trim()) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue; return }
    [void][IO.Directory]::CreateDirectory($KeyDir)
    [IO.File]::WriteAllText($f, (ConvertFrom-SecureString (ConvertTo-SecureString $key.Trim() -AsPlainText -Force)))
}

# The line of git's output that says what went wrong.
function Get-GitError($r) {
    $lines = @((([string]$r.Err) + "`n" + ([string]$r.Out)) -split "`r?`n" | Where-Object { $_.Trim() })
    $main = $lines | Where-Object { $_ -match '^(fatal|error|CONFLICT|remote: error)' } | Select-Object -First 1
    if (-not $main) { $main = $lines | Select-Object -Last 1 }
    [string]$main
}

# ---------- shortcuts ----------
$AppIcon = 'logo\ai-launcher-orb.ico'                    # the launcher (2026-12-31, logo\make-ai-launcher.py)
$CompanyIcon = 'logo\company-showtime-5.ico'
# A shortcut that runs one of the app's scripts without a console window (conhost --headless).
function New-AppShortcut([string]$file, [string]$script = 'Claude-Launcher.ps1', [string]$scriptArgs = '',
                         [string]$icon = $AppIcon, [string]$description = $AppName) {
    New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut($file)
    $s.TargetPath = Join-Path $env:SystemRoot 'System32\conhost.exe'
    $s.Arguments = ("--headless powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$(Join-Path $AppRoot $script)`" $scriptArgs").TrimEnd()
    $s.WorkingDirectory = $AppRoot
    $s.IconLocation = (Join-Path $AppRoot $icon) + ',0'
    $s.Description = $description
    $s.Save()
}

# Two apps, two shortcuts, on the desktop and in the Start menu: AI Launcher (this launcher; 'Claude Projects' before) and
# Company (the company as a 3D campus, Office-Server.ps1; its icon since 2026-12-29: Showtime, logo\make-company.py).
# -Create makes both. -Refresh (once per computer, from the launcher) renews them where either exists. Shortcuts of the
# day the launcher was called Company ('Company Office', and 'Company' pointing at the launcher) are replaced.
# A shortcut with another icon than $AppIcon or $CompanyIcon gets the new one by itself, on every computer: the launcher and
# the background sync (Sync-Task.ps1) both call this. So a new logo needs only a new file name above.
function Update-ShortcutIcons {
    $pinned = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
    foreach ($dir in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'), $pinned)) {
        foreach ($a in @($AppName, 'Claude-Launcher.ps1', $AppIcon), @($CompanyName, 'Office-Server.ps1', $CompanyIcon)) {
            $file = Join-Path $dir "$($a[0]).lnk"; $want = Join-Path $AppRoot $a[2]
            if (-not (Test-Path -LiteralPath $file) -or -not (Test-Path -LiteralPath $want)) { continue }
            $s = (New-Object -ComObject WScript.Shell).CreateShortcut($file)
            if ($s.Arguments -like "*$($a[1])*" -and $s.IconLocation -ne "$want,0") { $s.IconLocation = "$want,0"; $s.Save(); $file }
        }
    }
}
function Update-AppShortcuts([switch]$Create, [switch]$Refresh) {
    $made = @()
    foreach ($dir in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))) {
        $main = Join-Path $dir "$AppName.lnk"
        $company = Join-Path $dir "$CompanyName.lnk"
        $old = Join-Path $dir "$CompanyName Office.lnk"
        $before = Join-Path $dir "$OldAppName.lnk"
        $hasOld = (Test-Path -LiteralPath $old) -or (Test-Path -LiteralPath $before)
        $any = (Test-Path -LiteralPath $main) -or (Test-Path -LiteralPath $company)
        if ($Create -or $hasOld -or ($Refresh -and $any)) {
            New-AppShortcut $main; $made += $main
            New-AppShortcut $company 'Office-Server.ps1' '-Open' $CompanyIcon "${CompanyName}: the agent company as a campus"
            $made += $company
        }
        foreach ($f in $old, $before) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force } }
    }
    $made += @(Update-ShortcutIcons)
    $made
}

# ---------- background sync ----------
# A scheduled task of this user runs Sync-Task.ps1 while he is logged in: at logon, every few
# minutes, when the screen is locked (leaving: send) and when it is unlocked (coming back: get the latest). So GitHub is
# current also while the launcher and the office are closed. It needs no administrator rights. The launcher registers
# it once per computer (local.json: syncTask = the version below, or 'off' when the user switched it off).
$SyncTaskName = 'Claude Projects Sync'                 # the name stays: a new one would leave the old task running beside it
$SyncTaskVersion = '1'                                  # raise it and every computer registers the task anew
$SyncTaskFile = Join-Path $AppRoot 'sync-task.json'     # the last result of Sync-Task.ps1 (this computer only)
function Test-SyncTask([string]$Name = $SyncTaskName) {
    [bool](Get-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue | Where-Object { $_.State -ne 'Disabled' })
}
# Registers the task (again) or removes it. Returns what it did, in words. Lock and unlock need the session triggers of
# the Task Scheduler; where they cannot be set, the task is registered without them and the answer says so.
function Update-SyncTask([switch]$Remove, [ValidateRange(1, 59)][int]$Minutes = 5, [string]$Name = $SyncTaskName) {
    if ($Remove) {
        Unregister-ScheduledTask -TaskName $Name -Confirm:$false -ErrorAction SilentlyContinue
        return "removed '$Name'"
    }
    $conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'   # no console window at all (see New-AppShortcut)
    $file = Join-Path $AppRoot 'Sync-Task.ps1'
    $action = New-ScheduledTaskAction -Execute $conhost -WorkingDirectory $AppRoot `
        -Argument "--headless powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$file`""
    $me = "$env:USERDOMAIN\$env:USERNAME"
    $every = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes($Minutes) `
        -RepetitionInterval (New-TimeSpan -Minutes $Minutes) -RepetitionDuration (New-TimeSpan -Days 3650)
    $timed = @((New-ScheduledTaskTrigger -AtLogOn -User $me), $every)
    $session = @()
    try {
        $class = Get-CimClass -Namespace 'ROOT\Microsoft\Windows\TaskScheduler' -ClassName 'MSFT_TaskSessionStateChangeTrigger' -ErrorAction Stop
        foreach ($change in 7, 8) {   # 7 = the screen is locked, 8 = unlocked
            $session += New-CimInstance -CimClass $class -ClientOnly -Property @{ StateChange = [uint32]$change; UserId = $me; Enabled = $true }
        }
    } catch { $session = @() }
    # a sync that hangs is ended after 30 minutes; a second start while one runs is dropped (Sync.ps1 has its own lock too)
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -RunOnlyIfNetworkAvailable `
        -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $about = 'Keeps this computer and GitHub in step also while the launcher is closed (app\Sync-Task.ps1).'
    $with = ''
    if ($session) {
        try {
            Register-ScheduledTask -TaskName $Name -Action $action -Trigger ($timed + $session) -Settings $settings -Description $about -Force -ErrorAction Stop | Out-Null
            $with = ', and when the screen is locked or unlocked'
        } catch { $session = @() }
    }
    if (-not $session) { Register-ScheduledTask -TaskName $Name -Action $action -Trigger $timed -Settings $settings -Description $about -Force -ErrorAction Stop | Out-Null }
    "registered '$Name': at logon, every $Minutes minutes$with"
}
function Read-SyncTaskStatus {
    try { Get-Content -LiteralPath $SyncTaskFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop } catch { $null }
}
# ok, paused (HQ\PAUSED: Sync.ps1 does nothing on purpose), offline (the next run sends it), or problem (waits for the user)
function Get-SyncTaskState($problems) {
    $p = @($problems | Where-Object { $_ })
    if (-not $p.Count) { return 'ok' }
    if (@($p | Where-Object { $_ -match 'PAUSED' }).Count -eq $p.Count) { return 'paused' }
    $net = 'not reachable|Could not resolve host|unable to access|Failed to connect|Could not connect|timed out|Connection (was )?reset|Network is unreachable'
    if (@($p | Where-Object { $_ -match $net -or $_ -match 'PAUSED' }).Count -eq $p.Count) { return 'offline' }
    'problem'
}
# One line for people: whether the background sync is on and what its last run said.
function Get-SyncTaskLine {
    if (-not (Test-SyncTask)) { return 'Background sync: off. Only this app and the office sync; switch it on under Settings.' }
    $s = Read-SyncTaskStatus
    if (-not $s) { return 'Background sync: on (every 5 minutes, also while this app is closed). No run yet.' }
    $at = try { ([datetime]$s.time).ToString('HH:mm') } catch { '?' }
    $ok = try { ([datetime]$s.lastOk).ToString('yyyy-MM-dd HH:mm') } catch { 'never' }
    switch ([string]$s.state) {
        'ok'      { "Background sync: on, last run $at, in step with GitHub." }
        'paused'  { "Background sync: on, but the company is PAUSED and so is every sync (last run $at; last sent $ok)." }
        'offline' { "Background sync: on, GitHub was not reachable at $at; it sends with the next run (last sent $ok)." }
        default   { "Background sync: on, PROBLEM at $at (last sent $ok): $(@($s.problems) -join ' | ')" }
    }
}
# A Windows notification from a script without a window (Windows PowerShell 5.1 only). True when it was handed over.
function Show-AppNotice([string]$title, [string]$text) {
    try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $t = [Security.SecurityElement]::Escape($title); $b = [Security.SecurityElement]::Escape($text)
        $xml.LoadXml("<toast><visual><binding template='ToastGeneric'><text>$t</text><text>$b</text></binding></visual></toast>")
        # shown under the name of Windows PowerShell, which every Windows has registered for notifications
        $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show((New-Object Windows.UI.Notifications.ToastNotification $xml))
        $true
    } catch { $false }
}
