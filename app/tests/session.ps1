# Test: a session in a terminal tab (Session.ps1) whose plan runs out goes on with another account, same AI, same model; and skills reach the AI.
# Everything runs in a folder of its own with stand-ins for Claude Code, cswap and Codex: no real account, chat or setting is touched.
#   powershell -ExecutionPolicy Bypass -File app\tests\session.ps1        (half a minute; keep this file ASCII)
$app = Split-Path $PSScriptRoot; $top = Join-Path ([IO.Path]::GetTempPath()) "session-test-$PID"; $utf8 = New-Object Text.UTF8Encoding $false
$pass = 0; $fail = 0; $took = [Diagnostics.Stopwatch]::StartNew()
function Check([string]$name, [bool]$ok, $saw) { if ($ok) { $script:pass++; Write-Host "PASS $name" } else { $script:fail++; Write-Host "FAIL $name   saw: $saw" } }
$node = (Get-Command node.exe -ErrorAction SilentlyContinue).Source; if (-not $node) { $node = "$env:ProgramFiles\nodejs\node.exe" }

# What the stand-ins do: write down how they were called; the first time the plan is full and they wait, as an AI does in its tab.
$fake = @'
import fs from 'node:fs'; import path from 'node:path'; import { spawnSync } from 'node:child_process';
const T = process.env.TEST_TOP, args = process.argv.slice(3), who = process.argv[2], log = path.join(T, 'calls.jsonl'), calls = fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n').length : 0;
const said = args[args.indexOf('--append-system-prompt-file') + 1], id = '11111111-2222-4333-8444-555555555555', how = process.env.TEST_HOW, wait = () => setTimeout(() => process.exit(7), 60000);
fs.appendFileSync(log, JSON.stringify({ who, args, home: process.env.CODEX_HOME || '', said: args.includes('--append-system-prompt-file') ? fs.readFileSync(said, 'utf8') : '' }) + '\n');
if (calls || how === 'plain') process.exit(0);
if (who === 'codex') {
  const d = new Date(), p = n => String(n).padStart(2, '0'), dir = path.join(process.env.CODEX_HOME || path.join(process.env.USERPROFILE, '.codex'), 'sessions', String(d.getFullYear()), p(d.getMonth() + 1), p(d.getDate())); fs.mkdirSync(dir, { recursive: true });
  const line = (type, payload) => JSON.stringify({ timestamp: d.toISOString(), type, payload });
  fs.writeFileSync(path.join(dir, `rollout-${d.toISOString().slice(0, 19).replace(/:/g, '-')}-${id}.jsonl`), [line('session_meta', { id, cwd: process.cwd(), originator: 'codex_cli' }), line('turn_context', { model: 'gpt-6.3-astra', effort: 'high' }), line('event_msg', { type: 'task_started' }),
    line('event_msg', { type: 'token_count', info: null, rate_limits: { primary: { used_percent: 100, window_minutes: 300, resets_at: Math.floor(Date.now() / 1000) + 9000 } } }), line('event_msg', { type: 'task_complete' })].join('\n') + '\n');
  wait();
} else {
  const s = JSON.parse(fs.readFileSync(args[args.indexOf('--settings') + 1], 'utf8')).hooks.StopFailure[0], h = s.hooks[0], message = how === 'short' ? 'Too many requests, try again in a moment.' : "You've hit your 5-hour limit";
  if (!new RegExp(`^(${s.matcher})$`).test('rate_limit')) process.exit(9);
  spawnSync(h.command, h.args, { input: JSON.stringify({ session_id: id, error: 'rate_limit', last_assistant_message: message, model: 'claude-opus-5-6', permission_mode: 'acceptEdits', effort: { level: 'high' } }), windowsHide: true });
  if (how === 'full') wait(); else setTimeout(() => process.exit(0), 2500);      // nothing changes: the user ends it
}
'@
# One session in its own world. $how: full (another account has room), none (none has), short (only a short limit), plain (ends at once)
function Start-World([string]$name, [string]$how, [string]$tool, [string[]]$more) {
    $t = "$top\$name"; foreach ($d in "$t\app\skills", "$t\home\.codex", "$t\home\.ai-launcher-accounts\codex-2", "$t\local\AI-Launcher", "$t\roaming\npm\node_modules\@openai\codex\bin", "$t\bin", "$t\work\Proj") { [void][IO.Directory]::CreateDirectory($d) }
    Copy-Item -Path "$app\*.ps1", "$app\*.mjs", "$app\*.cs" -Destination "$t\app"; Copy-Item -Path "$app\skills\*" -Destination "$t\app\skills" -Recurse -Force
    [IO.File]::WriteAllText("$t\app\Sync.ps1", 'param([string]$Only)', $utf8)                                                   # nothing is synced
    [IO.File]::WriteAllText("$t\app\projects.json", (ConvertTo-Json -Depth 6 @{ version = 1; categories = @(@{ name = 'C'; projects = @(@{ name = 'Proj'; path = "$t\work\Proj" }) }) }), $utf8)
    [IO.File]::WriteAllText("$t\home\.ai-launcher-accounts\codex-2\listed", 'x'); [IO.File]::WriteAllText("$t\bin\fake.mjs", $fake, $utf8)
    [IO.File]::WriteAllText("$t\bin\claude.cmd", "@`"$node`" `"%~dp0fake.mjs`" claude %*"); [IO.File]::WriteAllText("$t\bin\cswap.cmd", "@`"$node`" `"%~dp0fake.mjs`" cswap %*")
    [IO.File]::WriteAllText("$t\roaming\npm\node_modules\@openai\codex\bin\codex.js", "process.argv.splice(2, 0, 'codex'); import('file:///' + process.env.TEST_TOP.replaceAll('\\', '/') + '/bin/fake.mjs');")
    $later = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + 9000; $used = if ($how -eq 'none') { 1 } else { 0.1 }
    $list = { param($a, $b) @{ several = $true; here = 1; accounts = @(@{ n = 1; plan = $a; signedIn = $true; ends = 0; limits = @(@{ name = '5 h'; used = 0.2; resets = $later }) }, @{ n = 2; plan = $b; signedIn = $true; ends = 0; limits = @(@{ name = '5 h'; used = $used; resets = $later }) }) } }
    [IO.File]::WriteAllText("$t\local\AI-Launcher\accounts.json", (ConvertTo-Json -Depth 8 @{ at = 1; claude = (& $list 'Max 5x' 'Pro'); codex = (& $list 'Plus' 'Plus') }), $utf8)
    $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe', ("-NoProfile -ExecutionPolicy Bypass -File `"$t\app\Session.ps1`" -Dir `"$t\work\Proj`" -Tool $tool -NoBrief " + ($more -join ' '))
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.WorkingDirectory = "$t\work\Proj"
    $v = $psi.EnvironmentVariables; $v['USERPROFILE'] = "$t\home"; $v['LOCALAPPDATA'] = "$t\local"; $v['APPDATA'] = "$t\roaming"; $v['TEST_TOP'] = $t; $v['TEST_HOW'] = $how; $v['AI_LAUNCHER_CSWAP'] = "$t\bin\cswap.cmd"; $v['AI_LAUNCHER_NO_READ'] = '1'; $v['Path'] = "$t\bin;" + $v['Path']; $v.Remove('CODEX_HOME'); $v.Remove('CLAUDE_CONFIG_DIR')
    $p = [System.Diagnostics.Process]::Start($psi); @{ proc = $p; out = $p.StandardOutput.ReadToEndAsync(); err = $p.StandardError.ReadToEndAsync(); dir = $t }
}
function Wait-World($w) {
    if (-not $w.proc.WaitForExit([int](75000 - [Math]::Min(74000, $took.ElapsedMilliseconds)))) { & taskkill.exe /PID $w.proc.Id /T /F 2>&1 | Out-Null; $w.late = $true }
    $w.calls = @(if (Test-Path "$($w.dir)\calls.jsonl") { [IO.File]::ReadAllLines("$($w.dir)\calls.jsonl") | ForEach-Object { ConvertFrom-Json $_ } }); $w.text = $w.out.Result; $w.saw = "late=$($w.late) " + (($w.calls | ForEach-Object { "$($_.who) $($_.args -join ' ')" }) -join '  ||  ') + "  $($w.err.Result)"; $w
}
try {
    $id = '11111111-2222-4333-8444-555555555555'
    $full = Start-World 'full' 'full' 'claude' @('-Mode new', '-Account 1', '-Model opus', '-Skills research'); $none = Start-World 'none' 'none' 'claude' @('-Mode new', '-Account 1'); $short = Start-World 'short' 'short' 'claude' @('-Mode new', '-Account 1')
    $codex = Start-World 'codex' 'full' 'codex' @('-Mode new', '-Account 1', '-Model gpt-6.3-astra')

    $w = Wait-World $full; $a = $w.calls[0].args -join ' '; $b = $w.calls[1].args -join ' '
    Check 'Claude starts on the chosen account and model' ($a -match '^run 1 -- .*--model opus') $w.saw
    Check 'with the skill, as a line that says when to read it' ($w.calls[0].said -match 'research' -and $w.calls[0].said -match 'SKILL\.md' -and $w.calls[0].said.Length -lt 1500) $w.calls[0].said
    Check 'its plan is full: the same chat goes on, once, with the other account' ($w.calls.Count -eq 2 -and $b -match "^run 2 -- --resume $id ") $w.saw
    Check 'the model is not named again: the chat keeps its own' ($b -notmatch '--model|--session-id') $b
    Check 'effort and permission mode are taken along' ($b -match '--effort high' -and $b -match '--permission-mode acceptEdits') $b
    Check 'it is told to go on where it stopped, and has the skill again' ($b -match 'Go on where you stopped' -and $w.calls[1].said -match 'research') $w.saw
    Check 'the tab and the launcher say so' ($w.text -match 'is full\. This chat goes on with .*same model' -and @(Get-ChildItem "$($w.dir)\local\AI-Launcher\notes" -Filter *.json).Count -eq 1) $w.text
    $w = Wait-World $none; Check 'no other account has room: the chat stays as it is' ($w.calls.Count -eq 1 -and -not $w.late) $w.saw
    $w = Wait-World $short; Check 'only a short "too many requests": nothing changes' ($w.calls.Count -eq 1 -and -not $w.late) $w.saw
    $w = Wait-World $codex; $b = $w.calls[1].args -join ' '
    Check 'Codex is full: the same chat, model and effort on account 2' ($w.calls.Count -eq 2 -and $b -match "^resume $id " -and $b -match '-m gpt-6\.3-astra' -and $b -match 'model_reasoning_effort=high' -and $w.calls[1].home -like '*codex-2') $w.saw
    Check 'its chat was copied there' (@(Get-ChildItem "$($w.dir)\home\.ai-launcher-accounts\codex-2\sessions" -Recurse -Filter "*$id.jsonl" -ErrorAction SilentlyContinue).Count -eq 1) $w.saw

    # The skills of a chat are there again on another day, when it is opened without naming them.
    $t = "$top\again"; $w = Start-World 'again' 'plain' 'claude' @('-Mode new', '-Account 1', '-Skills research,calculate'); $w = Wait-World $w; $own = $w.calls[0].args[[Array]::IndexOf([string[]]$w.calls[0].args, '--session-id') + 1]
    Remove-Item "$t\calls.jsonl"; $w = Wait-World (Start-World 'again' 'plain' 'claude' @('-Mode resume', "-Session $own", '-Account 1'))
    Check 'a chat has its skills again when it goes on' ($own -match '^[0-9a-f-]{36}$' -and $w.calls[0].said -match 'research' -and $w.calls[0].said -match 'calculate' -and ($w.calls[0].args -join ' ') -match "--resume $own") $w.saw
} finally { Get-CimInstance Win32_Process -Filter "Name='node.exe' or Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*session-test-$PID*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }; Start-Sleep -Milliseconds 300; Remove-Item -LiteralPath $top -Recurse -Force -ErrorAction SilentlyContinue }
Write-Host "$pass passed, $fail failed, $([int]$took.Elapsed.TotalSeconds) s"
exit [int]($fail -gt 0)
