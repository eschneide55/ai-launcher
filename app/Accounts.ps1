# Several accounts and plans at Claude, Codex, Google (agy) and DeepSeek. Dot-sourced after Common.ps1 by the
# launcher, Session.ps1 and the sign-in window (Account-Window.ps1). Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
#   Claude    cswap (claude-swap) keeps the sign-ins. A session runs as one of them in its own tab ("cswap run <n>"); the computer's own
#             sign-in and every other session stay as they are, and all accounts share the chats and settings of ~\.claude.
#   Codex     account 1 is ~\.codex; each further one has a folder, given to Codex as CODEX_HOME.
#   Google    account 1 is in the credential store of Windows; each further one has a folder (--gemini_dir). agy keeps a sign-in in that
#             folder only when it believes to be used over SSH. Neither is documented, so Test-GoogleFolder looks before every sign-in.
#   DeepSeek  a sealed key each (Get-SealedKey: deepseek, deepseek-2, ...).
# The folders are those of the company (HQ\scripts\ProviderAccounts.ps1), ~\.ai-launcher-accounts\codex-2, google-2 and so on: signed in
# once, an account is there for both. Which one is in use is chosen for each of the two on its own.
# How full they are: accounts.mjs, kept in %LOCALAPPDATA%\AI-Launcher\accounts.json. Choice and names: local.json (this computer only).
$AccountsDir = Join-Path $env:USERPROFILE '.ai-launcher-accounts'
$AccountsFile = Join-Path $KeyDir 'accounts.json'
$AccountReader = Join-Path $AppRoot 'accounts.mjs'
$AccountFolders = @{ codex = 'codex'; agy = 'google' }
$AccountAIs = 'claude', 'codex', 'agy', 'deepseek'
$AccountTitle = @{ claude = 'Claude'; codex = 'Codex'; agy = 'Google'; deepseek = 'DeepSeek' }
$CodexSandbox = '.sandbox', '.sandbox-bin', '.sandbox-secrets'
$GoogleKeyFiles = 'antigravity-oauth-token-unified', 'antigravity-oauth-token', 'antigravity-oauth-token-unified-session'

function Find-Cswap {
    if ($null -ne $env:AI_LAUNCHER_CSWAP) { return $env:AI_LAUNCHER_CSWAP }   # tests
    Find-Tool 'cswap.exe' @((Join-Path $env:USERPROFILE '.local\bin\cswap.exe'))
}
function Get-AccountDir([string]$ai, [int]$n) { if ($n -gt 1 -and $AccountFolders[$ai]) { Join-Path $AccountsDir "$($AccountFolders[$ai])-$n" } else { '' } }
function Get-CodexHome([int]$n) { $d = Get-AccountDir 'codex' $n; if ($d) { $d } elseif ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' } }
function Get-KeyName([int]$n) { if ($n -gt 1) { "deepseek-$n" } else { 'deepseek' } }
# The accounts that are there, by number. Claude's are known from the last reading: only cswap knows them.
function Get-AccountNumbers([string]$ai) { Get-Once "numbers $ai" { Read-AccountNumbers $ai } }
function Read-AccountNumbers([string]$ai) {
    switch ($ai) {
        'claude' { @((Read-Accounts).claude.accounts | Where-Object { $_ } | ForEach-Object { [int]$_.n }) }
        'deepseek' { @(Get-ChildItem -LiteralPath $KeyDir -Filter 'deepseek*.key' -File -ErrorAction SilentlyContinue | ForEach-Object { if ($_.BaseName -match '^deepseek(?:-(\d{1,3}))?$') { if ($Matches[1]) { [int]$Matches[1] } else { 1 } } } | Sort-Object) }
        default {
            1
            Get-ChildItem -LiteralPath $AccountsDir -Directory -Filter "$($AccountFolders[$ai])-*" -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '-(\d{1,3})$' -and [int]$Matches[1] -gt 1 -and (Test-Path -LiteralPath (Join-Path $_.FullName 'listed')) } |
                ForEach-Object { [int]($_.Name -replace '^.*-') } | Sort-Object
        }
    }
}

