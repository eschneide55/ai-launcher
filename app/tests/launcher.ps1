# Test: what the launcher's buttons would start, without opening a window, a terminal or an AI. It loads the launcher with
# -NoShow and puts stand-ins in place of Start-Process and the two windows. Reads the real project list, changes nothing.
#   powershell -STA -ExecutionPolicy Bypass -File app\tests\launcher.ps1        (a few seconds; keep this file ASCII)
. (Join-Path (Split-Path $PSScriptRoot) 'Claude-Launcher.ps1') -NoShow
$script:pass = 0; $script:fail = 0; $script:started = $null; $script:picked = $null; $script:chosen = $null; $script:said = @()
function Check([string]$name, [bool]$ok) { if ($ok) { $script:pass++; Write-Host "PASS $name" } else { $script:fail++; Write-Host "FAIL $name  $($script:started)  $($script:said -join ' | ')" } }
function Start-Process([Parameter(Position = 0)][string]$FilePath, [ValidateNotNullOrEmpty()][string[]]$ArgumentList, $WorkingDirectory) { $script:started = $ArgumentList -join ' ' }
function Select-Agent { $script:asked = $args -join ' | '; $script:picked }
function Show-Chats { $script:chosen }
function Show-Message([string]$text) { $script:said += $text; 'Yes' }
function Get-OpenIn { $script:openIn }
$AccountsFile = Join-Path $AppRoot 'none.json'; $AccountsDir = Join-Path $AppRoot 'none'   # one account of each AI: everything starts as it did before there were several (those: accounts.ps1, glass.ps1)
function Run([scriptblock]$do) { $script:started = $null; $script:said = @(); & $do }
$script:openIn = 'terminal'
$node = Get-AllProjectNodes | Where-Object { $_.Text -eq 'General' } | Select-Object -First 1
$tree.SelectedNode = $node

