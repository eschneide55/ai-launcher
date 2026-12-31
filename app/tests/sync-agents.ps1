# Test: a Codex chat goes from one computer to another through the real Sync.ps1 and real git, in a sandbox: two fake user
# folders, two workspaces and two local bare repos. GitHub, the real chats and the real sync are not touched.
#   powershell -ExecutionPolicy Bypass -File app\tests\sync-agents.ps1        (about half a minute; keep this file ASCII)
$app = Split-Path $PSScriptRoot
$T = Join-Path ([IO.Path]::GetTempPath()) ('ai-sync-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$U = $T.Replace('\', '/')   # as an address: Sync.ps1 finds the chats repo next to it
$script:pass = 0; $script:fail = 0
function Check([string]$name, [bool]$ok, [string]$detail = '') { if ($ok) { $script:pass++; Write-Host "PASS $name" } else { $script:fail++; Write-Host "FAIL $name  $detail" } }
function Put([string]$f, [string]$t) { [void][IO.Directory]::CreateDirectory((Split-Path $f)); [IO.File]::WriteAllText($f, $t) }
$old = $env:USERPROFILE; $oldConfig = $env:GIT_CONFIG_GLOBAL
$env:KLL_SYNC_MUTEX = "Local\ai-sync-test-$PID"
function Sync([string]$pc) {
    $env:USERPROFILE = "$T\$pc"
    $f = "$T\$pc.json"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$T\$pc\Claude\app\Sync.ps1" -Quiet -ResultFile $f | Out-Null
    $env:USERPROFILE = $old
    Get-Content -LiteralPath $f -Raw | ConvertFrom-Json
}
try {
    [void][IO.Directory]::CreateDirectory($T)
    Put "$T\gitconfig" "[user]`n`tname = t`n`temail = t@localhost`n[core]`n`tautocrlf = false`n[init]`n`tdefaultBranch = main`n"
    $env:GIT_CONFIG_GLOBAL = "$T\gitconfig"
    foreach ($r in 'ws.git', 'claude-chats.git') { & git init -q --bare "$T\$r" }
    $a = "$T\A\Claude"; $b = "$T\B\Claude"
    [void][IO.Directory]::CreateDirectory("$a\app"); [void][IO.Directory]::CreateDirectory("$T\B\.codex")
    Copy-Item -Path "$app\*.ps1" -Destination "$a\app"; Copy-Item -LiteralPath "$app\brain" -Destination "$a\app\brain" -Recurse
    Copy-Item -LiteralPath (Join-Path (Split-Path $app) '.gitignore') -Destination "$a\.gitignore"
    Put "$a\app\projects.json" '{"categories":[{"name":"General","projects":[{"name":"Wash","path":"~\\Claude\\Wash"}]}]}'
    Put "$a\Wash\CLAUDE.md" "# Wash`n"
    & git -C $a init -q; & git -C $a remote add origin "$U/ws.git"; & git -C $a add -A; & git -C $a commit -q -m first; & git -C $a push -q -u origin main 2>$null
    & git clone -q "$U/ws.git" $b
    $id = '01a2b84b-3f16-7453-9042-000000000001'; $rel = ".codex\sessions\2026\12\07\rollout-2026-12-07T11-00-00-$id.jsonl"
    $cwd = "$a\Wash".Replace('\', '\\')
    Put "$T\A\$rel" ("{`"timestamp`":`"2026-12-07T10:00:00.000Z`",`"type`":`"session_meta`",`"payload`":{`"id`":`"$id`",`"cwd`":`"$cwd`",`"source`":`"cli`"}}`n" +
        "{`"timestamp`":`"2026-12-07T10:00:02.000Z`",`"type`":`"response_item`",`"payload`":{`"type`":`"message`",`"role`":`"user`",`"content`":[{`"type`":`"input_text`",`"text`":`"codexword please`"}]}}`n")
    $claude = "$T\A\.claude\projects\" + ("$a\Wash" -replace '[^A-Za-z0-9]', '-') + '\aaaaaaaa-0000-4000-8000-000000000001.jsonl'
    Put $claude "{`"parentUuid`":null,`"type`":`"user`",`"timestamp`":`"2026-12-07T10:00:00.000Z`",`"message`":{`"role`":`"user`",`"content`":`"claudeword`"}}`n"

    $r = Sync 'A'; Check 'computer A: the sync succeeds' ($r.ok) (@($r.problems) -join '; ')
    Check 'the Codex chat is in the chats repo' ([bool]((& git -C "$T\claude-chats.git" ls-tree -r --name-only main) -match "_codex/.*$id"))
    Check 'the search index is not in the workspace repo' (-not ((& git -C "$T\ws.git" ls-tree -r --name-only main) -match '\.brain'))
    $r = Sync 'B'; Check 'computer B: the sync succeeds' ($r.ok) (@($r.problems) -join '; ')
    Check 'computer B: the Codex chat lies where Codex looks' (Test-Path -LiteralPath "$T\B\$rel")
    Check 'computer B: the Claude chat came too' ([bool](Get-ChildItem "$T\B\.claude\projects" -Recurse -Filter 'aaaaaaaa*.jsonl' -ErrorAction SilentlyContinue))
    [IO.File]::AppendAllText("$T\B\$rel", "{`"timestamp`":`"2026-12-08T10:00:00.000Z`",`"type`":`"response_item`",`"payload`":{`"type`":`"message`",`"role`":`"user`",`"content`":[{`"type`":`"input_text`",`"text`":`"more from B`"}]}}`n")
    [void](Sync 'B'); $r = Sync 'A'
    Check 'continued on B, it is longer on A as well' ($r.ok -and [IO.File]::ReadAllText("$T\A\$rel") -match 'more from B') (@($r.problems) -join '; ')
} finally {
    $env:USERPROFILE = $old; $env:GIT_CONFIG_GLOBAL = $oldConfig; Remove-Item Env:KLL_SYNC_MUTEX -ErrorAction SilentlyContinue
    if ($T -like (Join-Path ([IO.Path]::GetTempPath()) 'ai-sync-*')) { Remove-Item -LiteralPath $T -Recurse -Force -ErrorAction SilentlyContinue }
}
Write-Host "$script:pass passed, $script:fail failed"
exit [int]($script:fail -gt 0)
