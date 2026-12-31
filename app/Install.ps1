# One-time setup of the AI Launcher on a computer: Git, GitHub CLI and login, the workspace ~\Claude
# (this repo), Node, the AIs (Claude Code, Codex, agy, DeepSeek), desktop and Start menu shortcuts, then a first sync (workspace and chat history).
# Run it from a PowerShell window:  powershell -ExecutionPolicy Bypass -File "$HOME\Claude\app\Install.ps1"
# or from any other copy of the repo (see README.md): it then sets up ~\Claude itself and continues there.
# Safe to run again. Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
param([switch]$NoSync)
. (Join-Path $PSScriptRoot 'Common.ps1')
$Workspace = Join-Path $env:USERPROFILE 'Claude'
Add-Type -AssemblyName Microsoft.VisualBasic

function Remove-ToRecycleBin([string]$path) {
    if (Test-Path -LiteralPath $path -PathType Container) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($path, 'OnlyErrorDialogs', 'SendToRecycleBin') }
    elseif (Test-Path -LiteralPath $path) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, 'OnlyErrorDialogs', 'SendToRecycleBin') }
}

# Make ~\Claude a copy of the repo. Files already there are kept: a file the repo also has but with other
# content is renamed to "<name> (other computer).<ext>" first, so nothing is overwritten.
function Install-Workspace([string]$url) {
    New-Item -ItemType Directory -Force -Path $Workspace | Out-Null
    # The layout before 2026-12-17: the app in ~\Claude\claude-projects and Exams as its own repo.
    $old = Join-Path $Workspace 'claude-projects'
    if (Test-Path -LiteralPath (Join-Path $old 'Common.ps1')) {
        $keep = Join-Path $env:TEMP 'claude-projects-settings'
        New-Item -ItemType Directory -Force -Path $keep | Out-Null
        foreach ($f in @('local.json', 'history-state.json')) { if (Test-Path -LiteralPath (Join-Path $old $f)) { Copy-Item -LiteralPath (Join-Path $old $f) -Destination $keep -Force } }
        Remove-ToRecycleBin $old
        Write-Ok 'moved the old app folder claude-projects to the Recycle Bin (its chats copy is rebuilt in raw\chats)'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Workspace '.git'))) {
        $r = Invoke-Git $Workspace @('init', '-q', '-b', 'main')
        if ($r.Code -eq 0) { $r = Invoke-Git $Workspace @('remote', 'add', 'origin', $url) }
        if ($r.Code -ne 0) { Stop-Install "Could not set up $Workspace ($(Get-GitError $r))" }
    }
    $r = Invoke-Git $Workspace @('fetch', '-q', 'origin', 'main')
    if ($r.Code -ne 0) { Stop-Install "Could not download the repo ($(Get-GitError $r))" }
    # Copies of repos merged into this one become plain folders of it. If the copy has nothing beyond what was
    # merged, its files are already in the repo (some moved, e.g. Exams notes to wiki\courses), so they are removed;
    # files changed or added since stay.
    foreach ($g in Get-ChildItem -LiteralPath $Workspace -Directory -Force -ErrorAction SilentlyContinue) {
        $nested = Join-Path $g.FullName '.git'
        if ($g.Name -eq '.git' -or -not (Test-Path -LiteralPath $nested)) { continue }
        if ((ConvertTo-RepoName (Invoke-Git $g.FullName @('remote', 'get-url', 'origin')).Out) -notin @()) { continue }
        $head = (Invoke-Git $g.FullName @('rev-parse', 'HEAD')).Out
        $merged = $head -and (Invoke-Git $Workspace @('merge-base', '--is-ancestor', $head, 'origin/main')).Code -eq 0
        if ($merged) {
            $changed = @((Invoke-Git $g.FullName @('-c', 'core.quotepath=off', 'diff', '--name-only', 'HEAD')).Out -split "`r?`n" | Where-Object { $_ })
            foreach ($rel in (Invoke-Git $g.FullName @('-c', 'core.quotepath=off', 'ls-files')).Out -split "`r?`n") {
                if ($rel -and $rel -notin $changed) { Remove-Item -LiteralPath (Join-Path $g.FullName $rel) -Force -ErrorAction SilentlyContinue }
            }
        }
        Remove-ToRecycleBin $nested
        Get-ChildItem -LiteralPath $g.FullName -Directory -Recurse -Force | Sort-Object { $_.FullName.Length } -Descending |
            Where-Object { -not (Get-ChildItem -LiteralPath $_.FullName -Force) } | Remove-Item -Force
        if ($merged) { Write-Ok "$($g.Name) is part of this repo now (its own .git is in the Recycle Bin)" }
        else { Write-Ok "$($g.Name) had work that is not in this repo yet: its files stay as they are (its own .git is in the Recycle Bin); ask Claude to fold them into the wiki" }
    }
    $files = (Invoke-Git $Workspace @('-c', 'core.quotepath=off', 'ls-tree', '-r', 'origin/main')).Out -split "`r?`n"
    foreach ($line in $files) {
        if ($line -notmatch '^\d+ blob ([0-9a-f]+)\t(.+)$') { continue }
        $blob = $Matches[1]; $rel = $Matches[2]
        $f = Join-Path $Workspace $rel
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { continue }
        if ((Invoke-Git $Workspace @('hash-object', '--', $rel)).Out -eq $blob) { continue }
        $ext = [IO.Path]::GetExtension($f)
        $other = $f.Substring(0, $f.Length - $ext.Length) + ' (other computer)' + $ext
        Move-Item -LiteralPath $f -Destination $other -Force
        Write-Ok "kept this computer's $rel as $(Split-Path $other -Leaf)"
    }
    [void](Invoke-Git $Workspace @('reset', '-q', 'origin/main'))
    $r = Invoke-Git $Workspace @('checkout', '-q', '--', '.')
    if ($r.Code -ne 0) { Stop-Install "Could not fill $Workspace ($(Get-GitError $r))" }
    [void](Invoke-Git $Workspace @('branch', '-q', '-u', 'origin/main'))
    $keep = Join-Path $env:TEMP 'claude-projects-settings'
    foreach ($f in @('local.json', 'history-state.json')) {
        $from = Join-Path $keep $f; $to = Join-Path $Workspace "app\$f"
        if ((Test-Path -LiteralPath $from) -and -not (Test-Path -LiteralPath $to)) { Copy-Item -LiteralPath $from -Destination $to }
    }
}

