# Auto: the user says or types what he wants, a small Claude model without any tool decides which
# project, AI and model that means (auto.mjs), and the launcher does it. Speech is recognised on this computer by the recogniser of the
# company's office, when that is installed (HQ\office\Setup-Voice.ps1): the recording goes to that program and nowhere else, and is never
# written to disk. It answers with a voice of Windows. Dot-sourced by Page.ps1. Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
$DefaultAutoKey = 'Ctrl+Alt+J'
$script:autoPlan = $null; $script:autoTalk = @(); $script:ears = $null; $script:earsUsed = [DateTime]::MinValue

# How an account's AI is started from another program: @{ run = program and first arguments; env }.
function Get-RunWay([string]$ai, [int]$n) {
    switch ($ai) {
        'codex' { @{ run = @($NodeExe, (Get-AgentExe 'codex')); env = @{ CODEX_HOME = (Get-CodexHome $n) } } }
        'agy' { if ($n -gt 1) { @{ run = @((Get-AgentExe 'agy'), "--gemini_dir=$(Get-AccountDir 'agy' $n)"); env = @{ SSH_CONNECTION = $GoogleOverSsh } } } else { @{ run = @(Get-AgentExe 'agy'); env = @{} } } }
        'deepseek' { @{ run = @(Get-AgentExe 'claude'); env = (Get-DeepSeekVars $n 'deepseek-flash[1m]') } }
        default { if ($n -gt 0 -and $n -ne [int](Read-Accounts).claude.here -and (Find-Cswap)) { @{ run = @((Find-Cswap), 'run', "$n", '--'); env = @{} } } else { @{ run = @(Get-AgentExe 'claude'); env = @{} } } }
    }
}
function Get-PlanLines {
    foreach ($ai in $AccountAIs) {
        $now = Get-AccountNow $ai
        foreach ($a in @(Get-Accounts $ai)) { "$($AccountTitle[$ai]), $(Get-AccountName $ai $a.n)$(if ($a.plan) { " ($($a.plan))" })$(if ([int]$a.n -eq $now) { ', in use' }): " + $(if ($a.signedIn -eq $false) { 'signed out' } elseif ($a.left) { "$($a.left) left" } elseif (@($a.limits).Count) { (@($a.limits | Where-Object { $_ } | ForEach-Object { "$([Math]::Round(100 * (1 - $_.used))) % left of $(@{ '5 h' = 'the 5 hours'; week = 'the week'; month = 'the month'; day = 'the day' }[[string]$_.name])" }) -join ', ') } else { 'no figures' }) }
    }
}
# What Auto knows of the projects, for one request.
function Start-Auto([string]$text) {
    $text = $text.Trim(); if (-not $text) { return }
    $script:autoPlan = $null; $script:autoAsked = $text; Stop-Speech
    $cards = $null; try { $cards = ConvertFrom-Json $script:homeJson.cards } catch { }
    $chats = @(); try { $chats = @(ConvertFrom-Json $script:homeJson.chats | ForEach-Object { $_ }) } catch { }
    $projects = @(foreach ($c in $tree.Nodes) { foreach ($n in $c.Nodes) {
        $s = Get-Start $n; $own = @($chats | Where-Object { $_.project -eq $n.Text } | Select-Object -First 3)
        @{ name = [string]$n.Text; category = [string]$c.Text; last = @{ ai = $s.agent; model = $s.model }; open = @(@($cards.($n.Text).open) | Where-Object { $_ } | Select-Object -First 4)
            chats = @($own | ForEach-Object { @{ ref = [string]$_.ref; ai = [string]$_.agent; model = [string]$_.model; title = [string]$_.title; when = (Format-ChatTime $_.ended) } }) }
    } })
    $models = @{}; foreach ($ai in $Agents.Keys) { if (-not (Get-AgentProblem $ai)) { $models[$ai] = @(Get-AgentModels $ai (Get-AccountNow $ai) | ForEach-Object { [string]$_.Id }) } }
    $names = @{}; foreach ($p in Get-AllProjects) { $names[[string]$p.path] = [string]$p.name }
    $order = @{ request = $text; now = (Get-Date).ToString('ddd d MMM yyyy, HH:mm', [Globalization.CultureInfo]::InvariantCulture); projects = $projects; models = $models; plans = @(Get-PlanLines); talk = @($script:autoTalk | Select-Object -Last 4)
        running = @($script:running | Where-Object { $_.id } | ForEach-Object { @{ id = $_.id; project = $names[$_.project]; ai = $_.agent; status = $_.status; name = $_.name } }); node = $NodeExe; brain = $BrainFile; skills = @(Get-Skills | Where-Object { $_.kind -eq 'library' } | ForEach-Object { @{ id = $_.id; name = $_.name; about = $_.about } }) }
    if ($models.claude) { $w = Get-RunWay 'claude' (Get-AccountNow 'claude'); $order.run = $w.run; $order.env = $w.env }
    Start-Helper 'auto' $NodeExe @((Join-Path $AppRoot 'auto.mjs')) (ConvertTo-Json -InputObject $order -Depth 8 -Compress) { param($l) Receive-Decision (ConvertFrom-Json $l) } { param($ok) if (-not $ok) { Send-Page @{ type = 'decided'; say = 'That did not work. Try it again, or start it by hand.'; actions = @() } } }
}
function Receive-Decision($d) {
    $script:autoPlan = @($d.actions | Where-Object { $_ })
    $script:autoTalk = @($script:autoTalk | Select-Object -Last 5) + @{ user = $script:autoAsked; said = [string]$d.say }
    $shown = @(foreach ($a in $script:autoPlan) {
        switch ([string]$a.do) {
            'new' { @{ do = 'new'; ai = [string]$a.ai; model = [string]$a.model; where = [string]$a.project; text = [string]$a.task; skills = @(foreach ($i in @($a.skills)) { Get-Skills | Where-Object { $_.id -eq $i } | ForEach-Object { $_.name } }) } }
            'resume' { $c = Get-PageChat ([string]$a.chat); @{ do = 'resume'; ai = [string]$c.agent; model = [string]$c.model; where = [string]$c.project; title = [string]$c.title; text = [string]$a.task } }
            'ask' { @{ do = 'ask'; where = [string]$a.project; text = [string]$a.question; who = @($a.who | ForEach-Object { @{ ai = [string]$_.ai; model = [string]$_.model } }) } }
            'tab' { $s = $script:running | Where-Object { $_.id -eq [string]$a.id } | Select-Object -First 1; @{ do = 'tab'; ai = [string]$s.agent; where = ''; title = [string]$s.name; text = '' } }
            default { @{ do = [string]$a.do; where = [string]$a.project; what = [string]$a.what; text = '' } }
        }
    })
    Send-Page @{ type = 'decided'; say = [string]$d.say; actions = $shown; by = [string]$d.by }
    if ($settings.speak -ne 'off') { Start-Speech ([string]$d.say) ([string]$d.lang) }
}
# The page lets a moment pass in which the user can stop it, then asks for this.
function Invoke-AutoPlan {
    $plan = @($script:autoPlan); $script:autoPlan = $null
    foreach ($a in $plan) {
        $node = Get-AllProjectNodes | Where-Object { $_.Text -eq [string]$a.project } | Select-Object -First 1
        switch ([string]$a.do) {
            'new' { if ($node) { $tree.SelectedNode = $node; Set-Start $node ([string]$a.ai) ([string]$a.model) 0 $true; Start-Session $node 'new' ([string]$a.ai) ([string]$a.model) (@(New-PromptArgument ([string]$a.task)) + @(New-SkillArgument @($a.skills))) } }
            'resume' { Resume-Chat $tree.SelectedNode (Get-PageChat ([string]$a.chat)) $false ([string]$a.task) }
            'ask' { if ($node) { $tree.SelectedNode = $node; Send-State; Send-Page @{ type = 'asking'; question = [string]$a.question; who = @($a.who); agents = @(Get-AgentList) } } }
            'tab' { Open-Running ([string]$a.id) }
            'show' { if ($node) { $tree.SelectedNode = $node; Send-State } }
            'open' { Send-Page @{ type = 'open'; what = [string]$a.what; q = [string]$a.q } }
        }
    }
}

