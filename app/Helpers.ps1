# What the launcher does beside showing the list: programs that work in the background and report line by line, one question to several AIs
# (ask.mjs), what each project used of the plans (usage.mjs), and files dropped on a project.
# Dot-sourced by Page.ps1. Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.

# ---------- programs beside the window ----------
$script:helpers = @{}
# Runs a program with $text as its input; $line gets each line it writes, $done at the end whether it went well.
function Start-Helper([string]$name, [string]$exe, [string[]]$arguments, [string]$text, [scriptblock]$line, [scriptblock]$done, [string]$dir = $AppRoot) {
    Stop-Helper $name
    $psi = New-Object System.Diagnostics.ProcessStartInfo $exe
    $psi.Arguments = (@($arguments | ForEach-Object { Format-Argument $_ })) -join ' '; $psi.WorkingDirectory = $dir; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $p = [System.Diagnostics.Process]::Start($psi); [Desk]::EndWithMe($p.Handle)
    $b = (New-Object Text.UTF8Encoding $false).GetBytes($text); $p.StandardInput.BaseStream.Write($b, 0, $b.Length); $p.StandardInput.BaseStream.Flush(); $p.StandardInput.Close()
    $script:helpers[$name] = @{ proc = $p; read = $p.StandardOutput.ReadLineAsync(); line = $line; done = $done }
    $helperWatch.Start()
}
function Stop-Helper([string]$name) {
    $h = $script:helpers[$name]; if (-not $h) { return }
    $script:helpers.Remove($name)
    if (-not $h.proc.HasExited) { $k = New-Object System.Diagnostics.ProcessStartInfo 'taskkill.exe', "/PID $($h.proc.Id) /T /F"; $k.UseShellExecute = $false; $k.CreateNoWindow = $true; try { [void][System.Diagnostics.Process]::Start($k) } catch { } }
}
$helperWatch = New-Object System.Windows.Forms.Timer
$helperWatch.Interval = 60
$helperWatch.Add_Tick({
    if (-not $script:helpers.Count) { $helperWatch.Stop(); return }
    foreach ($name in @($script:helpers.Keys)) {
        $h = $script:helpers[$name]
        for ($i = 0; $i -lt 60 -and $h.read.IsCompleted; $i++) {
            $l = if ($h.read.IsFaulted) { $null } else { $h.read.Result }
            if ($null -eq $l) {
                if ($script:helpers[$name] -eq $h) { $script:helpers.Remove($name) }
                [void]$h.proc.WaitForExit(2000); $ok = $h.proc.HasExited -and $h.proc.ExitCode -eq 0
                if ($h.done) { try { & $h.done $ok } catch { $script:pageError = "$($_.Exception.Message)`n$($_.ScriptStackTrace)" } }
                break
            }
            if ($l) { try { & $h.line $l } catch { $script:pageError = "$($_.Exception.Message)`n$($_.ScriptStackTrace)" } }
            $h.read = $h.proc.StandardOutput.ReadLineAsync()
        }
    }
})

# ---------- one question to several ----------
$script:askRuns = @{}
function Start-Asking($m) {
    $node = $tree.SelectedNode; $dir = Get-NodeDir $node; $q = ([string]$m.question).Trim(); if (-not $dir -or -not $q -or -not $NodeExe) { return }
    if (-not (Test-Path -LiteralPath $dir)) { if (-not (Confirm-Folder $node)) { return } }
    $script:askRuns = @{}; $i = 0
    $who = @(foreach ($w in @($m.who)) {
        $ai = [string]$w.ai; if (-not $Agents.Contains($ai) -or (Get-AgentProblem $ai)) { continue }
        $n = Get-AccountNow $ai ([string]$w.model); $way = Get-RunWay $ai $n; $key = "$($i)"; $i++
        $script:askRuns[$key] = @{ ai = $ai; model = [string]$w.model; account = $n; path = [string]$node.Tag.path; session = '' }
        @{ key = $key; ai = $ai; model = [string]$w.model; run = $way.run; env = $way.env }
    })
    if (-not $who.Count) { return }
    $settings.asked = (@($who | ForEach-Object { "$($_.ai) $($_.model)".Trim() }) -join ', '); Save-Local
    $brief = ''; $f = Join-Path $RepoRoot ".brain\start\ask-$PID.md"
    try { [void][IO.Directory]::CreateDirectory((Split-Path $f)); if ((Invoke-Brain @('brief', '--dir', $dir, '--out', $f)).Code -eq 0) { $brief = [IO.File]::ReadAllText($f) } } catch { }
    Start-Helper 'ask' $NodeExe @((Join-Path $AppRoot 'ask.mjs')) (ConvertTo-Json -InputObject @{ dir = $dir; question = $q; brief = $brief; who = $who } -Depth 6 -Compress) {
        param($l) $j = ConvertFrom-Json $l; $r = $script:askRuns[[string]$j.key]; if ($r -and $j.session) { $r.session = [string]$j.session }; $glass.Post($l)
    } { param($ok) Send-Page @{ type = 'asked' } }
}
# Goes on with one of the answers, as a chat in the terminal.
function Resume-Asked([string]$key) {
    $r = $script:askRuns[$key]; if (-not $r -or -not $r.session) { return }
    Select-Node $r.path; $more = @('-Session', $r.session)
    if ($r.ai -eq 'claude' -and (Get-OpenIn) -eq 'desktop') { $more += '-Terminal' }   # the app knows only chats that were started in it or in a terminal
    Start-Session $tree.SelectedNode 'resume' $r.ai $(if ($r.ai -in 'claude') { '' } else { $r.model }) $more $r.account
}