function Write-Step([string]$text) { Write-Host ''; Write-Host "== $text" -ForegroundColor Cyan }
function Write-Ok([string]$text) { Write-Host "   $text" -ForegroundColor Green }
function Stop-Install([string]$text) { Write-Host "   $text" -ForegroundColor Red; exit 1 }

function Update-PathFromSystem {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Install-Package([string]$id) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { return }
    & winget install --id $id -e --source winget --accept-package-agreements --accept-source-agreements
    Update-PathFromSystem
}

Write-Step 'Git'
if (-not $GitExe) { Install-Package 'Git.Git'; $GitExe = Find-Tool 'git.exe' @("$env:ProgramFiles\Git\cmd\git.exe") }
if (-not $GitExe) { Stop-Install 'Git is missing. Install it from https://git-scm.com, then run this again.' }
Write-Ok $GitExe

Write-Step 'GitHub CLI'
if (-not $GhExe) { Install-Package 'GitHub.cli'; $GhExe = Find-Tool 'gh.exe' @("$env:ProgramFiles\GitHub CLI\gh.exe") }
if (-not $GhExe) { Stop-Install 'GitHub CLI is missing. Install it from https://cli.github.com, then run this again.' }
Write-Ok $GhExe

Write-Step 'GitHub login'
if ((Invoke-Gh $AppRoot @('auth', 'status', '--hostname', 'github.com')).Code -ne 0) {
    & $GhExe auth login --hostname github.com --git-protocol https --web
}
$login = (Invoke-Gh $AppRoot @('api', 'user', '--jq', '.login')).Out
if (-not $login) { Stop-Install 'Not logged in to GitHub. Run this again and finish the login in the browser.' }
# Lets git use the GitHub CLI login, so pulls and pushes never ask for a password.
[void](Invoke-Gh $AppRoot @('auth', 'setup-git', '--hostname', 'github.com'))
Write-Ok "logged in as $login"