$script:picked = @{ agent = 'codex'; model = 'gpt-6.3-astra'; brief = $true }
Run { New-Session $node }; Check 'new session: the chosen AI and model' ($script:started -match '-Mode new -Tool codex -Model "gpt-6\.3-astra"$')
$script:picked = @{ agent = 'claude'; model = ''; brief = $false }
Run { New-Session $node }; Check 'new session: default model, no briefing' ($script:started -match '-Mode new -Tool claude -NoBrief$')
Check 'the choice is offered again' ($settings.agent -eq 'claude')
$script:picked = $null
Run { New-Session $node }; Check 'cancelled: nothing starts' ($null -eq $script:started)
$chat = [pscustomobject]@{ id = '11111111-0000-4000-8000-000000000001'; ref = 'c:11111111'; agent = 'codex'; title = 'T'; project = 'General'; here = $true; cwd = '' }
Run { Resume-Chat $node $chat $false }; Check 'continue: the same AI opens its own chat' ($script:started -match '-Mode resume -Tool codex -Session 11111111-0000-4000-8000-000000000001$')
$script:picked = @{ agent = 'agy'; model = 'gemini-4-neon-high'; brief = $true }
Run { Resume-Chat $node $chat $true }; Check 'another AI: a new session with the record' ($script:started -match '-Mode new -Tool agy -Handoff c:11111111 -Model "gemini-4-neon-high"$')
$chat.here = $false
Run { Resume-Chat $node $chat $false }; Check 'chat of another computer: goes on from the record' ($script:started -match '-Handoff c:11111111')
$chat.here = $true; $chat.agent = 'claude'
Run { Resume-Chat $node $chat $false }; Check 'Claude chat that is not in this folder: goes on from the record' ($script:started -match '-Handoff c:11111111')
$real = Get-ChildItem -LiteralPath (Get-DataDir (Get-NodeDir $node)) -Filter *.jsonl -ErrorAction SilentlyContinue | Select-Object -First 1
if ($real) { $chat.id = $real.BaseName; Run { Resume-Chat $node $chat $false }; Check 'Claude chat of this folder: opens again' ($script:started -match "-Mode resume -Tool claude -Session $($real.BaseName)$") }
$script:openIn = 'desktop'
if ($real) { Run { Resume-Chat $node $chat $false }; Check 'desktop app: Claude opens there' ($script:started -match '-Desktop$' -and $script:started -notmatch '-NoExit') }
Run { Resume-Chat $node $chat $true }; Check 'desktop app: another AI still gets a terminal' ($script:started -match '-NoExit' -and $script:started -notmatch '-Desktop')
$script:openIn = 'browser'
if ($real) { Run { Resume-Chat $node $chat $false }; Check 'browser: the session keeps its tab' ($script:started -match '-Browser$' -and $script:started -match '-NoExit' -and $script:started -notmatch '-Desktop') }
$script:picked = @{ agent = 'claude'; model = 'opus'; brief = $true }
Run { Resume-Chat $node $chat $true }; Check 'browser: another model for the same chat opens there too' ($script:started -match '-Mode resume -Tool claude -Session \S+ -Browser -Model "opus"$')
$script:picked = @{ agent = 'codex'; model = ''; brief = $true }
Run { New-Session $node }; Check 'browser: another AI still gets a terminal' ($script:started -match '-Tool codex$')
$script:openIn = 'terminal'
$chat.project = ''; $script:chosen = @{ chat = $chat; how = 'continue' }; $tree.SelectedNode = $node.Parent
Run { Open-Chats $node.Parent -All }; Check 'chat without a project, no project selected: says so' ($null -eq $script:started -and $script:said.Count -eq 1)
# The address the browser opens: the session's own, never that of an older one or of another folder; without one, the list.
$rec = Join-Path $env:TEMP "launcher-test-$PID"; [void][IO.Directory]::CreateDirectory($rec)
try {
    $here = (Get-NodeDir $node)
    function Add-Record([string]$name, [long]$at, [string]$cwd, [string]$id) { [IO.File]::WriteAllText((Join-Path $rec "$name.json"), (ConvertTo-Json @{ startedAt = $at; cwd = $cwd; bridgeSessionId = $id })) }
    Add-Record '1' 1000 $here 'session_old'; Add-Record '2' 3000 'C:\elsewhere' 'session_other'; [IO.File]::WriteAllText((Join-Path $rec '3.json'), '{"startedAt":')
    Check 'browser address: none yet gives the list' ((Get-BrowserLink $here 2000 0 $rec) -eq 'https://claude.ai/code')
    Add-Record '4' 2500 $here 'session_new'
    Check 'browser address: the session just started' ((Get-BrowserLink $here 2000 0 $rec) -eq 'https://claude.ai/code/session_new')
} finally { Remove-Item -LiteralPath $rec -Recurse -Force }
# Nothing in the window lies on top of something else: what is covered is neither seen nor clicked (the title did that to
# the Browser and App buttons, 2026-12-30).
$over = @()
$stack = New-Object System.Collections.Stack; $stack.Push($form)
while ($stack.Count) {
    $kids = @($stack.Pop().Controls)
    for ($i = 0; $i -lt $kids.Count; $i++) {
        if ($kids[$i].Controls.Count) { $stack.Push($kids[$i]) }
        for ($j = $i + 1; $j -lt $kids.Count; $j++) { if ($kids[$i].Bounds.IntersectsWith($kids[$j].Bounds)) { $over += "'$($kids[$i].Text)' and '$($kids[$j].Text)'" } }
    }
}
$script:started = $null; $script:said = $over
Check 'nothing in the window covers anything else' ($over.Count -eq 0)
$script:setTo = $settings.app
$click = [System.Windows.Forms.Control].GetMethod('OnClick', [Reflection.BindingFlags]'Instance, NonPublic')   # PerformClick does nothing in a window that is not shown
foreach ($k in 'browser', 'desktop', 'terminal') { [void]$click.Invoke($openButtons[$k], @([EventArgs]::Empty)); Check "the button for $k chooses it" ($settings.app -eq $k) }
$settings.app = $script:setTo
foreach ($a in $Agents.Keys) { $m = @(Get-AgentModels $a); Check "models of $a" ($m.Count -ge 1 -and @($m | Where-Object { -not $_.Text }).Count -eq 0) }
Write-Host "$script:pass passed, $script:fail failed"
exit [int]($script:fail -gt 0)