# ---------- usage per project ----------
function Start-Usage {
    if (-not $NodeExe) { return }
    $topics = @{}; try { (Get-Content -LiteralPath (Join-Path $AppRoot 'chat-topics.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json).PSObject.Properties | Where-Object { $_.Name -ne '_' } | ForEach-Object { $topics[$_.Name] = Expand-ProjectPath ([string]$_.Value) } } catch { }
    $projects = @(foreach ($p in Get-AllProjects) { @{ name = [string]$p.name; dir = (Expand-ProjectPath $p.path) } }) + @(foreach ($c in $script:hiddenCats) { foreach ($p in $c.projects) { @{ name = [string]$p.name; dir = (Expand-ProjectPath $p.path); company = $true } } })
    $order = @{ projects = $projects; topics = $topics; codex = @(Get-AccountNumbers 'codex' | ForEach-Object { Get-CodexHome $_ }) }
    Start-Helper 'usage' $NodeExe @((Join-Path $AppRoot 'usage.mjs'), (Join-Path $KeyDir 'usage.json')) (ConvertTo-Json -InputObject $order -Depth 5 -Compress) { param($l) $glass.Post($l) } { param($ok) if (-not $ok) { Send-Page @{ type = 'usage'; problem = 'The chats could not be read.' } } }
}

# ---------- files dropped on a project ----------
function Receive-Files([string]$path, [string[]]$files) {
    $files = @($files | Where-Object { $_ -and (Test-Path -LiteralPath $_) }); if (-not $files.Count) { return }
    Select-Node $path; $node = $tree.SelectedNode; if (-not (Get-NodeDir $node)) { Send-Page @{ type = 'toast'; text = 'Drop files on a project.' }; return }
    $last = Get-LastChat $node; $s = Get-Start $node
    $r = Ask-Page @{ kind = 'files'; project = [string]$node.Text; start = @{ agent = $s.agent; model = $s.model }; last = $(if ($last) { @{ title = [string]$last.title; agent = [string]$last.agent; model = [string]$last.model } })
        files = @($files | ForEach-Object { @{ name = (Split-Path $_ -Leaf); dir = (Test-Path -LiteralPath $_ -PathType Container); size = $(if (Test-Path -LiteralPath $_ -PathType Leaf) { [long](Get-Item -LiteralPath $_).Length } else { 0 }) } }) }
    if (-not $r) { return }
    $say = ([string]$r.text).Trim()
    $text = "$(if ($say) { $say } else { 'Look at these files. Say in two or three lines what they are, then ask me what to do with them.' })`n`n$(if ($files.Count -eq 1) { 'The file' } else { 'The files' }) (they stay where they are; copy one into the project only if the work needs it):`n" + (($files | ForEach-Object { "- $_" }) -join "`n")
    if ([string]$r.how -eq 'last' -and $last) { Resume-Chat $node $last $false $text $files; return }
    if ([string]$r.how -eq 'pick') { New-Session $node -Text $text -Look $files } else { New-Session $node -Same -Text $text -Look $files }
}