# ---------- how full they are ----------
$script:accountsRead = $null; $script:accountsStamp = $null
function Read-Accounts { if ($null -ne $script:once -and $script:once.ContainsKey('read')) { return $script:accountsRead }; if ($null -ne $script:once) { $script:once['read'] = 1 }
    $f = Get-Item -LiteralPath $AccountsFile -ErrorAction SilentlyContinue
    $stamp = if ($f) { "$($f.LastWriteTimeUtc.Ticks)" } else { '' }
    if ($stamp -ne $script:accountsStamp) { try { $script:accountsRead = if ($f) { [IO.File]::ReadAllText($AccountsFile) | ConvertFrom-Json } else { $null }; $script:accountsStamp = $stamp } catch { } }
    $script:accountsRead
}
# Asks all of them again, in the background; the answer lies in $AccountsFile some seconds later. Gives the process.
function Start-AccountRead {
    if (-not $NodeExe) { return $null }
    [void][IO.Directory]::CreateDirectory($KeyDir)
    $psi = New-Object System.Diagnostics.ProcessStartInfo $NodeExe
    $psi.Arguments = "`"$AccountReader`" read `"$AccountsFile`""; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $keys = @{}; foreach ($n in @(Get-AccountNumbers 'deepseek')) { $k = Get-SealedKey (Get-KeyName $n); if ($k) { $keys["$n"] = $k } }
    $psi.EnvironmentVariables['DEEPSEEK_KEYS'] = ConvertTo-Json -Compress -InputObject $keys   # (only this process sees it)
    try { [System.Diagnostics.Process]::Start($psi) } catch { $null }
}
function Get-UnixTime { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
# The part that is used of the fullest window; one that has started anew since the reading counts as empty.
function Get-AccountUsed($a) {
    $now = Get-UnixTime; $most = 0.0
    foreach ($l in @($a.limits)) { if ($l -and (-not $l.resets -or [long]$l.resets -gt $now)) { $most = [Math]::Max($most, [double]$l.used) } }
    if ($a.empty) { 1.0 } else { $most }
}
function Test-AccountFull($a) { (Get-AccountUsed $a) -ge 0.995 }

# ---------- which one ----------
function Get-AccountChoice([string]$ai) {
    if (-not ($settings.accounts -is [Collections.IDictionary])) { $settings.accounts = @{} }
    if (-not ($settings.accounts[$ai] -is [Collections.IDictionary])) { $settings.accounts[$ai] = @{ use = 0; auto = $true; names = @{} } }
    $settings.accounts[$ai]
}
$script:companyNames = $null
function Get-AccountName([string]$ai, [int]$n) {
    $own = [string](Get-AccountChoice $ai).names["$n"]; if ($own) { return $own }
    if ($null -eq $script:companyNames) {                          # the names given in the company's office count here too
        $script:companyNames = @{}
        try {
            $l = [IO.File]::ReadAllText((Join-Path $RepoRoot 'HQ\policy\limits.json')) | ConvertFrom-Json
            foreach ($x in @('claude', $l.claudeAccounts.labels), @('codex', $l.accounts.codex.labels), @('agy', $l.accounts.antigravity.labels)) { if ($x[1]) { foreach ($p in $x[1].PSObject.Properties) { $script:companyNames["$($x[0]) $($p.Name)"] = [string]$p.Value } } }
        } catch { }
    }
    $theirs = $script:companyNames["$ai $n"]; if ($theirs) { return $theirs }
    "$($AccountTitle[$ai]) $(if ($n -ge 1 -and $n -le 26) { [char](64 + $n) } else { $n })"
}
function Get-Accounts([string]$ai) { Get-Once "accounts $ai" { Read-AccountList $ai } }       # each account there is, with what the last reading said of it
function Read-AccountList([string]$ai) {
    $r = (Read-Accounts).$ai
    foreach ($n in @(Get-AccountNumbers $ai)) {
        $a = @($r.accounts | Where-Object { $_ -and [int]$_.n -eq $n })[0]
        if ($a) { $a } else { [pscustomobject]@{ n = $n; plan = ''; signedIn = $true; limits = @(); ends = 0; old = $true } }
    }
}
# The one the user has chosen: else the computer's own sign-in.
function Get-ChosenAccount([string]$ai) {
    $all = @(Get-AccountNumbers $ai); if (-not $all.Count) { return 0 }
    $n = [int](Get-AccountChoice $ai).use; if ($n -in $all) { return $n }
    $own = [int](Read-Accounts).$ai.here; if ($own -in $all) { $own } else { $all[0] }
}
# When the plan is full only the plan changes, never the AI or the model. Does this account have the model? Codex keeps
# a list of its models per account. Fable is paid extra on a smaller Claude plan, so a chat with it goes only to a Max, Ultra or team plan.
function Test-AccountModel([string]$ai, $a, [string]$model) {
    if (-not $model) { return $true }
    if ($ai -eq 'claude' -and $model -like '*fable*') { return [string]$a.plan -match '^(Max|Ultra|Team|Enterprise)' }
    if ($ai -eq 'codex') { try { return [IO.File]::ReadAllText((Join-Path (Get-CodexHome ([int]$a.n)) 'models_cache.json')).Contains("`"$model`"") } catch { return $true } }
    $true
}
function Test-AccountReady([string]$ai, [int]$n, [string]$model = '') { $a = Get-Accounts $ai | Where-Object { [int]$_.n -eq $n } | Select-Object -First 1; [bool]($a -and $a.signedIn -ne $false -and -not (Test-AccountFull $a) -and (Test-AccountModel $ai $a $model)) }
# The best of the others: one with a paid plan before a free one, then the one with the most left. 0: none has room.
function Get-NextAccount([string]$ai, [int]$not, [string]$model = '') {
    $next = Get-Accounts $ai | Where-Object { [int]$_.n -ne $not -and $_.signedIn -ne $false -and -not (Test-AccountFull $_) -and (Test-AccountModel $ai $_ $model) } | Sort-Object { [string]$_.plan -eq 'Free' }, { Get-AccountUsed $_ }, { [int]$_.n } | Select-Object -First 1
    if ($next) { [int]$next.n } else { 0 }
}
# The one a session gets: the wanted one (0: the chosen one); when that is full or signed out, and changing by itself is on, the best of the
# others. Is none better, it stays.
function Get-AccountNow([string]$ai, [string]$model = '', [int]$want = 0) { Get-Once "now $ai $model $want" { Find-AccountNow $ai $model $want } }
function Find-AccountNow([string]$ai, [string]$model, [int]$want) {
    $n = if ($want -gt 0 -and $want -in @(Get-AccountNumbers $ai)) { $want } else { Get-ChosenAccount $ai }
    if (@(Get-AccountNumbers $ai).Count -lt 2 -or -not (Get-AccountChoice $ai).auto -or (Test-AccountReady $ai $n)) { return $n }
    $next = Get-NextAccount $ai $n $model; if ($next) { $next } else { $n }
}
# Everything the page shows of them.
function Get-AccountView([string]$ai) {
    $c = Get-AccountChoice $ai; $r = (Read-Accounts).$ai; $use = Get-ChosenAccount $ai
    $why = ''
    if (-not (Get-AgentExe $ai)) { $why = "$($AccountTitle[$ai]) is not installed on this computer: Settings, Set up this computer." }
    elseif (-not $NodeExe) { $why = 'The accounts need Node on this computer: Settings, Set up this computer.' }
    @{ use = $use; now = (Get-AccountNow $ai); auto = [bool]$c.auto; problem = $why; several = ($ai -ne 'claude' -or [bool](Find-Cswap)); list = @(foreach ($a in @(Get-Accounts $ai)) {
        $n = [int]$a.n
        @{ n = $n; name = (Get-AccountName $ai $n); plan = [string]$a.plan; signedIn = $a.signedIn -ne $false; full = (Test-AccountFull $a); used = (Get-AccountUsed $a); old = [bool]$a.old; ends = [long]$a.ends; left = [string]$a.left
            here = $(if ($ai -eq 'claude') { $n -eq [int]$r.here } else { $n -eq 1 -and $ai -ne 'deepseek' }); limits = @(foreach ($l in @($a.limits)) { if ($l) { @{ name = [string]$l.name; used = [double]$l.used; resets = [long]$l.resets } } }) }
    }) }
}

# ---------- the account a chat ran on ----------
function Get-Mark([string]$text) {                                 # as in accounts.mjs
    if (-not $text) { return '' }
    $h = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($text.ToLowerInvariant()))
    (($h | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 12)
}
function Find-CodexChat([string]$id) {                             # in the folders of all accounts; the longest is the newest
    if ($id -notmatch '^[\w-]{8,80}$') { return }
    foreach ($n in @(Get-AccountNumbers 'codex')) {
        $f = Get-ChildItem -LiteralPath (Join-Path (Get-CodexHome $n) 'sessions') -Filter "rollout-*$id.jsonl" -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($f) { [pscustomobject]@{ n = $n; file = $f.FullName; size = $f.Length } }
    }
}
# 0 = nobody knows. Claude Code notes the owner in the chat (a line "session-owner", seen in 2.1.358, not documented).
function Get-ChatAccount([string]$ai, [string]$id, [string]$file = '') {
    try {
        switch ($ai) {
            'claude' {
                if (-not $file -or -not (Test-Path -LiteralPath $file)) { return 0 }
                foreach ($t in (Read-Piece $file 400000), (Read-Piece $file 100000 -Start)) {
                    $m = [regex]::Matches($t, '"type":"session-owner"[^\n]*?"organizationUuid":"([0-9a-fA-F-]{36})"'); if (-not $m.Count) { continue }
                    $who = Get-Mark $m[$m.Count - 1].Groups[1].Value
                    $a = @((Read-Accounts).claude.accounts | Where-Object { $_ -and [string]$_.owner -eq $who }); if ($a.Count -eq 1) { return [int]$a[0].n } else { return 0 }
                }
            }
            'codex' { $f = Find-CodexChat $id | Sort-Object size -Descending | Select-Object -First 1; if ($f) { return [int]$f.n } }
            'agy' { foreach ($n in @(Get-AccountNumbers 'agy')) { $d = if ($n -gt 1) { Get-AccountDir 'agy' $n } else { Join-Path $env:USERPROFILE '.gemini' }; if (Test-Path -LiteralPath (Join-Path $d "antigravity-cli\conversations\$id.db")) { return $n } } }
        }
    } catch { }
    0
}

# ---------- starting a session on one (Session.ps1) ----------
# DeepSeek answers through Claude Code: the same program and chats, another service (https://api-docs.deepseek.com, Claude Code guide, read
# 2026-12-27). The variables that make it so.
function Get-DeepSeekVars([int]$n, [string]$model) {
    @{ ANTHROPIC_BASE_URL = 'https://api.deepseek.com/anthropic'; ANTHROPIC_AUTH_TOKEN = [string](Get-SealedKey (Get-KeyName $n)); ANTHROPIC_MODEL = $model; ANTHROPIC_DEFAULT_OPUS_MODEL = $model; ANTHROPIC_DEFAULT_SONNET_MODEL = $model
        ANTHROPIC_DEFAULT_HAIKU_MODEL = 'deepseek-flash'; CLAUDE_CODE_SUBAGENT_MODEL = 'deepseek-flash' }
}
$GoogleOverSsh = '127.0.0.1 1 127.0.0.1 22'
# A Codex chat goes on in the folder of another account once it lies there too.
function Copy-CodexChat([string]$id, [int]$n) {
    $all = @(Find-CodexChat $id | Sort-Object size -Descending); if (-not $all.Count -or [int]$all[0].n -eq $n) { return }
    $from = $all[0]; $rel = $from.file.Substring((Join-Path (Get-CodexHome $from.n) 'sessions').Length).TrimStart('\')
    $to = Join-Path (Join-Path (Get-CodexHome $n) 'sessions') $rel
    [void][IO.Directory]::CreateDirectory((Split-Path $to)); Copy-Item -LiteralPath $from.file -Destination $to -Force
}
# The user's own Codex settings for a further account, whose folder has none: model and effort (when that account has the model), which
# folders are trusted, and MCP servers. Plugins stay out: they lie in the first folder.
function Get-CodexOwnSettings([int]$n) {
    if ($n -le 1) { return '' }
    $out = @{ top = @(); rest = @() }; $keep = $true; $top = $true; $models = ''
    try { $models = [IO.File]::ReadAllText((Join-Path (Get-CodexHome $n) 'models_cache.json')) } catch { }
    try {
        foreach ($l in [IO.File]::ReadAllLines((Join-Path $env:USERPROFILE '.codex\config.toml'))) {
            if ($l -match '^\s*\[') { $top = $false; $keep = $l -match '^\s*\[(projects\.|mcp_servers\.(?!node_repl))' }
            if ($top) {
                if ($l -match '^\s*(model|model_reasoning_effort|model_reasoning_summary|model_verbosity|approval_policy|sandbox_mode|personality)\s*=\s*(.+)$') {
                    if ($Matches[1] -like 'model*' -and $models -and $out.top.Count -eq 0 -and $Matches[1] -ne 'model') { continue }
                    if ($Matches[1] -eq 'model' -and -not ($models -and $models.Contains("`"$($Matches[2].Trim().Trim('"', "'"))`""))) { continue }
                    $out.top += $l
                }
            } elseif ($keep) { $out.rest += $l }
        }
    } catch { }
    $out
}

