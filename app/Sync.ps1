# Sync with GitHub:
#   1. this repo, branch main: the wiki, raw sources, project folders, the project list and this app
#   2. other GitHub repos linked to projects (downloaded when missing, then committed, pulled and pushed)
#   3. Claude's chat history and memory of each project: a compact copy in the private repo <owner>/ai-chats,
#      checked out in raw\chats (ChatMirror.ps1 says what is left out; the full chats stay in ~\.claude\projects)
# The launcher runs it in the background; Session.ps1 runs it with -Only before and after each session.
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
param(
    [string]$Only,        # a project folder: sync only that project (this repo or its linked repo, and its chat history)
    [string]$ResultFile,  # write a JSON summary here (read by the launcher)
    [switch]$Quiet,
    [switch]$Reexec,      # set by this script itself when it started again from its own, newer files
    [string]$RunId,       # written into the result, so a caller can tell this run's result from any other
    [switch]$ResumeAdoption,  # go on with an interrupted adoption (keeps a verified copy of the folder as it is first)
    [string]$Approved     # a list of approved scripts (Update-ThisPC.ps1): newer files are started only if all are on it
)
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'ChatMirror.ps1')

# Updates itself first (2026-12-19): the scripts of this run are the files as they were when it started. When the
# pull of the workspace brings newer ones, the run ends and starts again from them (once), so a change to the sync
# itself, e.g. how HQ is handled, takes effect at once on every computer.
$SelfFiles = @('Sync.ps1', 'Common.ps1', 'ChatMirror.ps1')
function Get-SelfHash { ($SelfFiles | ForEach-Object { Get-FileHashText (Join-Path $PSScriptRoot $_) }) -join '|' }
function Get-FileHashText([string]$f) { if (Test-Path -LiteralPath $f) { (Get-FileHash -LiteralPath $f -Algorithm SHA1).Hash } }
$selfBefore = Get-SelfHash
$script:restartSelf = $false
$startedAt = Get-Date
if (-not $RunId) { $RunId = [guid]::NewGuid().ToString('N') }
if ($ResultFile -and (Test-Path -LiteralPath $ResultFile)) { Remove-Item -LiteralPath $ResultFile -Force }   # never leave an old result standing
$script:pauseFile = Join-Path $RepoRoot 'HQ\PAUSED'
$paused = Test-Path -LiteralPath $script:pauseFile

$pc = $env:COMPUTERNAME
$notes = New-Object System.Collections.Generic.List[string]
$problems = New-Object System.Collections.Generic.List[string]
$script:listChanged = $false
$MaxFileBytes = 95MB                                    # GitHub refuses files over 100 MB
$StateFile = Join-Path $AppRoot 'history-state.json'    # memory files as last synced (this computer only)
$MemoryFile = '(^|\\)memory\\'                          # files whose deletion is passed on to other computers
$ChatBranch = 'main'                                    # branch of the chats repo
$script:ChatsUrl = ''                                   # https://github.com/<owner>/ai-chats.git, from this repo's address

function Say([string]$text) { if (-not $Quiet) { Write-Host $text -ForegroundColor DarkGray } }

# Commits need a name and email; Install.ps1 sets them, this is the fallback.
$script:identity = @()
$script:pending = ''    # the way back from a step begun but not finished
$script:stop = $false   # a refusal or conflict: no further repo is touched in this run
function Set-Identity {
    if (-not (Invoke-Git $AppRoot @('config', 'user.email')).Out) {
        $script:identity = @('-c', "user.name=AI Launcher on $pc", '-c', 'user.email=claude-projects@localhost')
    }
}
function Invoke-Commit([string]$dir, [string]$message) { Invoke-Git $dir ($script:identity + @('commit', '-q', '-m', $message)) }
function Stop-With([string]$problem) { $script:stop = $true; $problems.Add($problem) }

# Get the latest with a merge, never a rebase: every local commit, also one GitHub has not seen, keeps its ID. The work
# is committed before this. A conflict is undone and reported; neither side wins by itself.
function Update-Clone([string]$dir, [string]$label) {
    $r = Invoke-Git $dir @('fetch', '-q', 'origin')
    if ($r.Code -eq 0) { $r = Invoke-Git $dir ($script:identity + @('merge', '-q', '--no-edit', '--ff', '@{u}')) }
    if ($r.Code -eq 0) { return $true }
    $clash = @((Invoke-Git $dir @('-c', 'core.quotepath=off', 'diff', '--name-only', '--diff-filter=U')).Out -split "`r?`n" | Where-Object { $_ })
    $how = Undo-Merge $dir
    $what = if ($clash) { "conflicts with GitHub in $($clash -join ', ')" } else { "could not merge the latest from GitHub ($(Get-GitError $r))" }
    Stop-With "${label}: $what. $how Nothing was sent. To resolve: git -C `"$dir`" merge '@{u}', edit the files named, git add them, git commit, then sync again$(Get-WorkshopHint $dir); or send this message to the architect."
    $false
}

function Send-Clone([string]$dir, [string]$label) {
    $ahead = Invoke-Git $dir @('rev-list', '--count', '@{u}..HEAD')
    if ($ahead.Code -eq 0 -and $ahead.Out -eq '0') { return }
    # No upstream yet: publish the branch.
    $r = if ($ahead.Code -ne 0) { Invoke-Git $dir @('push', '-q', '-u', 'origin', 'HEAD') } else { Invoke-Git $dir @('push', '-q') }
    if ($r.Code -ne 0) { $problems.Add("${label}: could not send changes to GitHub ($(Get-GitError $r))") }
}

function Get-FileHashText([string]$f) { if (Test-Path -LiteralPath $f) { (Get-FileHash -LiteralPath $f -Algorithm SHA1).Hash } }

# ---------- 1. this repo: wiki, raw sources, project folders, the project list and the app ----------
# Keep files git must not take out of the commits: other repos inside this one, and files over 95 MB.
function Add-Exclude([string]$rel) {
    $file = Join-Path $RepoRoot '.git\info\exclude'
    $line = '/' + ($rel -replace '\\', '/')
    $have = if (Test-Path -LiteralPath $file) { @(Get-Content -LiteralPath $file -Encoding UTF8) } else { @() }
    if ($have -contains $line) { return }
    New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
    [IO.File]::AppendAllText($file, "$line`n")
}

