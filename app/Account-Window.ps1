# The window in which the user signs in to one more account of Claude, Codex or Google, or again to one that is there. The launcher opens it on a click under Accounts. The provider's own program does the signing in and the user types; this
# script answers nothing, sees no password and keeps no address. Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
#   -AI claude | codex | agy    -Number <n>: again to that account (0 = a new one)    -Quiet: does not wait for Enter (tests)
# Exit code 0: signed in.
param([Parameter(Mandatory = $true)][ValidateSet('claude', 'codex', 'agy')][string]$AI, [int]$Number = 0, [switch]$Quiet)
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Accounts.ps1')
$settings = Read-LocalSettings
$name = @{ claude = 'Claude'; codex = 'Codex (ChatGPT)'; agy = 'Google (agy)' }[$AI]
try { $Host.UI.RawUI.WindowTitle = "AI Launcher: sign in to $name" } catch { }
function Say([string]$text, [string]$color = 'Gray') { Write-Host $text -ForegroundColor $color }
# The provider's program in this window, with its keyboard and screen; gives its exit code.
function Start-SignIn([string]$exe, [string[]]$arguments) {
    $psi = New-Object Diagnostics.ProcessStartInfo $exe, (($arguments | ForEach-Object { Format-Argument $_ }) -join ' ')
    $psi.UseShellExecute = $false; $p = [Diagnostics.Process]::Start($psi); $p.WaitForExit(); $p.ExitCode
}
function Get-Who([int]$n) { (Invoke-Tool $NodeExe @($AccountReader, 'who', $AI, "$n")).Out.Trim() }
function Update-Reading { $p = Start-AccountRead; if ($p) { [void]$p.WaitForExit(60000) } }

