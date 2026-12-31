# Test: the glass window. It opens off screen (-NoRun: no sync, nothing saved, never takes the keyboard), a script on its page clicks
# through it, and stand-ins catch what would be started or opened. Reads the real project list, changes nothing.
#   powershell -STA -ExecutionPolicy Bypass -File app\tests\glass.ps1               all parts side by side (half a minute)
#   ... -Part start|plans|chats|more|know|window                                          one of them (keep this file ASCII)
param([string]$Part = '')
if (-not $Part) {
    $took = [Diagnostics.Stopwatch]::StartNew(); $bad = 0; $sum = 0; $parts = 'start', 'plans', 'chats', 'more', 'know', 'window'
    $runs = @(foreach ($p in $parts) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo 'powershell.exe', "-NoProfile -STA -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Part $p"
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true
        $x = [System.Diagnostics.Process]::Start($psi); @{ name = $p; proc = $x; text = $x.StandardOutput.ReadToEndAsync() }
        Start-Sleep -Milliseconds 400                      # not all of them making the browser's folder at the same moment
    })
    foreach ($r in $runs) {
        if (-not $r.proc.WaitForExit(100000)) { $r.proc.Kill(); $bad++; Write-Host "FAIL $($r.name): not done after 100 s" }
        $t = $r.text.Result.Trim(); Write-Host "---- $($r.name)`n$t"; if ($r.proc.ExitCode) { $bad++ }; if ($t -match '(\d+) passed') { $sum += [int]$Matches[1] }
    }
    Write-Host "$sum passed, $(if ($bad) { "$bad of $($parts.Count) parts with a failure" } else { '0 failed' }), $([int]$took.Elapsed.TotalSeconds) s"
    exit [int]($bad -gt 0)
}
. (Join-Path (Split-Path $PSScriptRoot) 'Claude-Launcher.ps1') -NoRun
$script:pass = 0; $script:fail = 0; $script:n = 0; $script:done = @()
function Check([string]$name, [bool]$ok, $saw) { if ($env:GLASS_TIMES) { Write-Host "  $([Math]::Round($took.Elapsed.TotalSeconds, 1)) s" }; if ($ok) { $script:pass++; Write-Host "PASS $name" } else { $script:fail++; Write-Host "FAIL $name   saw: $saw   done: $($script:done -join ' | ')   $($script:pageError)" } }
function Start-Process([Parameter(Position = 0)][string]$FilePath, [string[]]$ArgumentList, $WorkingDirectory, $WindowStyle) { $script:done += "start $FilePath $($ArgumentList -join ' ')" }
function Open-Folder([string]$d) { $script:done += "folder $d" }
function Edit-File([string]$f) { $script:done += "edit $f" }
function New-Project($category, [string]$name, [string]$dir, [string]$purpose, [string]$repo) { $script:done += "project $($category.Text)|$name|$dir|$purpose|$repo" }
function Set-ChatProject([string]$id, [string]$path) { $script:done += "file $id $path" }
function Start-Sync { $script:done += 'sync' }
function Start-Helper([string]$name, [string]$exe, [string[]]$arguments, [string]$text) { $script:done += "helper $name"; $script:helperText = $text }
function Show-SessionTab($s) { $script:done += "tab $($s.id)"; $true }
function Test-Looking { $false }
function Start-Speech { }
# Accounts: made-up ones, and nothing that would sign in, remove or change a real one.
$acc = Join-Path ([IO.Path]::GetTempPath()) "glass-accounts-$PID"; $AccountsDir = "$acc\folders"; $AccountsFile = "$acc\accounts.json"; $KeyDir = "$acc\keys"
[void][IO.Directory]::CreateDirectory("$AccountsDir\codex-2"); [void][IO.Directory]::CreateDirectory($KeyDir); [IO.File]::WriteAllText("$AccountsDir\codex-2\listed", 'x')
[IO.File]::WriteAllText($AccountsFile, '{"at":1,"claude":{"several":true,"here":1,"accounts":[{"n":1,"plan":"Max 5x","signedIn":true,"ends":0,"owner":"a","limits":[{"name":"5 h","used":0.12,"resets":4000000000},{"name":"week","used":0.4,"resets":4000000000}]},{"n":2,"plan":"Pro","signedIn":true,"ends":0,"owner":"b","limits":[{"name":"5 h","used":0,"resets":0}]}]},"codex":{"several":true,"here":1,"accounts":[{"n":1,"plan":"Plus","signedIn":true,"ends":0,"limits":[{"name":"5 h","used":1,"resets":4000000000}]},{"n":2,"plan":"Free","signedIn":true,"ends":0,"limits":[{"name":"month","used":0.02,"resets":4000000000}]}]},"agy":{"several":true,"here":1,"accounts":[{"n":1,"plan":"","signedIn":false,"ends":0,"limits":[]}]},"deepseek":{"several":true,"here":0,"accounts":[]}}')
$settings.accounts = @{ claude = @{ use = 0; auto = $true; names = @{ '1' = 'One'; '2' = 'Two' } }; codex = @{ use = 0; auto = $true; names = @{} } }
$script:chatOn = 0; function Get-ChatAccount { $script:chatOn }
function Find-Cswap { 'cswap' }
function Start-AccountRead { $script:done += 'read' }
function Start-AccountWindow([string]$ai, [int]$n) { $script:done += "signin $ai $n" }
function Remove-Account([string]$ai, [int]$n) { $script:done += "remove $ai $n" }
function Set-ComputerAccount([int]$n) { $script:done += "computer $n" }
# Runs a script on the page and gives what it returns. The page may ask something meanwhile: the script has to answer it.
function Start-Page([string]$js) { $script:n++; [void]$glass.Web.ExecuteScriptAsync("window.T$($script:n) = null; (async () => { $js })().then(v => window.T$($script:n) = JSON.stringify({ v }), e => window.T$($script:n) = JSON.stringify({ v: 'ERROR ' + e.message }))"); $script:n }
function Get-Page([int]$id, [double]$seconds = 10) {
    $end = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $end) {
        $t = $glass.Web.ExecuteScriptAsync("window.T$id"); Wait-Page { $t.IsCompleted } 5
        if ($t.IsCompleted -and $t.Result -ne 'null') { return (ConvertFrom-Json (ConvertFrom-Json $t.Result)).v }
        Wait-Page { $false } 0.05
    }
    'NO ANSWER'
}
function Page([string]$js, [double]$seconds = 10) { $script:done = @(); Get-Page (Start-Page $js) $seconds }

