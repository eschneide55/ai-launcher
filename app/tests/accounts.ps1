# Test: several accounts and plans (Accounts.ps1, accounts.mjs, Account-Window.ps1, Session.ps1 -Account). Everything happens in a made-up
# home folder with stand-ins for cswap, claude, codex and agy: no real sign-in is read, changed or used.
#   powershell -ExecutionPolicy Bypass -File app\tests\accounts.ps1        (20 seconds; keep this file ASCII)
$app = Split-Path $PSScriptRoot; $script:pass = 0; $script:fail = 0; $took = [Diagnostics.Stopwatch]::StartNew()
function Check([string]$name, [bool]$ok, $saw) { if ($ok) { $script:pass++; Write-Host "PASS $name" } else { $script:fail++; Write-Host "FAIL $name   saw: $saw" } }
$tmp = Join-Path ([IO.Path]::GetTempPath()) "accounts-test-$PID"; $bin = "$tmp\bin"; $was = @{}
$node = (Get-Command node.exe -ErrorAction Stop).Source
foreach ($d in 'bin', 'local\AI-Launcher', 'roaming\npm\node_modules\@openai\codex\bin', 'repo\HQ\policy', 'home\.codex\sessions\2026\12\30', 'home\.codex\.sandbox', 'home\.codex\.sandbox-bin', 'home\.codex\.sandbox-secrets', 'home\.gemini\antigravity-cli\conversations', 'work') { [void][IO.Directory]::CreateDirectory("$tmp\$d") }
foreach ($v in 'USERPROFILE', 'HOME', 'LOCALAPPDATA', 'APPDATA', 'Path', 'CODEX_HOME', 'CLAUDE_CONFIG_DIR', 'SSH_CONNECTION', 'AI_LAUNCHER_CSWAP', 'AI_LAUNCHER_CLAUDE', 'AI_LAUNCHER_CODEX', 'AI_LAUNCHER_AGY', 'AI_LAUNCHER_DEEPSEEK', 'STUB') { $was[$v] = [Environment]::GetEnvironmentVariable($v) }
function Set-Text([string]$f, [string]$t) { [void][IO.Directory]::CreateDirectory((Split-Path $f)); [IO.File]::WriteAllText($f, $t) }

# The stand-ins. Each writes down how it was called; what they say of an account lies in $tmp\*.json.
Set-Text "$bin\cswap.mjs" @'
import fs from 'node:fs'; const T = process.env.STUB, a = process.argv.slice(2), f = T + '\\cswap.json', j = JSON.parse(fs.readFileSync(f, 'utf8'));
let said = ''; if (a[0] === 'remove') said = fs.readFileSync(0, 'utf8').trim(); fs.appendFileSync(T + '\\calls.txt', `cswap ${a.join(' ')}${said ? ' <' + said : ''}\n`);
if (fs.existsSync(T + '\\silent')) process.exit(1);
if (a[0] === 'list') console.log(JSON.stringify(j));
if (a[0] === 'add') { const d = process.env.CLAUDE_CONFIG_DIR, who = d ? fs.readFileSync(d + '\\who', 'utf8') : 'org-1'; if (!j.accounts.some(x => x.organizationUuid === who)) j.accounts.push({ number: j.accounts.length + 1, email: 'new@example.com', organizationUuid: who, plan: { label: 'Pro' }, usageStatus: 'ok', usage: { fiveHour: { pct: 0 }, sevenDay: { pct: 0 } } }); fs.writeFileSync(f, JSON.stringify(j)); }
if (a[0] === 'remove') { if (said !== 'y') process.exit(3); j.accounts = j.accounts.filter(x => x.number !== +a[1]); fs.writeFileSync(f, JSON.stringify(j)); }
if (a[0] === 'switch') { j.activeAccountNumber = +a[1]; fs.writeFileSync(f, JSON.stringify(j)); }
'@
Set-Text "$bin\claude.mjs" @'
import fs from 'node:fs'; const T = process.env.STUB, d = process.env.CLAUDE_CONFIG_DIR; fs.appendFileSync(T + '\\calls.txt', `claude ${process.argv.slice(2).join(' ')} in ${d ? 'a new folder' : 'its own'}\n`);
if (process.argv[2] === 'auth' && d) fs.writeFileSync(d + '\\who', fs.readFileSync(T + '\\signs-in-as', 'utf8'));
'@
$codexStub = "$tmp\roaming\npm\node_modules\@openai\codex\bin\codex.js"
Set-Text $codexStub @'
const fs = require('fs'), path = require('path'), T = process.env.STUB, home = process.env.CODEX_HOME || path.join(process.env.USERPROFILE, '.codex'), auth = path.join(home, 'auth.json');
if (process.argv[2] === 'login') { fs.writeFileSync(auth, fs.readFileSync(T + '\\signs-in-as', 'utf8')); process.exit(0); }
let who = ''; try { who = fs.readFileSync(auth, 'utf8'); } catch { } const plan = { a: ['plus', 100, 300], b: ['free', 2, 43200], c: ['pro', 40, 300] }[who];
require('readline').createInterface({ input: process.stdin }).on('line', l => { const m = JSON.parse(l); if (m.id === 1) console.log('{"id":1,"result":{}}');
  if (m.id === 2) console.log(JSON.stringify({ id: 2, result: { account: plan ? { type: 'chatgpt', email: who + '@example.com', planType: plan[0] } : null } }));
  if (m.id === 3) console.log(JSON.stringify(plan ? { id: 3, result: { accountId: 'account-' + who, rateLimits: { primary: { usedPercent: plan[1], windowDurationMins: plan[2], resetsAt: 4000000000 } } } } : { id: 3, error: { message: 'no' } })); });