# ---------- it hears ----------
function Get-EarsConfig {
    foreach ($root in $env:AI_LAUNCHER_VOICE_ROOT, (Join-Path $KeyDir 'voice'), (Join-Path $env:LOCALAPPDATA 'AI-Launcher\voice')) {
        if (-not $root) { continue }
        try {
            $c = [IO.File]::ReadAllText((Join-Path $root 'config.json')) | ConvertFrom-Json; $engine = if ([string]$c.engine -eq 'parakeet') { 'parakeet' } else { 'whisper' }
            $exe = Join-Path $root "bin-$($c.kind)\$engine-server.exe"; $model = Join-Path $root "models\$($c.model)"
            if ((Test-Path -LiteralPath $exe) -and (Test-Path -LiteralPath $model)) { return @{ exe = $exe; model = $model; engine = $engine } }
        } catch { }
    }
}
# Starts the recogniser for as long as Auto is in use. It listens on this computer only, on a free port under a random path, and ends with the launcher.
function Start-Ears {
    $script:earsUsed = Get-Date
    if ($script:ears -and -not $script:ears.proc.HasExited) { return $true }
    $c = Get-EarsConfig; if (-not $c) { return $false }
    $probe = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $probe.Start(); $port = $probe.LocalEndpoint.Port; $probe.Stop(); $path = '/k' + [guid]::NewGuid().ToString('N')
    $psi = New-Object System.Diagnostics.ProcessStartInfo $c.exe, "--host 127.0.0.1 --port $port --request-path $path -m `"$($c.model)`" -t $([Math]::Max(2, [Math]::Min(8, [int]([Environment]::ProcessorCount / 2))))"
    $psi.WorkingDirectory = Split-Path $c.exe; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    try { $p = [System.Diagnostics.Process]::Start($psi) } catch { return $false }
    [Desk]::EndWithMe($p.Handle)
    $script:ears = @{ proc = $p; url = "http://127.0.0.1:$port$path" }; $true
}
function Stop-Ears { if ($script:ears) { try { if (-not $script:ears.proc.HasExited) { $script:ears.proc.Kill() } } catch { }; $script:ears = $null } }
# $wav: what the page recorded, 16 kHz mono, as Base64. The text comes back as a message { heard }.
function Start-Hearing([string]$wav) {
    if (-not (Start-Ears)) { Send-Page @{ type = 'heard'; text = ''; problem = 'Speech is not set up on this computer. Type instead.' }; return }
    Add-Type -AssemblyName System.Net.Http
    if (-not $script:http) { $script:http = New-Object Net.Http.HttpClient; $script:http.Timeout = [TimeSpan]::FromSeconds(60) }
    $script:hearing = @{ bytes = [Convert]::FromBase64String($wav); task = $null; until = (Get-Date).AddSeconds(45) }; $earWatch.Start()
}
$earWatch = New-Object System.Windows.Forms.Timer
$earWatch.Interval = 120
$earWatch.Add_Tick({
    $h = $script:hearing; if (-not $h) { $earWatch.Stop(); return }
    if (-not $h.task) { $h.stage = 'health'; $h.task = $script:http.GetAsync("$($script:ears.url)/health"); return }   # it loads its model for some seconds first
    if (-not $h.task.IsCompleted) { return }
    $ok = -not $h.task.IsFaulted -and -not $h.task.IsCanceled -and [int]$h.task.Result.StatusCode -eq 200
    if ($h.stage -eq 'health' -and $ok) {
        $parts = New-Object Net.Http.MultipartFormDataContent; $b = New-Object Net.Http.ByteArrayContent(, $h.bytes); $b.Headers.ContentType = New-Object Net.Http.Headers.MediaTypeHeaderValue('audio/wav')
        $parts.Add($b, 'file', 'speech.wav'); $parts.Add((New-Object Net.Http.StringContent('auto')), 'language'); $parts.Add((New-Object Net.Http.StringContent('json')), 'response_format')
        $h.stage = 'text'; $h.task = $script:http.PostAsync("$($script:ears.url)/inference", $parts); return
    }
    if ($h.stage -eq 'health' -and (Get-Date) -lt $h.until -and $script:ears -and -not $script:ears.proc.HasExited) { $h.task = $null; return }
    $earWatch.Stop(); $script:hearing = $null; $script:earsUsed = Get-Date; $t = ''
    if ($ok) { try { $t = ([string]([Text.Encoding]::UTF8.GetString($h.task.Result.Content.ReadAsByteArrayAsync().Result) | ConvertFrom-Json).text -replace '\[[^\]]*\]|\((?i:music|silence|applause)\)', ' ' -replace '\s+', ' ').Trim() } catch { $ok = $false } }
    Send-Page @{ type = 'heard'; text = $t; problem = $(if (-not $ok) { 'The recogniser did not answer. Type instead.' } elseif (-not $t) { 'I heard no words.' }) }
})

# ---------- it speaks ----------
$script:speaker = $null; $script:sound = $null; $script:speech = $null
function Start-Speech([string]$text, [string]$lang) {
    Stop-Speech; $text = $text.Trim(); if (-not $text) { return }
    if (-not $lang) { $lang = if ($text -match '(?i)\b(der|die|das|und|ist|nicht|ich|fertig)\b') { 'de' } else { 'en' } }
    try {
        if (-not $script:speaker) {
            Add-Type -AssemblyName System.Runtime.WindowsRuntime
            [void][Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media, ContentType = WindowsRuntime]
            $script:asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1).MakeGenericMethod([Windows.Media.SpeechSynthesis.SpeechSynthesisStream])
            $script:speaker = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
            try { $script:speaker.Options.SpeakingRate = 1.08; $script:speaker.Options.AudioPitch = 0.93 } catch { }
        }
        $all = @([Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices | Where-Object { $_.Language -like "$lang*" } | Sort-Object { $_.Language -ne 'en-GB' }, { [string]$_.Gender -ne 'Male' })
        if ($all.Count) { $script:speaker.Voice = $all[0] }
        $script:speech = $script:asTask.Invoke($null, @($script:speaker.SynthesizeTextToStreamAsync($text))); $speechWatch.Start()
    } catch { $script:speech = $null }
}
function Stop-Speech { if ($script:sound) { try { $script:sound.Stop() } catch { }; $script:sound = $null; if ($glass.Visible) { Send-Page @{ type = 'speaking'; seconds = 0 } } }; $script:speech = $null }
$speechWatch = New-Object System.Windows.Forms.Timer
$speechWatch.Interval = 50
$speechWatch.Add_Tick({
    if (-not $script:speech) { $speechWatch.Stop(); return }
    if (-not $script:speech.IsCompleted) { return }
    $speechWatch.Stop(); $t = $script:speech; $script:speech = $null
    if ($t.IsFaulted -or $quietRun) { return }
    try {
        $m = New-Object IO.MemoryStream; [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($t.Result).CopyTo($m); $m.Position = 0; $b = $m.ToArray()
        $script:sound = New-Object System.Media.SoundPlayer $m; $script:sound.Play()
        if ($glass.Visible) { Send-Page @{ type = 'speaking'; seconds = [Math]::Round(($b.Length - 44) / [BitConverter]::ToInt32($b, 28), 1) } }
    } catch { }
})
# The recogniser takes 700 MB: it goes when nobody has spoken for a while.
function Update-Ears { if ($script:ears -and -not $script:hearing -and ((Get-Date) - $script:earsUsed).TotalMinutes -gt 4) { Stop-Ears } }