$took = [Diagnostics.Stopwatch]::StartNew()
$guard = New-Object System.Windows.Forms.Timer; $guard.Interval = 1000; $script:waits = 0      # a question that nobody answers must not stop the test
$guard.Add_Tick({ if (-not $glass.Asking) { $script:waits = 0 } elseif (++$script:waits -gt 14) { $script:waits = 0; $script:done += 'NOBODY ANSWERED'; $glass.Answer($null) } }); $guard.Start()
Wait-Page { $glass.Ready -and -not $script:homeProc } 40
if (-not $glass.Ready) { Write-Host "FAIL the page is there: $($glass.Failed)`n0 passed, 1 failed"; exit 1 }
$settings.app = 'terminal'; $settings.starts = @{}; $settings.agent = 'claude'; $settings.model = 'Default'; Send-State
$helpers = @'
window.sleep = ms => new Promise(r => setTimeout(r, ms));
window.until = async (f, what) => { for (let i = 0; i < 160; i++) { const v = f(); if (v) return v; await sleep(25); } throw new Error('never came: ' + what); };
window.free = e => { const r = e.getBoundingClientRect(), a = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2); return a === e || e.contains(a) ? '' : (e.id || e.textContent.trim()) + ' is covered by ' + (a ? a.id || a.className || a.tagName : 'nothing'); };
window.tap = async (e, how = 'click') => { if (typeof e === 'string') { const s = e; e = await until(() => document.querySelector(s), s); } e.scrollIntoView({ block: 'nearest' }); const c = free(e); if (c) throw new Error(c); how === 'click' ? e.click() : e.dispatchEvent(new MouseEvent(how, { bubbles: true, cancelable: true, clientX: 400, clientY: 300 })); };
window.word = (root, t) => until(() => [...document.querySelectorAll(root)].find(b => b.textContent.trim().startsWith(t)), t);
window.sheetUp = async () => { const c = await until(() => document.querySelector('#sheets .card:not(.out)'), 'the dialog'); await sleep(480); return c; };
window.cols = s => [...document.querySelectorAll(s)];
window.gone = () => until(() => !document.querySelector('#sheets .card'), 'the end of the dialog');
window.key = (k, more = {}) => (document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true, ...more }));
window.type = (e, t) => { e.focus(); e.value = t; e.dispatchEvent(new Event('input', { bubbles: true })); };
'@
[void](Page $helpers)

$node = Get-AllProjectNodes | Where-Object { $_.Text -eq 'General' } | Select-Object -First 1
$general = "const e = cols('.proj').find(x => x.title === 'General'); await tap(e); await sleep(120);"
$rows = Page "$general return chatsOf('General').length"
$model = @(Get-AgentModels 'claude')[1]; $isModel = [regex]::Escape($model.Id)