Write-Step 'Name and email for commits'
if (-not (Invoke-Git $AppRoot @('config', '--global', 'user.email')).Out) {
    $u = (Invoke-Gh $AppRoot @('api', 'user')).Out | ConvertFrom-Json
    $name = if ($u.name) { $u.name } else { $u.login }
    [void](Invoke-Git $AppRoot @('config', '--global', 'user.name', $name))
    # GitHub's private address for this account, so no real email address goes into commits.
    [void](Invoke-Git $AppRoot @('config', '--global', 'user.email', "$($u.id)+$($u.login)@users.noreply.github.com"))
}
Write-Ok ((Invoke-Git $AppRoot @('config', '--global', 'user.name')).Out + ' <' + (Invoke-Git $AppRoot @('config', '--global', 'user.email')).Out + '>')

Write-Step "The workspace: $Workspace"
if (-not (Test-SamePath $RepoRoot $Workspace)) {
    # Run from a copy somewhere else (such as a download in TEMP): set up ~\Claude, then carry on from there.
    $url = (Invoke-Git $RepoRoot @('remote', 'get-url', 'origin')).Out
    if (-not $url) { Stop-Install "$RepoRoot is not a copy of the GitHub repo, so ~\Claude cannot be set up from it." }
    Install-Workspace $url
    Write-Ok "set up; continuing from $Workspace\app"
    & (Join-Path $Workspace 'app\Install.ps1') -NoSync:$NoSync
    exit $LASTEXITCODE
}
Write-Ok 'this computer works in this folder'

Write-Step 'Claude Code'
$claude = Find-Tool 'claude.exe' @((Join-Path $env:USERPROFILE '.local\bin\claude.exe'))
if (-not $claude) { $claude = (Get-Command claude -ErrorAction SilentlyContinue | Select-Object -First 1).Source }   # installed with npm
if (-not $claude) {
    $answer = Read-Host '   Claude Code is not installed. Install it now? (Y/n)'
    if ($answer -notmatch '^[nN]') {
        Invoke-RestMethod 'https://claude.ai/install.ps1' | Invoke-Expression
        Update-PathFromSystem
    }
} else { Write-Ok $claude }

if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { $env:Path += ';' + (Join-Path $env:USERPROFILE '.local\bin') }
if (Get-Command claude -ErrorAction SilentlyContinue) {
    $signedIn = $false
    try { $signedIn = [bool]((& claude auth status | Out-String | ConvertFrom-Json).loggedIn) } catch { }
    if (-not $signedIn) { Write-Host '   Sign in with the same Claude account as on your other computer.'; & claude auth login }
}

Write-Step 'Node (runs the memory, and Codex)'
if (-not $NodeExe) { Install-Package 'OpenJS.NodeJS.LTS'; $NodeExe = Find-Tool 'node.exe' @("$env:ProgramFiles\nodejs\node.exe") }
if (-not $NodeExe) { Write-Host '   Node is missing: no search, no list of old chats and no Codex until it is there (https://nodejs.org), then run this again.' -ForegroundColor Yellow }
else {
    $v = [string](Invoke-Tool $NodeExe @('--version')).Out
    if ($v -match '^v(\d+)\.(\d+)' -and ([int]$Matches[1] -gt 22 -or ([int]$Matches[1] -eq 22 -and [int]$Matches[2] -ge 13))) { Write-Ok "$NodeExe $v" }
    else { Write-Host "   Node $v is too old for the memory (22.13 or newer): winget upgrade OpenJS.NodeJS.LTS" -ForegroundColor Yellow }
}