'@
Set-Text "$bin\agy.mjs" @'
const a = process.argv.slice(2), g = a.find(x => x.startsWith('--gemini_dir=')), two = !!g && !!process.env.SSH_CONNECTION;
if (a.includes('login')) console.log(`Signed in as ${two ? 'two' : 'one'}@example.com`); if (a.includes('usage')) console.log(JSON.stringify({ command: { data: { groups: [{ name: 'Gemini Models', buckets: [{ window: 'weekly', remaining_fraction: two ? .25 : .9, reset_time: '2090-01-01T00:00:00Z' }] }] } } }));
'@
foreach ($t in 'cswap', 'claude') { Set-Text "$bin\$t.cmd" "@`"$node`" `"%~dp0$t.mjs`" %*`r`n" }
$org = '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222'
Set-Text "$tmp\cswap.json" "{`"schemaVersion`":1,`"activeAccountNumber`":1,`"accounts`":[{`"number`":1,`"email`":`"one@example.com`",`"organizationUuid`":`"$($org[0])`",`"plan`":{`"label`":`"Max 5x`"},`"usageStatus`":`"ok`",`"usage`":{`"fiveHour`":{`"pct`":30,`"resetsAt`":`"2090-01-01T00:00:00Z`"},`"sevenDay`":{`"pct`":60,`"resetsAt`":`"2090-01-01T00:00:00Z`"}}},{`"number`":2,`"email`":`"two@example.com`",`"organizationUuid`":`"$($org[1])`",`"plan`":{`"label`":`"Pro`"},`"usageStatus`":`"ok`",`"usage`":{`"fiveHour`":{`"pct`":5}}}]}"
Set-Text "$tmp\home\.codex\auth.json" 'a'; Set-Text "$tmp\home\.codex\.sandbox\keep.txt" 'x'
Set-Text "$tmp\home\.codex\config.toml" "model = 'gpt-x'`napproval_policy = 'on-request'`n[projects.'C:\\work']`ntrust_level = 'trusted'`n[plugins.x]`na = 1`n"
Set-Text "$tmp\repo\HQ\policy\limits.json" '{"claudeAccounts":{"labels":{"2":"From the office"}}}'