if ($Part -eq 'start') {
$want = @($tree.Nodes | ForEach-Object { $_.Text; $_.Nodes | ForEach-Object { $_.Text } }) -join '|'
$got = @(Page "return cols('#list .cat span, #list .proj b').map(x => x.textContent)") -join '|'
Check 'every category and project, in order' ($got -eq $want) $got
$covered = "return cols('#bar button, .view button, #foot button').filter(b => b.offsetParent && !b.closest('#recent') && !b.disabled && getComputedStyle(b).pointerEvents !== 'none').map(free).filter(Boolean).join(', ')"
$r = Page $covered; Check 'no button is covered by anything' ($r -eq '') $r
$r = Page "const c = document.createElement('canvas'), g = c.getContext('2d'); c.width = c.height = 60; orb.draw(); g.drawImage(`$('orb'), 0, 0, 60, 60); return [g.getImageData(0, 0, 60, 60).data.reduce((n, v, i) => n + (i % 4 === 2 && v > 90), 0) > 300, !orb.on, document.fonts.check('14px Inter')]"
Check 'the orb is drawn, at rest without the keyboard, and the font is there' ($r[0] -and $r[1] -and $r[2]) "$r"
foreach ($k in 'browser', 'desktop', 'terminal') { $r = Page "await tap('[data-to=$k]'); await sleep(120); return document.querySelector('#openIn [aria-checked=true]').dataset.to"; Check "the button for $k chooses it" ($r -eq $k -and $settings.app -eq $k) "$r $($settings.app)" }
$r = Page "return `$('name').textContent"; Check 'a click chooses a project' ($r -eq 'General' -and $tree.SelectedNode -eq $node) "$r / $($tree.SelectedNode.Text)"
$some = Get-AllProjectNodes | Where-Object { $_.Text.Length -ge 7 -and $_.Text -ne 'General' } | Select-Object -Last 1
$r = Page "document.body.focus(); key('a'); const f = document.activeElement.id; type(`$('filter'), $(ConvertTo-Json $some.Text.Substring(0, 6))); await sleep(150); return [f, document.querySelector('.proj.on b').textContent]"
Check 'typing goes to the search and finds the project' ($r[0] -eq 'filter' -and $r[1] -eq $some.Text) "$r"
$r = Page "key('Enter', { shiftKey: true }); const c = await sheetUp(); const t = c.querySelector('.about').textContent; key('Escape'); await gone(); return [t, filter]"
Check 'Shift+Enter asks for the AI; Esc starts nothing' ($r[0] -like "*$($some.Text)*" -and $r[1] -eq '' -and -not $script:done.Count) "$r"
[void](Page $general)

# As last time, or another choice that is then the last one.
$r = Page "await tap('#new'); await sleep(250); return document.querySelector('#sheets .card') ? 'asked' : ''"
Check 'New session starts at once, as last time' ($r -eq '' -and "$($script:done)" -match '-Mode new -Tool claude') "$r $($script:done)"
$r = Page "await tap('#newOther'); await sheetUp(); await tap(await word('.ai', 'Claude')); await tap(cols('.model')[1]); await tap(await word('.card .prime', 'Start')); await gone(); await until(() => `$('new').textContent.includes('Opus') || `$('new').textContent.includes('Sonnet'), 'the new model on the button'); return `$('new').textContent"
Check 'another model: chosen, started, and written on the button' ("$($script:done)" -match "-Mode new -Tool claude -Model `"$isModel`"" -and $settings.starts[[string]$node.Tag.path].model -eq $model.Id) "$r $($settings.starts[[string]$node.Tag.path].model)"
$r = Page "await tap('#new'); await sleep(250)"; Check 'and the next one starts with it' ("$($script:done)" -match "-Mode new -Tool claude -Model `"$isModel`"") "$($script:done)"
$r = Page "await tap('#newOther'); await sheetUp(); await tap(await word('.ai', 'Claude')); await tap(cols('.model')[0]); await tap('.card .toggle'); key('Enter'); await gone()"
Check 'New session without the briefing, by Enter' ("$($script:done)" -match '-Mode new -Tool claude( -Account \d+)? -NoBrief') $r
$r = Page "await tap('#new'); await sleep(250)"; Check 'that is remembered too' ("$($script:done)" -match '-NoBrief') "$($script:done)"
$settings.starts = @{}
$usable = @(Get-Skills | Where-Object { $_.kind -eq 'library' })
$r = Page "await tap('#newOther'); await sheetUp(); await tap(await word('.card .pick button', '+ Skills')); await tap(await word('.menu button', '$($usable[0].name)')); await tap(await word('.card .prime', 'Start')); await gone()"
Check 'New session with a skill' ("$($script:done)" -match "-Skills `"?=?$([regex]::Escape($usable[0].id))") "$r $($script:done)"
if ($rows) {
    $r = Page "await tap('#cont'); await sleep(400)"; Check 'Continue last starts that chat' ("$($script:done)" -match '-Mode resume|-Handoff c:') $r
    $r = Page "const c = chatsOf('General')[0]; await tap('#contOther'); await sheetUp(); const n = document.querySelector('.card .note').textContent; key('Escape'); await gone(); return n"
    Check 'Switch says what happens to the chat' ($r -match 'The chat itself goes on') $r
    $r = Page "await tap('#recent .chat', 'contextmenu'); await tap(await word('.menu button', 'Go on with another model')); await sheetUp(); const now = cols('.ai').find(a => a.getAttribute('aria-checked') === 'true').textContent; await tap(cols('.ai').find(a => a.getAttribute('aria-checked') !== 'true' && a.textContent !== 'DeepSeek')); const n = document.querySelector('.card .note').textContent; await tap(await word('.card .prime', 'Go on')); await gone(); return n"
    Check 'another AI goes on from the record' ($r -match 'gets the record' -and "$($script:done)" -match '-Mode new -Tool \w+ .*-Handoff c:') "$r $($script:done)"
}
}

if ($Part -eq 'plans') {
$r = Page "await tap('#plans'); const c = await sheetUp(); return [[...c.querySelectorAll('.tab b')].map(x => x.textContent).join(), [...c.querySelectorAll('.acct b')].map(x => x.textContent).join(), c.querySelector('.meter em').textContent, c.querySelector('.acct.now b').textContent, [...c.querySelectorAll('button')].filter(b => b.offsetParent && !b.disabled).map(free).filter(Boolean).join()]"
Check 'accounts: the four AIs, the accounts, what is left' (($r -join '|') -eq 'Claude,Codex,Google,DeepSeek,Usage|One,Two|88 % left|One|') ($r -join '|')
$r = Page "await tap(await word('.acct button', 'Use this')); await sleep(200); const t = `$('plans').title; const auto = '.plans > .row > .toggle'; await tap(auto); await sleep(150); return [document.querySelector('.acct.now b').textContent, t.includes('Two'), document.querySelector(auto).getAttribute('aria-checked')]"
Check 'accounts: Use this, and not changing by itself' ("$r" -eq 'Two True false' -and $settings.accounts.claude.use -eq 2 -and $settings.accounts.claude.auto -eq $false) "$r $($settings.accounts.claude.use)"
$menu = "const more = async (i, t) => { await tap(document.querySelectorAll('.acct .square')[i]); await tap(await word('.menu button', t)); await sleep(120); };"
$r = Page "$menu await more(1, 'Rename'); type(document.querySelector('.acct input'), 'Uni'); key('Enter'); await sleep(250); return document.querySelectorAll('.acct b')[1].textContent"
Check 'accounts: a new name' ($r -eq 'Uni' -and $settings.accounts.claude.names['2'] -eq 'Uni') $r
$r = Page "$menu await more(1, 'Remove'); const p = document.querySelector('.acct .warn').closest('.acct').querySelector('p').textContent; await tap(await word('.acct button', 'Keep')); await sleep(80); await more(1, 'Remove'); await tap(await word('.acct .warn', 'Remove')); await sleep(200); return p"
Check 'accounts: removing asks first' ($r -match 'Take Uni off' -and @($script:done -eq 'remove claude 2').Count -eq 1) "$r $($script:done)"
$r = Page "$menu await tap(document.querySelectorAll('.acct .square')[0]); const off = [...document.querySelectorAll('.menu button')].filter(b => b.disabled).length; key('Escape'); await sleep(60); await more(1, 'Sign in again'); await tap(await word('.card .prime', 'Add an account')); await sleep(200); return off"
Check 'accounts: signing in opens the window for it; the own sign-in of the computer stays' ($r -eq 2 -and "$($script:done)" -match 'signin claude 2' -and "$($script:done)" -match 'signin claude 0') "$r $($script:done)"
$r = Page "$menu await more(1, 'Make it the sign-in'); await until(() => document.querySelector('.card.small:not(.out)'), 'the question'); await sleep(480); await tap(await word('.card.small button', 'Yes')); await until(() => document.querySelector('.plans:not(.out)') && !document.querySelector('.card.small'), 'the accounts again'); return document.querySelector('.tab[aria-selected=true] b').textContent"
Check 'accounts: the sign-in of this computer, after a question' ($r -eq 'Claude' -and "$($script:done)" -match 'computer 2') "$r $($script:done)"
$r = Page "await sleep(450); await tap(await word('.tab', 'Codex')); const a = document.querySelector('.acct.now').textContent; await tap(await word('.tab', 'Google')); const b = document.querySelector('.acct').textContent; await tap(await word('.tab', 'DeepSeek')); const c = document.querySelector('.card .prime').textContent; key('Escape'); await gone(); return [a, b, c]"
Check 'accounts: full, signed out, none' ($r[0] -match 'Takes over' -and $r[1] -match 'Signed out' -and $r[2] -eq 'Add a key') "$r"
$r = Page "await tap('#newOther'); await sheetUp(); await tap(await word('.ai', 'Claude')); await sleep(60); const on = document.querySelector('.pick [role=radio][aria-checked=true]').textContent; await tap(cols('.pick [role=radio]')[0]); await tap(await word('.card .prime', 'Start')); await gone(); return on"
Check 'New session: the account in use is chosen, another one can be' ($r -match '^Uni' -and "$($script:done)" -match '-Tool claude .*-Account 1') "$r $($script:done)"
$r = Page "await tap('#newOther'); await sheetUp(); await tap(await word('.ai', 'Codex')); await sleep(60); const n = document.querySelector('.card .note').textContent; await tap(await word('.card .prime', 'Start')); await gone(); return n"
Check 'New session: says who takes over' ($r -match 'takes over' -and "$($script:done)" -match '-Tool codex .*-Account 2') "$r $($script:done)"
$settings.starts = @{}
if ($rows -and (Page "return chatsOf('General')[0].agent") -eq 'claude' -and (Page "return chatsOf('General')[0].here")) {
    # A chat stays on its account; when that is full it goes on with the other one, same model, without a question.
    $script:chatOn = 1; $r = Page "await tap('#cont'); await sleep(400); return !!document.querySelector('#sheets .card')"
    Check 'a chat goes on with the account it ran on' (-not $r -and "$($script:done)" -match '-Mode resume .*-Account 1') "$r $($script:done)"
    $t = [IO.File]::ReadAllText($AccountsFile); [IO.File]::WriteAllText($AccountsFile, $t.Replace('"used":0.12', '"used":1')); $settings.accounts.claude.auto = $true
    $script:notes = @(); function Send-Note([string]$title, [string]$text) { $script:notes += "$title|$text" }
    $r = Page "await tap('#cont'); await sleep(400); return !!document.querySelector('#sheets .card')"
    Check 'its plan is full: the other one, by itself, and it says so' (-not $r -and "$($script:done)" -match '-Mode resume .*-Account 2' -and "$($script:notes)" -match 'same model') "$r $($script:done) $($script:notes)"
    $settings.accounts.claude.auto = $false; $r = Page "await tap('#cont'); await sleep(400)"
    Check 'unless that is switched off' ("$($script:done)" -match '-Mode resume .*-Account 1') "$($script:done)"
    [IO.File]::WriteAllText($AccountsFile, $t); $script:chatOn = 0
}
$whats = @([regex]::Matches([IO.File]::ReadAllText((Join-Path $AppRoot 'ui\sheets.js')), "tell\('(\w+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique); $knows = (Get-Command Set-PageAccount).Definition
Check "all $($whats.Count) things the accounts ask for are known" ($whats.Count -ge 8 -and -not @($whats | Where-Object { $knows -notmatch "'$_'" }).Count) ($whats -join ' ')
$settings.accounts = @{}
$r = Page "await tap('#plans'); await sheetUp(); await tap(await word('.tab', 'Usage')); await sleep(200); window.want = document.querySelector('.bars').textContent; return want"
Check 'usage: asks for it when it is opened' ("$($script:done)" -eq 'helper usage' -and $r -match 'Reading your chats') "$r $($script:done)"
$order = ConvertFrom-Json $script:helperText; $day = (Get-Date).ToString('yyyy-MM-dd')
Check 'usage: every project with its folder, the company apart' (@($order.projects | Where-Object { -not $_.company }).Count -eq @(Get-AllProjectNodes).Count) "$(@($order.projects).Count)"
Send-Page @{ type = 'usage'; days = @($day); ai = @{ claude = @(@{ name = 'A'; use = @(3); tokens = 5000; chats = 2; models = @() }, @{ name = 'B'; use = @(1); tokens = 9000; chats = 1; models = @() }, @{ name = 'Firm'; use = @(4); tokens = 1; chats = 1; company = $true; models = @() }); codex = @() } }
$r = Page "await sleep(200); const a = cols('.bar').map(x => x.textContent).join(' '); const n = document.querySelector('.usage .note').textContent; await tap('.usage .toggle'); await sleep(100); const b = cols('.bar').map(x => x.textContent).join(' '); key('Escape'); await gone(); return [a, b, n]"
Check 'usage: shares without and with the company' ($r[0] -eq 'A75 % B25 %' -and $r[1] -eq 'Firm50 % A38 % B13 %' -and $r[2] -match '50 % of all') "$($r -join ' / ')"
}

if ($Part -eq 'chats') {
$r = Page "await tap('#old'); await sheetUp(); const n = cols('.hit').length; type(document.querySelector('.card input'), 'launcher'); await sleep(300); await until(() => document.body.style.cursor !== 'progress' && document.querySelector('.told h2, .told p'), 'the result'); await sleep(2500); const k = cols('.hit').length; key('Escape'); await gone(); return [n, k]"
Check 'the old sessions: listed and searched' ($r[0] -eq $rows -and $r[0] -is [int]) "$r, wanted $rows"
$mine = "const i = S.chats.filter(c => !c.company).findIndex(c => c.here && c.project === 'General'); await tap(cols('.hit')[i]);"
$r = Page "await tap('#findChats'); await sheetUp(); $mine await tap(await word('.card .prime', 'Go on')); await gone(); await sleep(300)"
Check 'a chat from the list of all goes on' ("$($script:done)" -match '-Mode resume|-Handoff c:') $r
$r = Page "await tap('#findChats'); await sheetUp(); $mine await tap(await word('.card button', 'Switch model or AI')); await sleep(700); const c = await sheetUp(), t = c.querySelector('h2').textContent; key('Escape'); await gone(); return t"
Check 'or with another choice' ($r -match 'Go on with this chat|Continue from the record') $r

# ---------- at work, done, not read ----------
$dir = Get-NodeDir $node; $path = [string]$node.Tag.path
function Get-RunningSessions { $script:fake }
$js = "return [document.querySelector('.proj.on').className, document.querySelector('.proj.on time').textContent, `$('live').textContent]"
$one = @{ agent = 'codex'; dir = $dir; status = 'busy'; name = 'Test chat'; id = 'test-1'; file = ''; prompted = 0 }
$script:fake = @($one); Update-Running; $r = Page "await sleep(200); $js"
Check 'a working AI glows at its project' ($r[0] -match 'busy' -and $r[1] -eq 'working' -and $r[2] -eq 'Codex is working: Test chat') "$r"
$script:fake = @($one + @{}); $script:fake[0].status = 'idle'; Update-Running; $r = Page "await sleep(200); $js"
Check 'idle once: it may be between two steps, no notice yet' ($r[0] -match 'idle' -and $r[1] -eq 'waiting' -and -not $script:unread.Count) "$r"
Update-Running; $r = Page "await sleep(250); $js"
Check 'idle twice: done and not read' ($r[0] -match 'news' -and $r[1] -eq 'done' -and $r[2] -match '^Codex is done: Test chat' -and $script:unread['test-1'].what -eq 'done') "$r"
$r = Page "await tap('#live .go'); await sleep(250); $js"
Check 'a click goes to its tab, then it is read' ("$($script:done)" -eq 'tab test-1' -and $r[0] -notmatch 'news' -and -not $script:unread.Count) "$r $($script:done)"
$script:fake[0].status = 'busy'; Update-Running; $script:fake = @($one + @{}); $script:fake[0].status = 'waiting'; Update-Running; $r = Page "await sleep(250); $js"
Check 'it asks for a permission: that is told at once' ($r[1] -eq 'needs you' -and $r[2] -match '^Codex needs you') "$r"
$r = Page "await tap('#live .seen'); await sleep(250); $js"; Check 'Mark as read' ($r[0] -notmatch 'news' -and -not $script:unread.Count) "$r"
$script:fake[0].status = 'busy'; Update-Running; $script:fake = @($one + @{}); $script:fake[0].status = 'idle'; Update-Running; Update-Running; $was = $script:unread.Count; $script:fake[0].status = 'busy'; Update-Running
Check 'asked something new: it no longer counts as not read' ($was -eq 1 -and -not $script:unread.Count) "$was $($script:unread.Count)"
$script:fake = @(); Update-Running; $r = Page "await sleep(200); $js"
Check 'one that is ended is dark again' ($r[0] -notmatch 'busy|idle|news' -and $r[2] -eq '') "$r"
Remove-Item function:Get-RunningSessions; . (Join-Path $AppRoot 'Common.ps1')
$tmp = Join-Path $env:TEMP "glass-test-$PID"; [void][IO.Directory]::CreateDirectory("$tmp\claude"); [void][IO.Directory]::CreateDirectory("$tmp\own")
try {
    $me = Get-Process -Id $PID; $now = [DateTime]::UtcNow.ToString('o')
    function Add-File([string]$f, $o) { [IO.File]::WriteAllText("$tmp\$f.json", (ConvertTo-Json $o)) }
    Add-File 'claude\1' @{ pid = $PID; kind = 'interactive'; cwd = $dir; status = 'busy'; name = 'A' }
    Add-File 'claude\2' @{ pid = 999999; kind = 'interactive'; cwd = $dir; status = 'busy'; name = 'dead' }
    [IO.File]::WriteAllText("$tmp\claude\3.json", '{"pid":')
    Add-File "own\$PID" @{ pid = $PID; tool = 'codex'; dir = $dir; at = $now }
    Add-File 'own\999999' @{ pid = 999999; tool = 'agy'; dir = $dir; at = $now }
    $r = @(Get-RunningSessions "$tmp\claude" "$tmp\own")
    Check 'records of running sessions: the living only' ((@($r | ForEach-Object { "$($_.agent) $($_.status) $($_.name)".Trim() }) -join ', ') -eq 'claude busy A, codex idle') (ConvertTo-Json $r -Compress)
    Check 'the record of a dead one is cleared away' (-not (Test-Path "$tmp\own\999999.json")) ''
} finally { Remove-Item -LiteralPath $tmp -Recurse -Force }

}

if ($Part -eq 'more') {
# ---------- questions of the launcher ----------
$id = Start-Page "const c = await sheetUp(), t = [...c.querySelectorAll('h2, .say')].map(x => x.textContent); await tap(await word('.card button', 'Yes')); await gone(); return t"
$a = Show-Message "Really?`n`nIt is only a test." 'YesNo' 'Question'; $r = Get-Page $id
Check 'a question: its text and Yes' ($a -eq 'Yes' -and "$r" -eq 'Really? It is only a test.') "$a / $r"
$id = Start-Page "await sheetUp(); key('Escape'); await gone()"; $a = Show-Message 'Really?' 'YesNo'; [void](Get-Page $id); Check 'Esc means No' ($a -eq 'No') $a
$id = Start-Page "await sheetUp(); await tap(document.activeElement); await gone()"; $a = Show-Message 'Really?' 'YesNo'; [void](Get-Page $id); Check 'No has the keyboard: Enter is the safe answer' ($a -eq 'No') $a
$id = Start-Page "await sheetUp(); const i = document.querySelector('.card input'), was = [i.type, i.value]; type(i, 'new name'); key('Enter'); await gone(); return was"
$a = Read-Text 'Title' 'Name:' 'old name'; $r = Get-Page $id; Check 'a text: what was there, what was typed' ($a -eq 'new name' -and "$r" -eq 'text old name') "$a / $r"
$id = Start-Page "await sheetUp(); const t = document.querySelector('.card input').type; key('Escape'); await gone(); return t"
$a = Read-Text 'Key' 'Key:' '' -Secret; $r = Get-Page $id; Check 'a secret is not shown; Esc gives nothing' ($null -eq $a -and $r -eq 'password') "$a / $r"
$r = Page "await tap('#addProject'); await sheetUp(); const i = document.querySelectorAll('.card input'); type(i[0], 'A: test'); type(i[2], 'for nothing'); await tap(await word('.card .prime', 'Create')); await gone()"
Check 'New project: name, folder made from it, purpose' ("$($script:done)" -eq "project $($node.Parent.Text)|A: test|$ProjectRoot\A test|for nothing|") $r
$id = Start-Page "await sheetUp(); location.reload(); await sleep(9000)"; $a = Show-Message 'Really?' 'YesNo'
Check 'the page loads again during a question: it counts as No' ($a -eq 'No') $a

# ---------- the menus: every entry does something here ----------
$js = [IO.File]::ReadAllText((Join-Path $AppRoot 'ui\ui.js')) + [IO.File]::ReadAllText((Join-Path $AppRoot 'ui\sheets.js'))
$names = @([regex]::Matches($js, "cmd\([^\n]*?, '(\w+)'|menu', \{ name: '(\w+)'") | ForEach-Object { $_.Groups[1].Value + $_.Groups[2].Value } | Sort-Object -Unique)
$none = @($names | Where-Object { -not $menuDoes.ContainsKey($_) })
Check "all $($names.Count) menu entries are known" ($names.Count -gt 25 -and -not $none.Count) ($none -join ', ')
$sent = @([regex]::Matches((@(Get-ChildItem (Join-Path $AppRoot 'ui\*.js') | Where-Object { $_.Name -ne 'mock.js' } | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"), "(?:send\(|do: )'(\w+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
$known = [regex]::Matches((Get-Command Receive-Page).Definition, "(?m)^\s+'(\w+)' \{") | ForEach-Object { $_.Groups[1].Value }
Check "all $($sent.Count) things the page sends are known" ($sent.Count -gt 25 -and -not @($sent | Where-Object { $_ -notin $known }).Count) (@($sent | Where-Object { $_ -notin $known }) -join ', ')
Wait-Page { $false } 1.5; [void](Page $helpers); $tree.SelectedNode = $node; Send-State

# ---------- files, ask several, Auto ----------
$usable = @(Get-Skills | Where-Object { $_.kind -eq 'library' })
$file = Join-Path $env:TEMP "glass file $PID.txt"; [IO.File]::WriteAllText($file, 'x')
$id = Start-Page "const c = await sheetUp(), t = c.querySelector('h2').textContent + '|' + c.querySelector('.filed').textContent; type(c.querySelector('textarea'), 'Sum it up'); key('Enter'); await sleep(80); const still = !!document.querySelector('#sheets .card:not(.out)'); key('Enter', { ctrlKey: true }); await gone(); return [t, still]"
$script:done = @(); Receive-Page (ConvertTo-Json @{ do = 'files'; path = [string]$node.Tag.path }) @($file); $r = Get-Page $id
$pf = if ("$($script:done)" -match '-PromptFile `?"([^"`]+)') { [IO.File]::ReadAllText($Matches[1]) } else { '' }
Check 'files: handed to a new session with what was asked' ($r[0] -eq "Hand over a file|glass file $PID.txt1 B" -and $r[1] -and $pf -match '(?s)^Sum it up.*glass file') "$r $pf"
Remove-Item -LiteralPath $file
$r = Page "const many = Array.from({ length: 30 }, (_, i) => ({ id: 'm' + i, text: 'A model with a long name ' + i })); openSeveral({ agents: ['claude', 'codex', 'agy'].map(id => ({ id, name: id, models: many })) }); await sheetUp(); const n = () => cols('.whom [role=checkbox]').length, a = n(), ask = await word('.card .prime', 'Ask'), one = free(ask); await tap('.whom .more'); const b = n(), two = free(ask), h = document.querySelector('.card textarea').offsetHeight; key('Escape'); await gone(); return [a, b, one + two, h > 80]"
Check 'Ask several: many models, and the button stays in reach' ("$r" -eq '15 40  True') "$r"
$r = Page "await tap('#several'); const c = await sheetUp(); const all = cols('.whom > div').length; await until(() => cols('.whom [aria-checked=true]').length, 'a choice'); const n = cols('.whom [aria-checked=true]').length; type(c.querySelector('textarea'), 'What is 2 + 2?'); await tap(await word('.card .prime', 'Ask')); await sleep(500); return [all, n, cols('.answer').length]"
$q = ConvertFrom-Json $script:helperText
Check 'Ask several: one column for each that was chosen' ($r[0] -eq 4 -and $r[1] -ge 1 -and $r[1] -eq $r[2] -and @($q.who).Count -eq $r[2] -and $q.question -eq 'What is 2 + 2?' -and "$($script:done)" -match 'helper ask') "$r $($script:done)"
$script:askRuns['0'].session = 'abc'; $glass.Post('{"type":"answer","key":"0","state":"done","text":"It is **4**. <b>x</b>","seconds":2,"model":"claude-opus-5-6","session":"abc"}')
$r = Page "await sleep(200); const a = document.querySelector('.answer'); const t = [a.querySelector('strong').textContent, a.querySelector('.text b') ? 'tag' : 'text', a.querySelector('small').textContent]; await tap(a.querySelector('button')); await gone(); await sleep(250); return t"
Check 'an answer: Markdown, no tags, and it goes on as a chat' (($r -join '|') -eq '4|text|Opus 5.6' -and "$($script:done)" -match '-Mode resume .*-Session "?abc') "$($r -join '|') $($script:done)"
$r = Page "await tap('#auto'); await sheetUp(); type(document.querySelector('.auto input'), 'open it'); key('Enter'); await sleep(150); return document.querySelector('.auto .words').textContent"
Check 'Auto: what is typed goes to it' ($r -eq 'open it' -and "$($script:done)" -match 'helper auto') "$r $($script:done)"
$script:plan = 0; function Invoke-AutoPlan { $script:plan++ }
Send-Page @{ type = 'decided'; say = 'I start it.'; actions = @(@{ do = 'new'; where = 'General'; ai = 'claude'; model = ''; text = 'x' }) }
$r = Page "await sleep(400); const t = document.querySelector('.auto .plan').textContent; key('Escape'); await sleep(3200); const up = !!document.querySelector('.auto'); key('Escape'); await gone(); return [t, up]"
Check 'Auto: says it first, and Esc stops it' ($r[0] -match '^New session in General' -and $r[1] -and $script:plan -eq 0) "$r $($script:plan)"
[void](Page "Auto.open(); await sheetUp()"); Send-Page @{ type = 'decided'; say = 'I start it.'; actions = @(@{ do = 'new'; where = 'General'; ai = 'claude'; model = ''; text = 'x' }) }
$r = Page "await gone(); await sleep(150)"; Check 'Auto: not stopped, it is done' ($script:plan -eq 1) "$r $($script:plan)"
$r = Page "const o = orb.c, home = () => o.parentNode.parentNode.id === 'auto' && !o.onclick, out = []; for (const how of ['button', 'orb', 'beside']) { await tap('#auto'); await sheetUp(); const there = !!o.closest('.auto') && o.clientWidth > 150; if (how === 'button') await tap(await word('.auto .row button', 'Close')); else if (how === 'orb') await tap('.auto canvas'); else document.elementFromPoint(60, innerHeight / 2).dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, button: 0 })); await gone(); await sleep(500); out.push(there && home() && o.clientWidth < 100 && !document.querySelector('.auto')); } return out"
Check 'Auto: closed by its button, the orb and a click beside it; the orb comes and goes back' ("$r" -eq 'True True True' -and $script:plan -eq 1) "$r $($script:plan)"

}

# ---------- Knowledge and Skills: the real notes ----------
if ($Part -eq 'know') {
$usable = @(Get-Skills | Where-Object { $_.kind -eq 'library' })
Remove-Item function:Start-Helper; . (Join-Path $AppRoot 'Helpers.ps1'); . (Join-Path $AppRoot 'Know.ps1')
$title = [regex]::Match([IO.File]::ReadAllText((Join-Path $RepoRoot 'wiki\projects\claude-workspace.md')), '(?m)^# (.+?)\r?$').Groups[1].Value
$r = Page "await tap('#views [data-to=web]'); for (let i = 0; i < 40 && cols('.topic').length < 6; i++) await sleep(250); await sleep(300); type(document.querySelector('#web input'), 'launcher'); await sleep(900); await tap(await word('.topic.sub', $(ConvertTo-Json $title))); await until(() => document.querySelector('.reader:not(.away) .md'), 'the page'); await sleep(500); return [cols('.topic').length, document.querySelector('.reader header').textContent, document.querySelector('.reader .md').textContent.length, document.querySelector('.told2 b').textContent]" 25
Check 'Knowledge: topics, search, one page with its web' ($r[0] -gt 5 -and $r[1] -eq $title -and $r[2] -gt 500) "$r"
$r = Page "await tap(await word('.reader button', 'Edit')); await sleep(150)"; Check 'Knowledge: a page opens in the editor' ("$($script:done)" -match 'edit .*claude-workspace\.md') "$($script:done)"
foreach ($bad in 'wiki/../app/local.md', 'raw/chats/x.md', '../x.md', 'wiki/..\..\x.md', 'C:/x.md') { if (Get-NoteFile $bad) { Check "Knowledge: not $bad" $false '' } }
$r = Page "await tap('#views [data-to=skills]'); await until(() => cols('.skill').length > 5, 'the skills'); await tap(await word('.skill', '$($usable[0].name)')); await until(() => document.querySelector('#skills .md h2, #skills .md p, #skills .md ol') && !document.querySelector('#skills .md').textContent.startsWith('Reading'), 'its text'); await tap(cols('#skills .pick button').find(b => b.textContent === 'General')); await sleep(300); return [cols('.skill em').map(x => x.textContent).join(), document.querySelector('#skills .md').textContent.length]"
Check 'Skills: read one and give it to a project' ($r[0] -eq 'Always in General' -and $r[1] -gt 300 -and "$($node.Tag.skills)" -eq $usable[0].id) "$r / $($node.Tag.skills)"
$r = Page "await tap(await word('#skills .prime', 'Start a chat with it')); const c = await sheetUp(), on = cols('.card .pick [aria-checked=true]').map(x => x.textContent).join(); await tap(await word('.card .prime', 'Start')); await gone(); return on"
Check 'Skills: a chat with it' ($r -match [regex]::Escape($usable[0].name) -and "$($script:done)" -match '-Skills') "$r $($script:done)"
$node.Tag.Remove('skills')
$r = Page "key('Escape'); await sleep(200); return view"; Check 'Esc goes back to the projects' ($r -eq 'projects') $r
}

if ($Part -eq 'window') {
$other = New-Object GlassWindow('x', 'x', 'other', $glass.Icon); $free = 'Ctrl+Alt+Shift+F11'
$a = "$($glass.SetHotkey($free)) $($other.SetHotkey($free)) $($glass.SetHotkey('')) $($other.SetHotkey($free)) $($glass.SetHotkey('L')) $($glass.SetHotkey('Ctrl+Nothing'))"
$other.Dispose(); Check 'hotkey: free, taken, given back, no such key' ($a -eq 'True False True True False False') $a
# Windows must not draw a title bar behind the slab (its edge is see-through): when the window gets the keyboard, and when it comes back from the task bar.
# It only draws on the screen, so the window is there for a moment, behind everything else.
Add-Type -Namespace TestWin -Name Api -MemberDefinition '[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, IntPtr l); [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int hh, uint f);'
$at = $glass.Location; $lit = foreach ($what in 'keyboard', 'back') {
    [void][TestWin.Api]::SetWindowPos($glass.Handle, [IntPtr]1, 100, 60, 0, 0, 0x11)
    if ($what -eq 'back') { $glass.WindowState = 'Minimized'; Wait-Page { $false } 0.3; $glass.WindowState = 'Normal' } else { [void][TestWin.Api]::SendMessage($glass.Handle, 0x86, [IntPtr]1, [IntPtr]::Zero) }
    foreach ($try in 1..5) {                                     # a title bar would stay; a window on its way back on a busy computer does not
        Wait-Page { $false } 0.4; $f = [IO.Path]::GetTempFileName(); $glass.Picture($f); $b = New-Object System.Drawing.Bitmap $f; $n = 0
        foreach ($y in 1, 4) { for ($x = 0; $x -lt $b.Width; $x += 3) { $p = $b.GetPixel($x, $y); if ($p.R + $p.G + $p.B -gt 60) { $n++ } } }; $b.Dispose(); Remove-Item -LiteralPath $f; if (-not $n) { break }
    }
    $n
}
$glass.Location = $at; Check 'nothing of a title bar behind the slab' ("$lit" -eq '0 0') "$lit"
$glass.ToTray = $true; $glass.Close(); Wait-Page { $false } 2.5
Check 'closing sends it to the tray' (-not $glass.Visible -and -not $glass.IsDisposed) ''
$wnd = [GlassWindow].GetMethod('WndProc', [Reflection.BindingFlags]'Instance, NonPublic'); $press = [System.Windows.Forms.Message]::Create($glass.Handle, 0x312, [IntPtr]1, [IntPtr]0)
[void]$wnd.Invoke($glass, @($press)); Wait-Page { $glass.Visible } 3; $r = Page "await until(() => document.activeElement.id, 'the keyboard'); return [document.hidden, document.activeElement.id]"
Check 'the hotkey brings it up, ready for typing' ($glass.Visible -and $r[0] -eq $false -and $r[1] -eq 'filter') "$r"
$one = [GlassWindow]::Only("AI-Launcher-test-$PID"); $glass.Listen("AI-Launcher-test-$PID"); $glass.Close(); Wait-Page { $false } 0.3; $hidden = -not $glass.Visible
$two = [GlassWindow]::Only("AI-Launcher-test-$PID"); Wait-Page { $glass.Visible } 3
Check 'a second start shows the window that is there' ($one -and -not $two -and $hidden -and $glass.Visible) "$one / $two / $hidden"
$startedAt = [DateTime]::UtcNow; $a = Test-NewerApp; $startedAt = [DateTime]::UtcNow.AddYears(-5); $b = Test-NewerApp
Check 'a newer app is noticed' (-not $a -and $b) "$a $b"
foreach ($see in $false, $true) { $glass.SetLook($see); $settings.clear = if ($see) { '' } else { 'off' }; Send-State; $r = Page "await sleep(150); return document.body.className"; Check "see-through: $see" (($r -match '\bclear\b') -eq $see -and ($glass.Look -eq 'clear') -eq $see) "$r $($glass.Look)" }
# The edges of the page and what Windows takes the drag for. The drag itself needs a real pointer.
$r = Page "return cols('#edges i').map(e => { const r = e.getBoundingClientRect(), a = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2); return e.dataset.edge + (a === e ? '' : ' covered'); }).join()"
Check 'all eight edges can be taken' ($r -eq 't,b,l,r,tl,tr,bl,br') $r
$script:moves = @(); $glass.Add_ResizeBegin({ $script:moves += 'begin'; [GlassTest]::PostMessage($glass.Handle, 0x202, [IntPtr]0, [IntPtr]0) }); $glass.Add_ResizeEnd({ $script:moves += 'end' })
Add-Type 'using System; using System.Runtime.InteropServices; public class GlassTest { [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, int m, IntPtr w, IntPtr l); }'
$glass.SizeFrom('br'); Wait-Page { $script:moves.Count -ge 2 } 2; Check 'an edge starts the sizing of Windows' ("$($script:moves)" -eq 'begin end') "$($script:moves)"
$script:asks = @(); $real = (Get-Command Receive-Page).ScriptBlock; function Receive-Page([string]$json, [string[]]$files = @()) { if ($json -like '*"window"*') { $script:asks += (ConvertFrom-Json $json).what } else { & $real $json $files } }
$r = Page "const m = (e, d) => e.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true, button: 0, detail: d })); m(document.querySelector('#bar h1'), 1); m(document.querySelector('#bar h1'), 2); m(`$('settings'), 1); await sleep(200)"
Check 'the bar moves the window, two clicks maximize it' ("$($script:asks)" -eq 'move max') "$r $($script:asks)"
$glass.WindowState = 'Maximized'; Wait-Page { $false } .6; $r = Page "await sleep(250); return [document.body.classList.contains('max'), innerWidth, innerHeight]"
$a = [System.Windows.Forms.Screen]::FromHandle($glass.Handle).WorkingArea
Check 'maximized: it fills the screen but not the task bar' ($r[0] -and $glass.ClientSize.Width -in ($a.Width - 2), $a.Width -and $glass.ClientSize.Height -in ($a.Height - 2), $a.Height) "$r, inside $($glass.ClientSize), screen $a"
$glass.WindowState = 'Normal'; Wait-Page { $false } .6; $r = Page "await sleep(250); return document.body.classList.contains('max')"; Check 'and back' (-not $r) "$r"
$glass.Size = New-Object System.Drawing.Size(300, 200); Wait-Page { $false } .3
Check 'it has a smallest size' ($glass.Width -ge 800 -and $glass.Height -ge 540) "$($glass.Size)"
$r = Page "await sleep(200); return cols('#bar button, #stage .acts button, #hero button, #foot button').filter(b => b.offsetParent && !b.disabled).map(free).filter(Boolean).join(', ') + (document.documentElement.scrollWidth > innerWidth ? ' too wide' : '')"
Check 'also then nothing is covered' ($r -eq '') $r
}

Check 'no error on the way' (-not $script:pageError) $script:pageError
$glass.Quit(); Wait-Page { $glass.IsDisposed } 3
Check 'Quit ends it' $glass.IsDisposed ''
Remove-Item -LiteralPath $acc -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "$script:pass passed, $script:fail failed, $([int]$took.Elapsed.TotalSeconds) s"
exit [int]($script:fail -gt 0)