# ---------- adding, renewing, removing ----------
$AccountNamePattern = '\A[\p{L}\p{N}][\p{L}\p{N} ._+&()-]{0,23}\z'   # no @: never an address
function Start-AccountWindow([string]$ai, [int]$n) {               # a window in which the provider's own program signs in; the user types there
    Start-Process powershell.exe -WorkingDirectory $env:USERPROFILE -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $AppRoot 'Account-Window.ps1')`"", '-AI', $ai, '-Number', $n)
}
# The lowest free number; a folder whose sign-in was broken off is used again.
function New-AccountFolder([string]$ai) {
    $all = @(Get-AccountNumbers $ai); $n = 2; while ($n -in $all) { $n++ }
    $dir = Get-AccountDir $ai $n; [void][IO.Directory]::CreateDirectory($dir)
    if ($ai -eq 'codex') {
        # The sandbox users of Windows exist once per computer with one password: a second folder that set them up again would lock out
        # the first one, so it gets links to the first one's sandbox folders (found by the company, 2026-12-24).
        $first = Join-Path $env:USERPROFILE '.codex'
        foreach ($d in $CodexSandbox) {
            if (-not (Test-Path -LiteralPath (Join-Path $first $d))) { throw 'Codex has not set up its sandbox on this computer yet: start a session with Codex once, then add the account.' }
            if (-not (Test-Path -LiteralPath (Join-Path $dir $d))) { [void](New-Item -ItemType Junction -Path (Join-Path $dir $d) -Value (Join-Path $first $d)) }
        }
        [IO.File]::WriteAllText((Join-Path $dir 'config.toml'), "cli_auth_credentials_store = 'file'`n[windows]`nsandbox = 'elevated'`n")
    }
    # what an AI starts in its sandbox cannot read the sign-in
    try { & icacls.exe $dir /deny "CodexSandboxUsers:$(if ($ai -eq 'codex') { '(OI)(IO)(R)' } else { '(OI)(CI)(R)' })" 2>&1 | Out-Null } catch { }
    $n
}
function Remove-AccountKeys([string]$ai, [string]$dir) {
    foreach ($k in $(if ($ai -eq 'codex') { 'auth.json' } else { $GoogleKeyFiles | ForEach-Object { "antigravity-cli\$_" } })) { $f = Join-Path $dir $k; if ([IO.File]::Exists($f)) { [IO.File]::Delete($f) } }
}
# Takes an account off this computer: its sign-in is deleted, its folder with the chats is set aside. The account itself stays as it is.
function Remove-Account([string]$ai, [int]$n) {
    if ($n -notin @(Get-AccountNumbers $ai)) { throw 'There is no such account.' }
    switch ($ai) {
        'claude' {
            if ([int](Read-Accounts).claude.here -eq $n) { throw 'This is the sign-in of the computer itself. Make another one that first.' }
            $psi = New-Object System.Diagnostics.ProcessStartInfo (Find-Cswap), "remove $n"   # it asks once: y
            $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
            $p = [System.Diagnostics.Process]::Start($psi); $p.StandardInput.WriteLine('y'); $p.StandardInput.Close(); [void]$p.StandardOutput.ReadToEndAsync(); [void]$p.StandardError.ReadToEndAsync()
            if (-not $p.WaitForExit(30000)) { $p.Kill(); $p.WaitForExit() }
            if ($p.ExitCode -ne 0) { throw 'It could not be removed. Is a Claude session still open on it?' }
        }
        'deepseek' { Set-SealedKey (Get-KeyName $n) '' }
        default {
            if ($n -le 1) { throw 'This is the sign-in of the computer itself, which your own programs use too: sign out there.' }
            $dir = Get-AccountDir $ai $n; $aside = "$dir-removed-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
            try { [IO.Directory]::Move($dir, $aside) } catch { throw 'A session is still open on this account. End it first.' }
            Remove-AccountKeys $ai $aside
            foreach ($d in $CodexSandbox) { $l = Join-Path $aside $d; if ([IO.Directory]::Exists($l) -and ([IO.File]::GetAttributes($l) -band [IO.FileAttributes]::ReparsePoint)) { [IO.Directory]::Delete($l) } }   # only the links, never what they lead to
        }
    }
    $c = Get-AccountChoice $ai; $c.names.Remove("$n"); if ([int]$c.use -eq $n) { $c.use = 0 }
}
# The sign-in of the computer itself: what "claude" in any terminal uses. Sessions that are open on it change with it.
function Set-ComputerAccount([int]$n) {
    $r = Invoke-Tool (Find-Cswap) @('switch', "$n", '--json')
    if ($r.Code -ne 0) { throw 'The sign-in could not be changed.' }
}
# Does this version of agy keep a sign-in in the folder it is given? Else a further sign-in would replace the user's own. A new, empty folder
# is asked each time: it must say "not signed in" while an account that is there says "signed in".
function Test-GoogleFolder {
    $exe = Get-AgentExe 'agy'; $was = $env:SSH_CONNECTION
    $says = { param($a) $r = Invoke-Tool $exe (@($a | Where-Object { $_ }) + @('login', '--status')); if ("$($r.Out)$($r.Err)" -match '(?i)not signed in') { 'out' } elseif ($r.Code -eq 0) { 'in' } }
    $empty = Join-Path ([IO.Path]::GetTempPath()) "ai-launcher-google-$([guid]::NewGuid().ToString('N'))"; [void][IO.Directory]::CreateDirectory($empty)
    try {
        $env:SSH_CONNECTION = $GoogleOverSsh; if ((& $says "--gemini_dir=$empty") -ne 'out') { return $false }
        foreach ($n in @(Get-AccountNumbers 'agy')) { $env:SSH_CONNECTION = if ($n -gt 1) { $GoogleOverSsh } else { $was }; if ((& $says $(if ($n -gt 1) { "--gemini_dir=$(Get-AccountDir 'agy' $n)" })) -eq 'in') { return $true } }
        $false
    } finally { $env:SSH_CONNECTION = $was; try { [IO.Directory]::Delete($empty, $true) } catch { } }
}