function Get-StagedNames([string[]]$filter) {
    $out = Read-Git $RepoRoot (@('-c', 'core.quotepath=off', 'diff', '--cached', '--name-only') + $filter)
    @($out -split "`r?`n" | Where-Object { $_ })
}

function Save-Work {
    $st = Invoke-Git $RepoRoot @('status', '--porcelain')
    if ($st.Code -ne 0) { $problems.Add("Workspace: git status failed ($(Get-GitError $st))"); return $false }
    if (-not $st.Out) { return $true }
    # Another repo inside this one (a project linked to its own GitHub repo) is synced by itself, never added here.
    $rootLength = $RepoRoot.TrimEnd('\').Length + 1
    $tops = Get-ChildItem -LiteralPath $RepoRoot -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin @('.git', 'raw') }
    foreach ($t in $tops) {
        foreach ($g in Get-ChildItem -LiteralPath $t.FullName -Filter '.git' -Recurse -Depth 2 -Force -ErrorAction SilentlyContinue) {
            Add-Exclude (Split-Path $g.FullName).Substring($rootLength)
        }
    }
    $r = Invoke-Git $RepoRoot @('add', '-A')
    if ($r.Code -ne 0) { $problems.Add("Workspace: could not stage the changes ($(Get-GitError $r))"); return $false }
    foreach ($n in Get-StagedNames @('--diff-filter=AM')) {
        $f = Join-Path $RepoRoot $n
        if ((Test-Path -LiteralPath $f -PathType Leaf) -and (Get-Item -LiteralPath $f).Length -gt $MaxFileBytes) {
            [void](Invoke-Git $RepoRoot @('rm', '-q', '--cached', '--', $n))
            Add-Exclude $n
            $problems.Add("$n is over 95 MB, which GitHub does not take; it stays on this computer")
        }
    }
    # The commit message names the top folders that changed, e.g. "Sync from PC: wiki, Exams".
    $areas = @(Get-StagedNames @() | ForEach-Object { ($_ -split '/')[0] } | Sort-Object -Unique)
    if (-not $areas) { return $true }
    $r = Invoke-Commit $RepoRoot "Sync from ${pc}: $($areas -join ', ')"
    if ($r.Code -ne 0) { $problems.Add("Workspace: could not commit ($(Get-GitError $r))"); return $false }
    $script:pending = ''
    $notes.Add("Saved changes in $($areas -join ', ')")
    $true
}

# The repos were renamed on GitHub on 2026-12-27 (claude-projects is ai-projects, claude-chats is ai-chats). GitHub
# forwards the old names; each computer takes the new address here by itself. Never make a new repo with an old name.
$RenamedRepos = @{ 'claude-projects' = 'ai-projects'; 'claude-chats' = 'ai-chats' }
function Get-NewRepoUrl([string]$url) {
    if ($url.Trim() -match '^(https://github\.com/[^/]+/)([^/]+?)(?:\.git)?/?$' -and $RenamedRepos.ContainsKey($Matches[2])) { return "$($Matches[1])$($RenamedRepos[$Matches[2]]).git" }
    $url.Trim()
}
function Update-RepoName([string]$dir) {
    $url = [string](Invoke-Git $dir @('remote', 'get-url', 'origin')).Out
    $new = Get-NewRepoUrl $url
    if ($url -and $new -ne $url.Trim()) { [void](Invoke-Git $dir @('remote', 'set-url', 'origin', $new)) }
}

function Sync-Main {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot '.git'))) {
        Stop-With "$RepoRoot is not a copy of its GitHub repo, so nothing is synced. Run app\Install.ps1."
        return
    }
    $unsafe = Get-UnsafeState $RepoRoot
    if ($unsafe) { Stop-With "Workspace: nothing was changed, $unsafe"; return }
    Say 'Workspace (wiki, projects, project list)...'
    if (-not (Remove-NestedRepoFromIndex)) { $script:stop = $true; return }
    if (-not (Save-Work)) { $script:stop = $true; return }
    Update-RepoName $RepoRoot
    $before = Get-FileHashText $ConfigFile
    if (Update-Clone $RepoRoot 'Workspace') { Send-Clone $RepoRoot 'Workspace' }
    $script:listChanged = $before -ne (Get-FileHashText $ConfigFile)
    if ((Get-SelfHash) -ne $selfBefore) { $script:restartSelf = $true }
}