function Add-Folder {
    $n = if ($Number) { $Number } else { New-AccountFolder $AI }; $dir = Get-AccountDir $AI $n
    if ($AI -eq 'agy' -and $n -gt 1 -and -not (Test-GoogleFolder)) { Say 'This version of agy can keep only one account on this computer, or your first account is signed out: then sign in to that one first. Nothing was changed.' Yellow; return $false }
    $env:GEMINI_API_KEY = $null; $env:GOOGLE_API_KEY = $null; $env:OPENAI_API_KEY = $null   # the plan, never a key
    $exe = Get-AgentExe $AI; if (-not $exe) { Say "$name is not installed on this computer. In the launcher: Settings, Set up this computer." Yellow; return $false }
    if ($AI -eq 'codex') { if ($dir) { $env:CODEX_HOME = $dir }; $code = Start-SignIn $NodeExe @($exe, 'login') }
    else { if ($dir) { $env:SSH_CONNECTION = $GoogleOverSsh }; $code = Start-SignIn $exe (@($(if ($dir) { "--gemini_dir=$dir" })) + @('login') | Where-Object { $_ }) }
    $env:CODEX_HOME = $null; $env:SSH_CONNECTION = $null
    if ($code -ne 0) { Say "Its program ended without a sign-in (code $code)." Yellow; return $false }
    $me = Get-Who $n
    if ($n -gt 1) {
        foreach ($o in @(Get-AccountNumbers $AI | Where-Object { $_ -ne $n })) {
            if (-not $me -or $me -ne (Get-Who $o)) { continue }
            Remove-AccountKeys $AI $dir; Say "That is the same account as $(Get-AccountName $AI $o), so it was not added. In the browser, choose the other one." Yellow; return $false
        }
        [IO.File]::WriteAllText((Join-Path $dir 'listed'), (Get-Date -Format 'yyyy-MM-dd HH:mm'))
    }
    $true
}
# Claude: a new account signs in beside the one in use, in a folder of its own for the moment, and cswap takes it from there.
function Add-Claude {
    $claude = Get-AgentExe 'claude'; if (-not $claude) { Say 'Claude Code is not installed on this computer.' Yellow; return $false }
    $env:ANTHROPIC_API_KEY = $null; $env:ANTHROPIC_AUTH_TOKEN = $null; $env:CLAUDE_CODE_OAUTH_TOKEN = $null; $env:CLAUDE_CONFIG_DIR = $null
    $cswap = Find-Cswap
    if (-not $cswap -and $Number) { return (Start-SignIn $claude @('auth', 'login')) -eq 0 }   # the only account there is
    if (-not $cswap) {
        Say 'Several Claude accounts need the small program cswap (claude-swap, free, from pypi.org). It keeps the sign-ins on this computer.'
        if ((Read-Host 'Install it now? (y/n)') -notmatch '^(y|j)') { return $false }
        $py = Find-Tool 'py.exe' @(); if (-not $py) { $py = Find-Tool 'python.exe' @() }
        if (-not $py) { Say 'That needs Python first: winget install Python.Python.3.13, then click Add an account again.' Yellow; return $false }
        [void](Start-SignIn $py @('-m', 'pip', 'install', '--user', '--quiet', 'pipx')); [void](Start-SignIn $py @('-m', 'pipx', 'install', 'claude-swap'))
        $cswap = Find-Cswap; if (-not $cswap) { Say 'The install did not work.' Yellow; return $false }
    }
    $list = { try { (Invoke-Tool $cswap @('list', '--json')).Out | ConvertFrom-Json } catch { } }
    $before = & $list; $env:PYTHONUTF8 = '1'
    if ($Number -and [int]$before.activeAccountNumber -eq $Number) {    # the computer's own sign-in is renewed where it is
        if ((Start-SignIn $claude @('auth', 'login')) -ne 0) { return $false }
        return (Invoke-Tool $cswap @('add')).Code -eq 0
    }
    if (-not @($before.accounts | Where-Object { $_ }).Count) { [void](Invoke-Tool $cswap @('add')) }   # first the one that is signed in now
    $had = [Math]::Max(1, @($before.accounts | Where-Object { $_ }).Count)
    $dir = Join-Path $AccountsDir "claude-new-$([guid]::NewGuid().ToString('N').Substring(0, 8))"; [void][IO.Directory]::CreateDirectory($dir)
    try {
        $env:CLAUDE_CONFIG_DIR = $dir
        if ((Start-SignIn $claude @('auth', 'login')) -ne 0 -or (Invoke-Tool $cswap @('add')).Code -ne 0) { return $false }
    } finally { $env:CLAUDE_CONFIG_DIR = $null; Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }   # cswap has it now
    if (-not $Number -and @((& $list).accounts).Count -le $had) { Say 'You signed in with an account that is on the list already, so there is no new one. In the browser, choose the other account.' Yellow; return $false }
    $true
}

$ok = $false; $only = New-Object Threading.Mutex($false, "Local\AI-Launcher-signin-$AI"); $mine = $false
try {
    try { $mine = $only.WaitOne(500) } catch [Threading.AbandonedMutexException] { $mine = $true }
    if (-not $mine) { throw "A sign-in window for $name is open already." }
    Say "$(if ($Number) { "Sign in again: $name, $(Get-AccountName $AI $Number)" } else { "Add an account: $name" })" White
    Say "`n1. Your browser opens. Sign in there with the account you want to $(if ($Number) { 'renew' } else { 'add' })."
    Say '   If it shows another account, choose "use another account", or copy the link from here into a private window.'
    Say '2. If this window asks for a code, copy it from the browser, paste it here (right click) and press Enter.'
    Say "3. Wait until this window says that it worked.`n"
    $ok = [bool]$(if ($AI -eq 'claude') { Add-Claude } else { Add-Folder })
    if ($ok) { Say "`nReading the plan..." DarkGray; Update-Reading }
} catch { Say $_.Exception.Message Yellow } finally { if ($mine) { $only.ReleaseMutex() } }
if ($ok) { Say "`nIt worked. The account is in the launcher under Accounts." Green } else { Say "`nNothing was added." Yellow }
if (-not $Quiet) { [void](Read-Host 'Press Enter to close this window') }
exit $(if ($ok) { 0 } else { 1 })
