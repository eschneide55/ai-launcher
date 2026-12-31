@echo off
rem Sets up the AI Launcher on a Windows computer: copy this one file there and double-click it. It holds no password or key.
rem Setup-AI-Launcher.cmd check   only says what is there and what is missing
set "KSETUP=%~f0"
set "KMODE=%~1"
title AI Launcher setup
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:KSETUP); & ([scriptblock]::Create($s.Substring($s.LastIndexOf('#PS'+'#')+4)))"
set "KCODE=%ERRORLEVEL%"
echo.
if /i not "%KMODE%"=="check" pause
exit /b %KCODE%
#PS#
$template = 'eschneide55/ai-launcher'          # this app, public; your own workspace is a private repo of yours, made below
$app = Join-Path $env:USERPROFILE 'Claude\app'
$check = $env:KMODE -eq 'check'
function Update-Path { $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User') }
function Stop-Setup([string]$t) { Write-Host ''; Write-Host "Stopped: $t" -ForegroundColor Red; Write-Host 'Nothing is broken. Fix this, then start the file again; it goes on where it stopped.'; exit 1 }
Write-Host 'AI Launcher setup' -ForegroundColor Cyan
if (-not $check) { Write-Host 'About 15 minutes. Windows and your browser will ask you a few things.' }

$tools = @(@('git', 'Git.Git', 'Git'), @('gh', 'GitHub.cli', 'GitHub CLI'))
foreach ($t in $tools) {
    if (Get-Command $t[0] -ErrorAction SilentlyContinue) { Write-Host "ok: $($t[2])"; continue }
    if ($check) { Write-Host "missing: $($t[2])" -ForegroundColor Yellow; continue }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Stop-Setup 'winget is missing. Update "App Installer" in the Microsoft Store.' }
    Write-Host "Installing $($t[2]) ..."
    & winget install --id $t[1] -e --source winget --accept-package-agreements --accept-source-agreements | Out-Host
    Update-Path
    if (-not (Get-Command $t[0] -ErrorAction SilentlyContinue)) { Stop-Setup "$($t[2]) could not be installed." }
}
$there = (Test-Path -LiteralPath (Join-Path $app 'Install.ps1')) -and (Test-Path -LiteralPath (Join-Path $env:USERPROFILE 'Claude\.git'))
if ($check) {
    if ($there) { Write-Host "ok: workspace $env:USERPROFILE\Claude" } else { Write-Host 'missing: the workspace' -ForegroundColor Yellow }
    foreach ($x in @(@('Node', 'node'), @('Claude Code', 'claude'), @('Codex', 'codex'), @('agy', 'agy'))) {
        if (Get-Command $x[1] -ErrorAction SilentlyContinue) { Write-Host "ok: $($x[0])" } else { Write-Host "missing: $($x[0])" -ForegroundColor Yellow }
    }
    exit [int](-not $there)
}
$null = & gh auth status --hostname github.com 2>$null
if ($LASTEXITCODE) {
    Write-Host 'Log in to GitHub: copy the code shown below into the browser page that opens.' -ForegroundColor Cyan
    & gh auth login --hostname github.com --git-protocol https --web
    $null = & gh auth status --hostname github.com 2>$null
    if ($LASTEXITCODE) { Stop-Setup 'the GitHub login did not finish.' }
}
$install = Join-Path $app 'Install.ps1'
if (-not $there) {
    $copy = Join-Path $env:TEMP ('claude-setup-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    Write-Host 'Downloading the workspace ...'
    $me = [string](& gh api user --jq .login); if (-not $me) { Stop-Setup 'GitHub did not say who you are.' }
    $repo = "$me/ai-projects"; $private = [string](& gh api "repos/$repo" --jq .private 2>$null)
    if ($private -eq 'false') { Stop-Setup "$repo is public. Make it private first: your notes go there." }
    if ($private -eq 'true') { & gh repo clone $repo $copy -- -q; if ($LASTEXITCODE) { Stop-Setup 'the download from GitHub failed.' } }
    else {
        # The first computer: the app and the empty wiki become a private repo of yours, and the chats get one beside it.
        & gh repo clone $template $copy -- -q --depth 1; if ($LASTEXITCODE) { Stop-Setup 'the download from GitHub failed.' }
        Remove-Item -LiteralPath (Join-Path $copy '.git') -Recurse -Force
        $u = & gh api user | ConvertFrom-Json; $by = @('-c', "user.name=$me", '-c', "user.email=$($u.id)+$me@users.noreply.github.com")
        & git -C $copy init -q -b main; & git -C $copy add -A; & git -C $copy @by commit -q -m 'AI Launcher'
        Write-Host "Making the private repo $repo ..."
        & gh repo create $repo --private --source $copy --push | Out-Null; if ($LASTEXITCODE) { Stop-Setup "the repo $repo could not be made." }
    }
    & gh api "repos/$me/ai-chats" --silent 2>$null | Out-Null; if ($LASTEXITCODE) { & gh repo create "$me/ai-chats" --private | Out-Null; if ($LASTEXITCODE) { Stop-Setup "the repo $me/ai-chats could not be made." } }
    $install = Join-Path $copy 'app\Install.ps1'
}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $install
# judged by what is there: its exit code can come from a small step that failed, such as one sync
if (-not (Test-Path -LiteralPath (Join-Path $app 'brain\brain.mjs'))) { Stop-Setup 'the workspace setup did not finish (see above).' }
Write-Host ''
Write-Host 'Everything is set up. Open AI Launcher from the desktop.' -ForegroundColor Green
exit 0