# Since 2026-12-19 HQ is its own repo, no longer part of this one. A computer that still has the
# HQ files in this repo's index would commit every change in HQ here again and clash with the removal on GitHub, which
# is how it ends up with an old HQ. So: a folder that is a repo of its own is taken out of this repo's index first (the
# files stay where they are); the pull then finds nothing to delete there.
function Remove-NestedRepoFromIndex {
    foreach ($name in @('HQ')) {
        if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot "$name\.git"))) { continue }
        if (-not (Read-Git $RepoRoot @('ls-files', '--', $name))) { continue }
        # Excluded first: whatever interrupts the next steps, a later 'add -A' cannot take the files back in.
        Add-Exclude $name
        # Said even if a pause or an error stops the run before the commit (shown by the catch at the end).
        $script:pending = "Workspace: the removal of $name from the workspace index may be staged but not committed (the files are untouched). After the pause, undo it with: git -C `"$RepoRoot`" reset -q -- $name  or commit it with: git -C `"$RepoRoot`" commit -m `"$name is its own repo`""
        $r = Invoke-Git $RepoRoot @('rm', '-r', '-q', '--cached', '--ignore-unmatch', '--', $name)
        if ($r.Code -ne 0) { $problems.Add("Workspace: could not take $name out of the workspace repo ($(Get-GitError $r)). $($script:pending)"); $script:pending = ''; return $false }
        $notes.Add("$name is its own repo: taken out of the workspace repo")
    }
    $true
}