try {
    $env:STUB = $tmp; $env:USERPROFILE = $env:HOME = "$tmp\home"; $env:LOCALAPPDATA = "$tmp\local"; $env:APPDATA = "$tmp\roaming"; $env:CODEX_HOME = $env:CLAUDE_CONFIG_DIR = $env:SSH_CONNECTION = $null
    $env:Path = "$bin;$(Split-Path $node);$env:SystemRoot\System32;$env:SystemRoot\System32\WindowsPowerShell\v1.0"   # nothing of the real programs
    $env:AI_LAUNCHER_CSWAP = "$bin\cswap.cmd"; $env:AI_LAUNCHER_CLAUDE = "$bin\claude.mjs"; $env:AI_LAUNCHER_CODEX = $codexStub; $env:AI_LAUNCHER_AGY = "$bin\agy.mjs"; $env:AI_LAUNCHER_DEEPSEEK = 'data:application/json,{"balance_infos":[{"currency":"USD","total_balance":"4.20"}]}'
    . "$app\Common.ps1"; . "$app\Accounts.ps1"; $RepoRoot = "$tmp\repo"; $settings = @{ accounts = @{} }
    function Read-All { $env:AI_LAUNCHER_CSWAP = "$bin\cswap.mjs"; $p = Start-AccountRead; $env:AI_LAUNCHER_CSWAP = "$bin\cswap.cmd"; [void]$p.WaitForExit(40000); (Read-Accounts) }
    Check 'everything is the made-up home' ($AccountsFile -like "$tmp*" -and $AccountsDir -like "$tmp*" -and (Get-AgentExe 'codex') -eq $codexStub -and (Get-AgentExe 'claude') -like "$tmp*") "$AccountsFile $(Get-AgentExe 'claude')"
    if ($AccountsFile -notlike "$tmp*" -or (Get-AgentExe 'claude') -notlike "$tmp*") { throw 'stopped: this would touch real accounts' }

    # ---------- the sign-in window: a further Codex account, the same one again, a further Claude account ----------
    $win = { param($ai, $as) Set-Text "$tmp\signs-in-as" $as; $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$app\Account-Window.ps1" -AI $ai -Quiet 2>&1 | Out-String; "$LASTEXITCODE $o" }
    $o = & $win 'codex' 'b'; Check 'Codex: a second account is added' ($o -match '^0' -and (Get-AccountNumbers 'codex') -join ',' -eq '1,2') $o
    Check 'its sandbox folders lead to the first ones' (Test-Path "$AccountsDir\codex-2\.sandbox\keep.txt") ''
    $o = & $win 'codex' 'a'; Check 'the same account again is refused, its sign-in deleted' ($o -match '^1' -and $o -match 'same account' -and -not (Test-Path "$AccountsDir\codex-3\auth.json") -and @(Get-AccountNumbers 'codex').Count -eq 2) $o
    $o = & $win 'codex' 'c'; Check 'the folder of the refused one is used for the next' ($o -match '^0' -and (Get-AccountNumbers 'codex') -join ',' -eq '1,2,3') $o
    $env:AI_LAUNCHER_CSWAP = "$bin\cswap.cmd"
    $o = & $win 'claude' '33333333-3333-3333-3333-333333333333'; $calls = [IO.File]::ReadAllText("$tmp\calls.txt")
    Check 'Claude: signs in beside the one in use, in a folder that is gone afterwards' ($o -match '^0' -and $calls -match 'claude auth login in a new folder' -and -not @(Get-ChildItem $AccountsDir -Filter 'claude-new-*').Count) $o
    $o = & $win 'claude' $org[1]; Check 'Claude: one that is there already is said' ($o -match '^1' -and $o -match 'on the list already') $o

    # ---------- reading ----------
    Set-Text "$AccountsDir\google-2\listed" 'x'; Set-SealedKey 'deepseek' 'secret-1'
    $r = Read-All; $text = [IO.File]::ReadAllText($AccountsFile)
    Check 'read: plans of all' ((@($r.claude.accounts.plan) + @($r.codex.accounts.plan) + @($r.deepseek.accounts.left)) -join ',' -eq 'Max 5x,Pro,Pro,Plus,Free,Pro,4.20 USD') $text
    Check 'read: how full, and which window' ((($r.codex.accounts | ForEach-Object { "$($_.limits[0].name) $($_.limits[0].used)" }) + ($r.agy.accounts | ForEach-Object { "$($_.limits[0].name) $($_.limits[0].used)" })) -join ',' -eq '5 h 1,month 0.02,5 h 0.4,week 0.1,week 0.75') $text
    Check 'no address, id or key in the file' ($text -notmatch '@|example|1111-|account-|secret') $text
    Set-Text "$tmp\silent" 'x'; $r = Read-All; [IO.File]::Delete("$tmp\silent")
    Check 'no answer: the last figures stay, marked old' ($r.claude.accounts.Count -eq 3 -and $r.claude.accounts[0].old -eq $true -and $r.claude.accounts[0].limits[0].used -eq 0.3) (ConvertTo-Json $r.claude -Depth 5 -Compress)
    $r = Read-All

    # ---------- which one ----------
    $c = Get-AccountChoice 'codex'
    Check 'the chosen one is full: the best paid one takes over, not the free one' ((Get-ChosenAccount 'codex') -eq 1 -and (Get-AccountNow 'codex') -eq 3) (Get-AccountNow 'codex')
    $c.auto = $false; Check 'changing by itself is off: it stays' ((Get-AccountNow 'codex') -eq 1) (Get-AccountNow 'codex'); $c.auto = $true
    $c.use = 2; Check 'the user chooses the free one: it is used' ((Get-AccountNow 'codex') -eq 2) (Get-AccountNow 'codex'); $c.use = 0
    Check 'Claude: the sign-in of this computer, as long as it has room' ((Get-AccountNow 'claude') -eq 1) (Get-AccountNow 'claude')
    $a = [pscustomobject]@{ limits = @([pscustomobject]@{ used = 1; resets = 1000 }) }; Check 'a window that has started anew is not full' (-not (Test-AccountFull $a)) ''
    $a = (Read-Accounts).claude.accounts[0]; $a.signedIn = $false; Check 'signed out: another one takes over' ((Get-AccountNow 'claude') -in 2, 3) (Get-AccountNow 'claude'); $a.signedIn = $true
    (Get-AccountChoice 'claude').names['1'] = 'Private'; Check 'names: own, from the office, by letter' ((1..3 | ForEach-Object { Get-AccountName 'claude' $_ }) -join ',' -eq 'Private,From the office,Claude C') ((1..3 | ForEach-Object { Get-AccountName 'claude' $_ }) -join ',')
    Check 'a name is never an address' (('me@example.com' -notmatch $AccountNamePattern) -and ('Uni 2' -match $AccountNamePattern)) ''
    $v = Get-AccountView 'codex'; Check 'what the page gets' ($v.now -eq 3 -and $v.use -eq 1 -and $v.list.Count -eq 3 -and $v.list[0].full -and $v.list[0].here -and -not $v.problem) (ConvertTo-Json $v -Depth 6 -Compress)

    # ---------- a session on it ----------
    $dry = { param($t, $n) (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$app\Session.ps1" -Dir "$tmp\work" -DryRun -NoBrief -Tool $t -Account $n 2>&1 | Out-String).Trim() }
    $o = & $dry 'claude' 2; Check 'Claude runs on it in this tab only' ($o -match '^cswap run 2 -- ') $o
    $o = & $dry 'claude' 0; Check 'without an account: as before' ($o -match '^claude ') $o
    $o = & $dry 'codex' 2; Check 'Codex gets its folder' ($o -match '^\[CODEX_HOME=.*codex-2\] codex ') $o
    $o = & $dry 'codex' 1; Check 'Codex, the first: as before' ($o -match '^codex ') $o
    $o = & $dry 'agy' 2; Check 'agy gets its folder' ($o -match 'agy --gemini_dir=\S*google-2') $o
    $s = Get-CodexOwnSettings 2; $all = "$(@($s.top) + @($s.rest))"; Check 'the own Codex settings go along, without what the account lacks' ($all -match 'on-request' -and $all -match 'trust_level' -and $all -notmatch 'gpt-x|plugins') $all

    # ---------- the chats ----------
    $id = '0199aaaa-1111-7222-8333-444455556666'; $file = "sessions\2026\12\30\rollout-2026-12-30T10-00-00-$id.jsonl"; Set-Text "$tmp\home\.codex\$file" 'one'
    Check 'a Codex chat: the account it lies at' ((Get-ChatAccount 'codex' $id) -eq 1) (Get-ChatAccount 'codex' $id)
    Copy-CodexChat $id 2; Check 'it goes on at another one: copied there' ([IO.File]::ReadAllText("$AccountsDir\codex-2\$file") -eq 'one') ''
    Set-Text "$AccountsDir\codex-2\$file" 'one two'; Check 'the longer copy is the chat' ((Get-ChatAccount 'codex' $id) -eq 2) (Get-ChatAccount 'codex' $id)
    Set-Text "$tmp\work\c.jsonl" "{`"type`":`"session-owner`",`"accountUuid`":`"x`",`"organizationUuid`":`"$($org[1])`"}`n{`"type`":`"user`"}`n"
    Check 'a Claude chat: the account it notes' ((Get-ChatAccount 'claude' 'c' "$tmp\work\c.jsonl") -eq 2) (Get-ChatAccount 'claude' 'c' "$tmp\work\c.jsonl")
    Set-Text "$tmp\work\d.jsonl" "{`"type`":`"user`"}`n"; Check 'one that notes nothing: unknown' ((Get-ChatAccount 'claude' 'd' "$tmp\work\d.jsonl") -eq 0) ''
    Set-Text "$AccountsDir\google-2\antigravity-cli\conversations\$id.db" 'x'; Check 'an agy chat: the folder it lies in' ((Get-ChatAccount 'agy' $id) -eq 2) (Get-ChatAccount 'agy' $id)

    # ---------- removing ----------
    $no = { param($ai, $n) try { Remove-Account $ai $n; 'removed' } catch { $_.Exception.Message } }
    $o = "$(& $no 'codex' 1) | $(& $no 'claude' 1)"; Check 'the sign-in of the computer itself cannot be removed' ($o -notmatch 'removed(?! \|)' -and (Test-Path "$tmp\home\.codex\auth.json")) $o
    (Get-AccountChoice 'codex').use = 2; $o = & $no 'codex' 2; $aside = @(Get-ChildItem $AccountsDir -Directory -Filter 'codex-2-removed-*')
    Check 'Codex: sign-in deleted, chats set aside, the first sandbox untouched' ($o -eq 'removed' -and $aside.Count -eq 1 -and -not (Test-Path "$($aside[0].FullName)\auth.json") -and (Test-Path "$($aside[0].FullName)\$file") -and (Test-Path "$tmp\home\.codex\.sandbox\keep.txt") -and (Get-ChosenAccount 'codex') -eq 1) $o
    $o = & $no 'claude' 3; $calls = [IO.File]::ReadAllText("$tmp\calls.txt"); Check 'Claude: cswap is asked and gets its yes' ($o -eq 'removed' -and $calls -match 'cswap remove 3 <y') "$o $calls"
    [void](& $no 'deepseek' 1); Check 'DeepSeek: the key is gone' (-not @(Get-AccountNumbers 'deepseek').Count -and -not (Get-SealedKey 'deepseek')) ''
    Set-ComputerAccount 2; Check 'the sign-in of this computer: cswap switches' ([IO.File]::ReadAllText("$tmp\calls.txt") -match 'cswap switch 2 --json') ''
} catch { Check 'no error on the way' $false "$($_.Exception.Message) $($_.ScriptStackTrace)" } finally {
    foreach ($v in $was.Keys) { [Environment]::SetEnvironmentVariable($v, $was[$v]) }
    # the links first: what they lead to is not theirs
    Get-ChildItem -LiteralPath $tmp -Recurse -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } | ForEach-Object { [IO.Directory]::Delete($_.FullName) }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host "$script:pass passed, $script:fail failed, $([int]$took.Elapsed.TotalSeconds) s"
exit [int]($script:fail -gt 0)
