# The plan of a session ran out: finds the account it goes on with and tells the tab (Session.ps1), which does the change. Only the account
# changes, never the AI or the model. Does nothing when no other account has room: Claude Code then waits by itself.
#   as a hook       Claude Code calls it when a turn ended with an error (StopFailure; Session.ps1 gives the hook to its session). What happened
#                   comes as JSON on the input.
#   -Codex <pid>    Codex has no such hook: this looks at the file of the chat in that tab, until the plan is full and another one has room.
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
param([int]$Codex = 0, [int]$Every = 8000)
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Accounts.ps1')
$settings = Read-LocalSettings

# Asks all accounts first how full they are: the last reading can be old.
function Find-Room([string]$ai, [int]$from, [string]$model) {
    if (-not $env:AI_LAUNCHER_NO_READ) { $p = Start-AccountRead; if ($p) { [void]$p.WaitForExit(45000) } }   # (set by tests)
    Get-NextAccount $ai $from $model
}
function Write-Move([int]$tab, $move) {
    $f = Join-Path $KeyDir "moves\$tab.json"; [void][IO.Directory]::CreateDirectory((Split-Path $f))
    [IO.File]::WriteAllText("$f.new", (ConvertTo-Json -InputObject $move)); Move-Item -LiteralPath "$f.new" -Destination $f -Force
}

if ($Codex) {
    $r = Read-Records $RunningDir | Where-Object { [int]$_.pid -eq $Codex } | Select-Object -First 1
    if (-not $r) { return }
    $from = [int]$env:AI_LAUNCHER_ACCOUNT; $seen = ''
    while ($true) {
        Start-Sleep -Milliseconds $Every
        try {
            $f = Find-CodexFile $r; if (-not $f) { continue }
            $stamp = "$((Get-Item -LiteralPath $f).Length)"; if ($stamp -eq $seen) { continue }
            $seen = $stamp; $t = Read-Piece $f 500000
            $turns = [regex]::Matches($t, '"payload":\{"type":"(task_started|task_complete|turn_aborted)"'); if (-not $turns.Count -or $turns[$turns.Count - 1].Groups[1].Value -eq 'task_started') { continue }
            $full = $false; $lines = [regex]::Matches($t, '"rate_limits":(\{[^\n]*?\})\}+\r?\n')
            if ($lines.Count) { foreach ($m in [regex]::Matches($lines[$lines.Count - 1].Value, '"used_percent":([\d.]+),"window_minutes":\d+,"resets_at":(\d+)')) { if ([double]::Parse($m.Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture) -ge 100 -and [long]$m.Groups[2].Value -gt (Get-UnixTime)) { $full = $true } } }
            if (-not $full -and $t.Substring([Math]::Max(0, $t.Length - 4000)) -notmatch "hit your usage limit") { continue }
            $model = ''; $effort = ''; foreach ($p in $t, (Read-Piece $f 200000 -Start)) { $m = [regex]::Matches($p, '"type":"turn_context"[^\n]*?"model":"([^"]+)"[^\n]*'); if ($m.Count) { $model = $m[$m.Count - 1].Groups[1].Value; if ($m[$m.Count - 1].Value -match '"effort":"(\w+)"') { $effort = $Matches[1] }; break } }
            $to = Find-Room 'codex' $from $model
            if ($to) { Write-Move $Codex @{ to = $to; from = $from; session = (Get-CodexState $r).id; model = $model; effort = $effort }; return }
        } catch { }
    }
}

$tab = [int]$env:AI_LAUNCHER_SESSION; $from = [int]$env:AI_LAUNCHER_ACCOUNT
if (-not $tab -or -not $from) { return }
$in = (New-Object IO.StreamReader([Console]::OpenStandardInput(), [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json
# "You've hit your 5-hour limit", "... weekly limit", "... Opus limit": the plan. A short "too many requests" passes by itself.
if ([string]$in.error -ne 'billing_error' -and [string]$in.last_assistant_message -notmatch '(?i)hit your .{1,24}limit') { return }
$to = Find-Room 'claude' $from ([string]$in.model)
if ($to -and [string]$in.session_id -match '^[\w-]{8,80}$') { Write-Move $tab @{ to = $to; from = $from; session = [string]$in.session_id; model = [string]$in.model; effort = [string]$in.effort.level; mode = [string]$in.permission_mode } }