# ---------- 2. linked repos ----------
# A project with "repo" (owner/name on GitHub, or a full git address) is its own repo, cloned where "path" says.
# With "branch" (e.g. "work" for a venture's code, see HQ\scripts\New-VentureRepo.ps1) only that branch is synced:
# on any other branch (someone is publishing or testing by hand) the repo is left alone.
function Get-RepoUrl($p) { if ([string]$p.repo -match '^(https?://|git@|[A-Za-z]:[\\/]|\\\\)') { [string]$p.repo } else { "https://github.com/$($p.repo).git" } }
# What the settings of a repo inside HQ have in the way ('' = fine; the user's own repos are not asked).
function Get-HQRepoProblem($p, [string]$dir) {
    if (-not (Test-InsidePath $dir (Join-Path $RepoRoot 'HQ')) -or -not (Test-Path -LiteralPath (Join-Path $dir '.git'))) { return '' }
    Get-RepoSettingProblem $dir (Get-RepoUrl $p)
}
function Sync-Repo($p) {
    $dir = Expand-ProjectPath $p.path
    $label = [string]$p.name
    $url = Get-RepoUrl $p
    $branch = [string]$p.branch
    $half = Get-AdoptState $dir
    if ($half -and $ResumeAdoption -and $p.adopt) {
        try { $now = Resume-Adoption $dir; $notes.Add("${label}: the folder as it was is kept in $now; the original is back, connecting again") }
        catch { Stop-With "${label}: the interrupted adoption was not resumed ($($_.Exception.Message)). $half"; return }
        $half = ''
    }
    if ($half) { Stop-With "${label}: nothing was changed, $half"; return }
    if (-not (Test-HasFiles $dir)) {
        if (Test-TrackedByWorkspace $dir) { $problems.Add("${label}: the workspace repo still tracks $dir, so it is not downloaded. Run app\Update-ThisPC.ps1."); return }
        Say "Downloading $($p.repo)..."
        $parent = Split-Path $dir
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
        $args1 = @('clone', '-q'); if ($branch) { $args1 += @('-b', $branch) }
        $r = Invoke-Git $parent ($args1 + @($url, $dir))
        if ($r.Code -eq 0) { $notes.Add("Downloaded $label from GitHub") }
        else { $problems.Add("${label}: could not download $($p.repo)$(if ($branch) { " (branch $branch)" }) ($(Get-GitError $r))") }
        return
    }
    if (-not (Test-Path -LiteralPath (Join-Path $dir '.git')) -and $p.adopt) {
        # Leftover files of the time before this folder was its own repo (an old copy): connect it to the repo and take
        # the repo's version of every file it has; files that are not in the repo stay.
        # A verified copy of the folder is kept first, outside every repo, so nothing written here is lost.
        if (Test-TrackedByWorkspace $dir) { Stop-With "${label}: the workspace repo still tracks $dir, so it is left alone. Run app\Update-ThisPC.ps1."; return }
        Assert-NotPaused
        $keep = Join-Path $env:LOCALAPPDATA ("AI-Launcher\backup\{0}-{1}-{2}" -f (Split-Path $dir -Leaf), (Get-Date -Format 'yyyyMMdd-HHmmss'), [guid]::NewGuid().ToString('N').Substring(0, 6))
        try { Copy-VerifiedBackup $dir $keep; $notes.Add("${label}: old copy saved to $keep") }
        catch { Stop-With "${label}: could not back up the old copy, so it is left alone ($($_.Exception.Message))"; return }
        $b = if ($branch) { $branch } else { 'main' }
        $marker = Get-AdoptMarker $dir
        $connected = $false
        $overwriting = $false
        try {
            $r = Invoke-Git $dir @('init', '-q')
            if ($r.Code -eq 0) { $r = Invoke-Git $dir @('remote', 'add', 'origin', $url) }
            if ($r.Code -eq 0) { $r = Invoke-Git $dir @('fetch', '-q', 'origin', $b) }
            if ($r.Code -eq 0) {
                # From here on files are replaced; the note stays if this is interrupted.
                [IO.File]::WriteAllText($marker, $keep)
                $overwriting = $true
                $r = Invoke-Git $dir @('checkout', '-q', '-f', '-B', $b, "origin/$b")
            }
            $connected = $r.Code -eq 0
        } finally {
            # the .git made just above, never one that was there before
            if (-not $connected -and -not (Test-Path -LiteralPath $script:pauseFile)) { Remove-Item -LiteralPath (Join-Path $dir '.git') -Recurse -Force -ErrorAction SilentlyContinue }
        }
        if (-not $connected) {
            $next = if ($overwriting) { Get-AdoptState $dir } else { "No file was changed; the verified copy is $keep." }
            Stop-With "${label}: could not connect the old copy to $($p.repo) ($(Get-GitError $r)). $next"
            return
        }
        Remove-Item -LiteralPath $marker -Force
        $notes.Add("${label}: old copy replaced by the repo's version")
        # A newly adopted repo is checked for its remote and upstream before anything in it can be committed or sent.
        $origin = Invoke-Git $dir @('remote', 'get-url', 'origin')
        $up = Invoke-Git $dir @('rev-parse', '--abbrev-ref', '@{u}')
        if ($origin.Code -ne 0 -or $origin.Out.Replace('\', '/').TrimEnd('/') -ine $url.Replace('\', '/').TrimEnd('/')) { Stop-With "${label}: after the adoption it does not sync with the expected repo ($url) but with '$($origin.Out)'. Nothing was sent; send this message to the architect."; return }
        if ($up.Code -ne 0 -or $up.Out -ne "origin/$b") { Stop-With "${label}: after the adoption it follows '$($up.Out)' instead of origin/$b. Nothing was sent; send this message to the architect."; return }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $dir '.git'))) { $problems.Add("${label}: the folder has files but is not a copy of $($p.repo)"); return }
    $odd = Get-HQRepoProblem $p $dir
    if ($odd) { $problems.Add("${label}: not synced, $odd. Nobody but the company's scripts sets this: look who did, take it out, then sync again"); return }
    $unsafe = Get-UnsafeState $dir
    if ($unsafe) { Stop-With "${label}: nothing was changed, $unsafe"; return }
    $current = (Invoke-Git $dir @('symbolic-ref', '-q', '--short', 'HEAD'))
    if ($current.Code -ne 0) { Stop-With "${label}: not on a branch, so not synced"; return }
    if ($branch -and $current.Out -ne $branch) {
        $problems.Add("${label}: on branch '$($current.Out)' instead of '$branch', so not synced (back with: git -C `"$dir`" switch $branch)")
        return
    }
    Say "$label..."
    # Commit what Claude left uncommitted, so it reaches the other computers.
    $runs = Test-InsidePath $dir (Join-Path $RepoRoot 'HQ')   # where the company's runs work, no repo inside the repo is taken along
    if ($runs) { [void]@(Remove-GitLinks $dir) }
    $st = Invoke-Git $dir @('status', '--porcelain')
    if ($st.Code -ne 0) { Stop-With "${label}: git status failed ($(Get-GitError $st))"; return }
    if ($st.Out) {
        $r = Invoke-Git $dir @('add', '-A')
        $links = if ($runs) { @(Remove-GitLinks $dir) } else { @() }
        foreach ($n in $links) { $notes.Add("${label}: $n has a git repo of its own, so it is not sent; take its .git away if its files belong there") }
        if ($r.Code -ne 0 -or -not $links -or (Invoke-Git $dir @('diff', '--cached', '--quiet')).Code -ne 0) {
            if ($r.Code -eq 0) { $r = Invoke-Commit $dir "Sync from $pc" }
            if ($r.Code -ne 0) { Stop-With "${label}: could not commit ($(Get-GitError $r))"; return }
            $notes.Add("Saved changes in $label")
        }
    }
    if ((Invoke-Git $dir @('rev-parse', '--abbrev-ref', '@{u}')).Code -ne 0) {
        # No upstream set: if GitHub already has the branch, merge it first; otherwise publish it.
        $r = Invoke-Git $dir @('fetch', '-q', 'origin')
        if ($r.Code -ne 0) { $problems.Add("${label}: could not get the latest from GitHub ($(Get-GitError $r))"); return }
        if ((Invoke-Git $dir @('rev-parse', '-q', '--verify', "refs/remotes/origin/$($current.Out)")).Code -ne 0) { Send-Clone $dir $label; return }
        [void](Invoke-Git $dir @('branch', '-q', "--set-upstream-to=origin/$($current.Out)"))
    }
    if (Update-Clone $dir $label) { Send-Clone $dir $label }
}

function Test-TrackedByWorkspace([string]$dir) {
    if (-not (Test-InsidePath $dir $RepoRoot) -or (Test-SamePath $dir $RepoRoot)) { return $false }
    [bool](Read-Git $RepoRoot @('ls-files', '--', $dir.Substring($RepoRoot.TrimEnd('\').Length + 1)))
}

# ---------- 3. chat history ----------
function Initialize-History {
    # Since 2026-12-19 the chat copies live in their own private repo next to this one (<owner>/ai-chats), as
    # compact copies. Before, they were the branch 'history' of this repo, which stays on GitHub as an archive.
    $origin = [string](Invoke-Git $RepoRoot @('remote', 'get-url', 'origin')).Out
    if (-not $origin) { $problems.Add('Chat history: the workspace has no GitHub address'); return $false }
    $script:ChatsUrl = Get-NewRepoUrl ($origin.Trim() -replace '[^/:]+?(\.git)?$', 'claude-chats.git')
    if (Test-Path -LiteralPath (Join-Path $HistoryDir '.git') -PathType Container) {
        Update-RepoName $HistoryDir   # before the comparison: another address would mean a new download
        if ([string](Invoke-Git $HistoryDir @('remote', 'get-url', 'origin')).Out -eq $script:ChatsUrl) { return $true }
    }
    # Anything else here (the old 'history' branch, a broken copy) is replaced: raw\chats is only ever a copy made by
    # this script, the chats themselves are in ~\.claude\projects.
    Assert-NotPaused
    if (Test-Path -LiteralPath $HistoryDir) { Remove-Item -LiteralPath $HistoryDir -Recurse -Force }
    [void](Invoke-Git $AppRoot @('worktree', 'prune'))
    $parent = Split-Path $HistoryDir
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    # Only the newest state: the older ones are over 1 GB and stay on GitHub.
    $r = Invoke-Git $parent @('clone', '-q', '--depth', '1', '--no-single-branch', $script:ChatsUrl, $HistoryDir)
    if ($r.Code -ne 0) {
        $problems.Add("Chat history: could not download $($script:ChatsUrl) ($(Get-GitError $r)). It must exist on GitHub as a private repo.")
        return $false
    }
    # Large uploads over HTTPS otherwise fail with "RPC failed; HTTP 408".
    [void](Invoke-Git $HistoryDir @('config', 'http.postBuffer', '524288000'))
    if (-not (Invoke-Git $HistoryDir @('rev-parse', '-q', '--verify', 'HEAD')).Out) {
        # First computer: the repo is empty; start the branch (committed with the first chats).
        [void](Invoke-Git $HistoryDir @('symbolic-ref', 'HEAD', "refs/heads/$ChatBranch"))
        [IO.File]::WriteAllText((Join-Path $HistoryDir '.gitattributes'), "# Keep chat files byte for byte.`r`n* -text`r`n")
        [IO.File]::WriteAllText((Join-Path $HistoryDir 'README.md'), "# Raw layer: chats`r`n`r`nClaude Code sessions and memory of each project, one folder per project, checked out in raw\chats of the workspace; app\Sync.ps1 keeps it in step.`r`nCompact copies: images, the middle of long tool outputs and Claude Code's display copies of tool results are left out (app\ChatMirror.ps1). The full originals are in ``~\.claude\projects`` on the computer where a chat ran; never edit files here.`r`n")
    }
    $notes.Add('Chat history: set up raw\chats as a copy of the chats repo on GitHub')
    $true
}

function Get-FileTable([string]$root) {
    $t = @{}
    if (Test-Path -LiteralPath $root) {
        $full = (Get-Item -LiteralPath $root -Force).FullName.TrimEnd('\')
        foreach ($f in Get-ChildItem -LiteralPath $full -Recurse -File -Force -ErrorAction SilentlyContinue) {
            $t[$f.FullName.Substring($full.Length + 1)] = $f
        }
    }
    $t
}

# A copied chat file gets the time of its last message, so "Continue last" picks the newest chat.
function Set-TranscriptTime([string]$file) {
    try {
        $fs = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
        try {
            $n = [int][Math]::Min($fs.Length, 131072)
            [void]$fs.Seek(-$n, 'End')
            $buf = New-Object byte[] $n
            $read = $fs.Read($buf, 0, $n)
        } finally { $fs.Dispose() }
        $m = [regex]::Matches([Text.Encoding]::UTF8.GetString($buf, 0, $read), '"timestamp":"([^"]+)"')
        if ($m.Count) {
            $t = [DateTime]::Parse($m[$m.Count - 1].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal)
            [IO.File]::SetLastWriteTimeUtc($file, $t)
        }
    } catch { }
}

function Copy-Over($from, [string]$to) {
    try {
        $parent = Split-Path $to
        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        Copy-Item -LiteralPath $from.FullName -Destination $to -Force -ErrorAction Stop
        $true
    } catch { $problems.Add("Chat history: could not copy $($from.Name) ($($_.Exception.Message))"); $false }
}

# Make the project's chat folder and its copy in raw\chats hold the same files.
#  - Chats and their side files only grow or never change: the longer copy wins, nothing is deleted.
#  - Memory files can be edited or deleted: compared with how they were at the last sync, so the side that
#    changed wins and a deletion is passed on. Changed on both computers: this one's version stays, and
#    the other one is kept next to it as "<name> (other computer).md".
function Merge-Folder([string]$local, [string]$mirror, [string]$key) {
    # (PowerShell names ignore case, so these must not be called $L and $l.)
    $localFiles = Get-FileTable $local
    $mirrorFiles = Get-FileTable $mirror
    foreach ($rel in (@($localFiles.Keys) + @($mirrorFiles.Keys) | Sort-Object -Unique)) {
        $l = $localFiles[$rel]; $m = $mirrorFiles[$rel]
        $take = $null
        $id = $null
        if ($rel -notmatch $MemoryFile) {
            # Long tool outputs stay on the computer that made them; precompact.json is Claude Code's short-lived note
            # during a compaction (restoring it after Claude Code deleted it would bring back a stale one).
            if ($rel -match '(^|\\)tool-results\\' -or $rel -match '(^|\\)precompact\.json$') { continue }
            if ($rel -like '*.jsonl') {
                # Transcripts: line by line, compact on GitHub (ChatMirror.ps1).
                try { $res = Sync-ChatTranscript (Join-Path $local $rel) (Join-Path $mirror $rel) $state "$key\$rel" $MaxFileBytes }
                catch { $problems.Add("Chat history: $rel could not be synced ($($_.Exception.Message))"); continue }
                switch ($res) {
                    'sent' { $script:sent++ }
                    'received' { $script:received++; Set-TranscriptTime (Join-Path $local $rel) }
                    'conflict' { $problems.Add("Chat history: $rel was continued on two computers at the same time; this computer's file and the copy on GitHub both stay as they are") }
                    'toobig' { if (-not $tooBig.Contains($rel)) { $tooBig.Add($rel) } }
                }
                continue
            }
            if (-not $m) { $take = 'local' }
            elseif (-not $l) { $take = 'mirror' }
            elseif ($l.Length -gt $m.Length) { $take = 'local' }
            elseif ($m.Length -gt $l.Length) { $take = 'mirror' }
        } else {
            $id = "$key\$rel"
            $base = $state[$id]
            $hl = if ($l) { Get-FileHashText $l.FullName }
            $hm = if ($m) { Get-FileHashText $m.FullName }
            if ($l -and $m) {
                if ($hl -eq $hm) { $state[$id] = $hl }
                elseif ($base -eq $hl) { $take = 'mirror' }
                elseif ($base -eq $hm) { $take = 'local' }
                else {
                    $ext = [IO.Path]::GetExtension($rel)
                    $otherRel = $rel.Substring(0, $rel.Length - $ext.Length) + ' (other computer)' + $ext
                    if ((Copy-Over $m (Join-Path $local $otherRel)) -and (Copy-Over $m (Join-Path $mirror $otherRel))) {
                        $state["$key\$otherRel"] = $hm
                        $notes.Add("Memory changed on two computers: kept both versions of $rel")
                    }
                    $take = 'local'
                }
            } elseif ($l) {
                if ($base -and $base -eq $hl) {
                    Remove-Item -LiteralPath $l.FullName -Force   # deleted on another computer
                    $state.Remove($id)
                } else { $take = 'local' }
            } else {
                if ($base -and $base -eq $hm) {
                    Remove-Item -LiteralPath $m.FullName -Force   # deleted on this computer
                    $state.Remove($id)
                } else { $take = 'mirror' }
            }
        }
        # A memory file counts as synced (for the next comparison) only once it is really copied.
        if ($take -eq 'local') {
            if ($l.Length -gt $MaxFileBytes) { if (-not $tooBig.Contains($rel)) { $tooBig.Add($rel) }; continue }
            if (Copy-Over $l (Join-Path $mirror $rel)) {
                $script:sent++
                if ($id) { $state[$id] = $hl }
            }
        } elseif ($take -eq 'mirror') {
            $to = Join-Path $local $rel
            if (Copy-Over $m $to) {
                $script:received++
                if ($id) { $state[$id] = $hm }
                if ($rel -like '*.jsonl') { Set-TranscriptTime $to }
            }
        }
    }
}

function Read-State {
    $s = @{}
    try { (Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $s[$_.Name] = [string]$_.Value } } catch { }
    $s
}

function Sync-History($projects) {
    if (-not $projects) { return }
    if (-not (Initialize-History)) { return }
    Say 'Chat history...'
    $script:received = 0; $script:sent = 0
    $script:tooBig = New-Object System.Collections.Generic.List[string]
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        # raw\chats is only a copy of the chat folders (they stay the originals), so it can always
        # be reset to what GitHub has and filled again.
        $remote = Invoke-Git $HistoryDir @('ls-remote', '--heads', 'origin', $ChatBranch)
        if ($remote.Code -ne 0) { $problems.Add("Chat history: GitHub not reachable ($(Get-GitError $remote))"); return }
        if ($remote.Out) {
            $r = Invoke-Git $HistoryDir @('fetch', '-q', 'origin', $ChatBranch)
            if ($r.Code -ne 0) { $problems.Add("Chat history: could not get it from GitHub ($(Get-GitError $r))"); return }
            [void](Invoke-Git $HistoryDir @('reset', '-q', '--hard', "origin/$ChatBranch"))
            [void](Invoke-Git $HistoryDir @('clean', '-q', '-f', '-d'))
        }
        # Only saved once GitHub has the result, so a failed upload is never taken for a sync.
        $script:state = Read-State
        # A new chats repo (the move from the old 'history' branch): start the comparison afresh, so that a memory
        # file missing in the new repo is uploaded, not taken for deleted.
        if ($state['_mirror']) { $state['_mirror'] = Get-NewRepoUrl $state['_mirror'] }   # renamed is not new
        if ($state['_mirror'] -ne $script:ChatsUrl) { $script:state = @{ '_mirror' = $script:ChatsUrl } }
        foreach ($p in $projects) {
            Assert-NotPaused
            $key = Get-HistoryKey $p.path
            $dir = Expand-ProjectPath $p.path
            $mirror = Join-Path $HistoryDir $key
            if (-not (Test-Path -LiteralPath $dir)) {
                # New computer: make the (empty) folder, so the chats from the other computers can be opened.
                # Not for folders that come with a GitHub repo, or that lie outside the user folder.
                $owner = Find-RepoProject $all $dir
                if (-not (Test-Path -LiteralPath $mirror) -or $p.path -notmatch '^~[\\/]' -or ($owner -and -not $owner.main)) { continue }
                try { New-Item -ItemType Directory -Force -Path $dir -ErrorAction Stop | Out-Null }
                catch { $problems.Add("Chat history: could not create $dir ($($_.Exception.Message))"); continue }
            }
            Merge-Folder (Get-DataDir $dir) $mirror $key
        }
        # The chats of the other AIs (brain\brain.mjs, exchange): Codex chats both ways in _codex, the text of agy's in
        # _shared. Without Node there is nothing to exchange; a failure is a note, the rest of the sync goes on.
        if (Test-Brain) {
            Assert-NotPaused
            $x = Invoke-Brain @('exchange', '--json')
            if ($x.Code -eq 0) { try { $x = ConvertFrom-Json $x.Out; $script:sent += [int]$x.sent; $script:received += [int]$x.received } catch { } }
            elseif ($attempt -eq 1) { $notes.Add("Chats of the other AIs were not exchanged ($(Get-GitError $x))") }
        }
        [void](Invoke-Git $HistoryDir @('add', '-A'))
        if ((Invoke-Git $HistoryDir @('diff', '--cached', '--quiet')).Code -ne 0) {
            [void](Invoke-Commit $HistoryDir "Chat history from $pc")
        }
        # Send whatever GitHub does not have yet, including a commit left by an earlier failed upload.
        $head = (Invoke-Git $HistoryDir @('rev-parse', '-q', '--verify', 'HEAD')).Out
        $remoteHead = ([string]$remote.Out -split '\s+')[0]
        $done = (-not $head) -or ($head -eq $remoteHead)
        if (-not $done) {
            $r = Invoke-Git $HistoryDir @('push', '-q', '-u', 'origin', $ChatBranch)
            $done = $r.Code -eq 0
            if (-not $done -and $attempt -eq 3) { $problems.Add("Chat history: could not send it to GitHub ($(Get-GitError $r))") }
        }
        if ($done) {
            [IO.File]::WriteAllText($StateFile, (ConvertTo-Json -InputObject $state))
            break
        }
    }
    if ($script:received) { $notes.Add("Chat history: $($script:received) file(s) from other computers") }
    if ($script:sent) { $notes.Add("Chat history: $($script:sent) file(s) sent") }
    foreach ($f in $tooBig) { $notes.Add("Chat history: $f is over 95 MB, which GitHub does not take; it stays on this computer") }   # (as it should be, so no problem: it would be one every 5 minutes)
}

# '' = the workspace's repo is private (asked once a day), or it is not on GitHub. Anything else is the reason why nothing is sent.
function Get-OpenRepo {
    $name = ConvertTo-RepoName (Invoke-Git $RepoRoot @('remote', 'get-url', 'origin')).Out; if (-not $name) { return '' }
    $mark = Join-Path $env:LOCALAPPDATA 'AI-Launcher\private.txt'; $known = ''; $age = 99
    if (Test-Path -LiteralPath $mark) { $known = [IO.File]::ReadAllText($mark); $age = ((Get-Date) - (Get-Item -LiteralPath $mark).LastWriteTime).TotalHours }
    if ($known -eq $name -and $age -ge 0 -and $age -lt 24) { return '' }
    $r = Invoke-Gh $RepoRoot @('api', "repos/$name", '--jq', '.private')
    if ($r.Code -eq 0 -and $r.Out -eq 'true') { [void][IO.Directory]::CreateDirectory((Split-Path $mark)); [IO.File]::WriteAllText($mark, $name); return '' }
    if ($r.Code -eq 0) { Remove-Item -LiteralPath $mark -Force -ErrorAction SilentlyContinue; return "Nothing was sent: $name is public on GitHub, and your notes and chats would be too. Make it private (GitHub, Settings of the repo), or run app\Setup-AI-Launcher.cmd, which makes a private one." }
    if ($known -eq $name) { return '' }        # it was private yesterday, and GitHub does not answer now
    "Nothing was sent: GitHub did not say whether $name is private ($(Get-GitError $r))."
}

# Every repo of this run is looked at before the first one is changed: one that is not safe stops them all.
# Preflight (2026-12-20): no workspace repo, an unreadable project list or any probe that fails or throws stops them
# all with nothing written; linked repos are never synced without the workspace repo.
function Test-AllRepos {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot '.git'))) { Stop-With "$RepoRoot is not a copy of its GitHub repo, so nothing is synced (no linked repo either). Run app\Install.ps1."; return }
    $dirs = [ordered]@{}
    if (-not $Only -or (Test-InsidePath $Only $RepoRoot)) { $dirs['Workspace'] = $RepoRoot }
    try { $list = @(Get-ConfigProjects (Read-Config) | Where-Object { $_.repo }) }
    catch { Stop-With "Nothing was changed: the project list cannot be read ($($_.Exception.Message))."; return }
    foreach ($p in $list) {
        $dir = Expand-ProjectPath $p.path
        if ($Only -and -not (Test-InsidePath $Only $dir)) { continue }
        try {
            $half = Get-AdoptState $dir
            if ($half -and -not ($ResumeAdoption -and $p.adopt)) { Stop-With "$($p.name): nothing was changed, $half" }
            elseif (-not $half -and (Test-Path -LiteralPath (Join-Path $dir '.git')) -and -not (Get-HQRepoProblem $p $dir)) { $dirs[[string]$p.name] = $dir }   # (one with odd settings is left alone, Sync-Repo says why)
        } catch { Stop-With "$($p.name): nothing was changed, it cannot be checked ($($_.Exception.Message))" }
    }
    foreach ($label in $dirs.Keys) {
        try { $unsafe = Get-UnsafeState $dirs[$label] }
        catch { if ($_.Exception.Message -like 'PAUSED*') { throw }; $unsafe = "it cannot be checked ($($_.Exception.Message))" }
        if ($unsafe) { Stop-With "${label}: nothing was changed, $unsafe" }
    }
}

# ---------- run ----------
$mutexName = if ($env:KLL_SYNC_MUTEX) { $env:KLL_SYNC_MUTEX } else { 'Local\ClaudeProjectsSync' }   # tests use their own
$mutex = New-Object System.Threading.Mutex($false, $mutexName)
$owned = $false
try {
    try {
        $owned = $mutex.WaitOne(0)
        if (-not $owned) { Say 'Waiting for another sync to finish...'; $owned = $mutex.WaitOne([TimeSpan]::FromMinutes(5)) }
    } catch [System.Threading.AbandonedMutexException] { $owned = $true }
    Assert-NotPaused
    if (-not $owned) { $problems.Add('Another sync was still running; try again later.') }
    elseif (-not $GitExe) { $problems.Add('Git is not installed. Run Install.ps1.') }
    else {
        Set-Identity
        $open = Get-OpenRepo; if ($open) { Stop-With $open }
        if (-not $script:stop) { Test-AllRepos }
        if (-not $script:stop -and (-not $Only -or (Test-InsidePath $Only $RepoRoot))) { Sync-Main }
        if ($script:restartSelf -and -not $Reexec) { $script:doRestart = $true }
        $config = $null
        try { $config = Read-Config } catch { $problems.Add("Could not read projects.json: $($_.Exception.Message)") }
        if ($config -and -not $script:doRestart -and -not $script:stop) {
            $all = @(Get-ConfigProjects $config)
            $repos = @($all | Where-Object { $_.repo })
            $targets = $all
            if ($Only) {
                $repos = @($repos | Where-Object { Test-InsidePath $Only (Expand-ProjectPath $_.path) })
                $targets = @($all | Where-Object { Test-SamePath $Only (Expand-ProjectPath $_.path) })
            }
            foreach ($p in $repos) { if (-not $script:stop) { Sync-Repo $p } }
            # Not the projects switched off in the launcher.
            if (-not $script:stop) { Sync-History @($targets | Where-Object { $_.syncHistory -ne $false }) }
        }
    }
} catch {
    $script:stop = $true; $script:doRestart = $false
    $problems.Add("Sync stopped: $($_.Exception.Message)")
    if ($script:pending) { $problems.Add($script:pending) }   # the exact state left and the way back
} finally {
    if ($owned) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}

# The workspace pull brought newer sync scripts: run again from them (the mutex is free now). The child writes its own
# result file; its exit code alone is not trusted.
$childOk = $null
if ($script:doRestart) {
    $notApproved = if ($Approved) { Test-ApprovedFiles $PSScriptRoot $Approved } else { '' }
    if (Test-Path -LiteralPath $script:pauseFile) { $problems.Add('PAUSED: the newer sync scripts were not started.') }
    elseif ($notApproved) { $script:stop = $true; $problems.Add("The newer sync scripts were not started: $notApproved.") }
    else {
        $childFile = Join-Path ([IO.Path]::GetTempPath()) "ai-launcher-sync-$([guid]::NewGuid().ToString('N')).json"
        $code = -1
        $childStart = Get-Date
        try {
            $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Reexec', '-RunId', $RunId, '-ResultFile', "`"$childFile`"")
            if ($Only) { $a += @('-Only', "`"$Only`"") }
            if ($Quiet) { $a += '-Quiet' }
            if ($Approved) { $a += @('-Approved', "`"$Approved`"") }
            $p2 = Start-Process -FilePath 'powershell.exe' -ArgumentList $a -Wait -PassThru -NoNewWindow
            $code = $p2.ExitCode
        } catch { $problems.Add("The newer sync scripts could not be started: $($_.Exception.Message)") }
        $verdict = Get-SyncVerdict $childFile $code $RunId $RepoRoot $childStart
        try {
            $child = Get-Content -LiteralPath $childFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            foreach ($n in @($child.notes)) { if ($n) { $notes.Add([string]$n) } }
            foreach ($n in @($child.problems)) { if ($n) { $problems.Add([string]$n) } }
            if ($child.listChanged) { $script:listChanged = $true }
        } catch { }
        if (Test-Path -LiteralPath $childFile) { Remove-Item -LiteralPath $childFile -Force }
        $childOk = -not $verdict
        if ($verdict -and -not $problems.Count) { $problems.Add("The restarted sync did not succeed: $verdict") }
    }
}

if ($script:madeWhole) { $notes.Add("Half written when a git was cut off, now whole again from GitHub: $(@($script:madeWhole) -join ', '). What stood in them is kept in $HalfKept") }
$result = [ordered]@{
    ok = ($problems.Count -eq 0 -and $childOk -ne $false)
    listChanged = [bool]$script:listChanged
    stopped = [bool]$script:stop   # a refusal, conflict or failed check: no repo after it was touched
    notes = @($notes)
    problems = @($problems)
    time = (Get-Date).ToString('o')
    run = $RunId
    workspace = $RepoRoot
}
if ($ResultFile) { [IO.File]::WriteAllText($ResultFile, (ConvertTo-Json -InputObject $result -Depth 3)) }
foreach ($n in $notes) { Say $n }
foreach ($p in $problems) { if (-not $Quiet) { Write-Host "Sync problem: $p" -ForegroundColor Yellow } }

# A short log for when something needs looking into; kept small.
try {
    $log = Join-Path $AppRoot 'sync.log'
    if ((Test-Path -LiteralPath $log) -and (Get-Item -LiteralPath $log).Length -gt 200KB) { Remove-Item -LiteralPath $log -Force }
    $what = if ($Only) { "project $Only" } else { 'all' }
    $lines = @("$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss')) sync $what") + @($notes | ForEach-Object { "  $_" }) + @($problems | ForEach-Object { "  PROBLEM $_" })
    [IO.File]::AppendAllText($log, (($lines -join "`r`n") + "`r`n"))
} catch { }
exit [int](-not $result.ok)