Write-Step 'The other AIs (each optional; run this again at any time to add one)'
$npm = if ($NodeExe) { Join-Path (Split-Path $NodeExe) 'npm.cmd' }
if (-not (Get-AgentExe 'codex') -and $npm -and (Test-Path -LiteralPath $npm) -and (Read-Host '   Install Codex (needs a ChatGPT plan)? (Y/n)') -notmatch '^\s*[nN]') { & $npm install -g '@openai/codex' | Out-Host }
$codex = Get-AgentExe 'codex'
if ($codex) {
    if ((Invoke-Tool $NodeExe @($codex, 'login', 'status')).Code -ne 0) { Write-Host '   Sign in to Codex with the same ChatGPT account as on your other computer.'; & $NodeExe $codex login }
    Write-Ok 'Codex'
} else { Write-Host '   Codex: not installed' }
$agy = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
if (-not (Get-AgentExe 'agy') -and (Read-Host '   Install agy (Google Antigravity, needs a Google account)? (Y/n)') -notmatch '^\s*[nN]') {
    $f = Join-Path $env:TEMP "agy-install-$([guid]::NewGuid().ToString('N')).ps1"
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri 'https://antigravity.google/cli/install.ps1' -OutFile $f
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $f | Out-Host
    } catch { Write-Host "   $($_.Exception.Message)" -ForegroundColor Yellow }
    finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}
if (Test-Path -LiteralPath $agy) {
    $sig = Get-AuthenticodeSignature -LiteralPath $agy
    if ($sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match 'O=Google LLC') { Write-Ok 'agy (signed by Google; it asks for the login at its first start)' }
    else { Write-Host '   agy: its signature is not Google''s, do not use it' -ForegroundColor Red }
} elseif (-not (Get-AgentExe 'agy')) { Write-Host '   agy: not installed' }
if (Get-SealedKey 'deepseek') { Write-Ok 'DeepSeek key' }
else {
    $s = Read-Host '   DeepSeek key from platform.deepseek.com (hidden; Enter = later, in the app: Plans)' -AsSecureString
    if ($s.Length) { Set-SealedKey 'deepseek' (New-Object Net.NetworkCredential('', $s)).Password; Write-Ok 'DeepSeek key' }
}

Write-Step 'Where Claude opens'
$settings = Read-LocalSettings
if (-not $settings.app) {
    $hasApp = [bool](Get-AppxPackage -Name '*Claude*' -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'AnthropicClaude'))
    $default = if ($hasApp) { 'D' } else { 'T' }
    $answer = Read-Host "   Open Claude sessions in the [B]rowser, the [D]esktop app or the [T]erminal? (Enter = $default)"
    if (-not $answer) { $answer = $default }
    $settings.app = switch -Regex ($answer) { '^b' { 'browser' } '^d' { 'desktop' } default { 'terminal' } }
    Save-LocalSettings $settings
}
Write-Ok "Claude opens in the $(switch ($settings.app) { 'browser' { 'browser' } 'desktop' { 'desktop app' } default { 'terminal' } }) (change it at the top of the app)"

Write-Step 'Shortcuts'
foreach ($f in @(Update-AppShortcuts -Create)) { Write-Ok $f }

Write-Step 'Background sync'
# A scheduled task of this user keeps the computer and GitHub in step also while the launcher is closed (Common.ps1).
$settings = Read-LocalSettings
if ($settings.syncTask -eq 'off') { Write-Ok 'off (your choice; switch it on in the app: Settings)' }
else {
    try { Write-Ok (Update-SyncTask); $settings.syncTask = $SyncTaskVersion; Save-LocalSettings $settings }
    catch { Write-Host "   Not set up: $($_.Exception.Message)" -ForegroundColor Yellow }
}


if (-not $NoSync) {
    Write-Step 'First sync with GitHub (project repos and chat history)'
    & (Join-Path $AppRoot 'Sync.ps1')
}
if (Test-Brain) {
    Write-Step 'The memory: indexing the wiki and the chats (under a minute)'
    Write-Ok (Invoke-Brain @('index')).Out
}

Write-Step 'Done'
Write-Host "   Open '$AppName' from the desktop or the Start menu."
