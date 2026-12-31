# The background sync: the scheduled task "Claude Projects Sync" (Common.ps1, Update-SyncTask)
# runs this while the user is logged in: at logon, every 5 minutes, when the screen is locked (leaving: send) and when
# it is unlocked (coming back: get the latest). So GitHub is current also while the launcher and the office are closed,
# and the other computer finds the work there.
# It runs Sync.ps1 exactly as the launcher does, keeps the result in sync-task.json (this computer only; the launcher
# shows it under "Last sync details") and tells the user once, with a Windows notification, when a sync has a problem
# that does not go away by itself (a conflict, a repo in an unfinished state). Being offline or PAUSED is not one.
#   .\Sync-Task.ps1             one background sync
#   .\Sync-Task.ps1 -NoNotice   the same without a notification (tests)
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
param([switch]$NoNotice)
. (Join-Path $PSScriptRoot 'Common.ps1')

$started = Get-Date
$run = [guid]::NewGuid().ToString('N')
$resultFile = Join-Path ([IO.Path]::GetTempPath()) "claude-projects-sync-task-$run.json"
$code = -1
$problems = @()
$notes = @()
try {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $AppRoot 'Sync.ps1') -Quiet -ResultFile $resultFile -RunId $run | Out-Null
    $code = $LASTEXITCODE
} catch { $problems += "The sync could not start: $($_.Exception.Message)" }
$verdict = Get-SyncVerdict $resultFile $code $run $RepoRoot $started
try {
    $r = Get-Content -LiteralPath $resultFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $problems += @($r.problems | Where-Object { $_ } | ForEach-Object { [string]$_ })
    $notes = @($r.notes | Where-Object { $_ } | ForEach-Object { [string]$_ })
} catch { }
Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue
if ($verdict -and -not $problems.Count) { $problems += "The sync did not succeed: $verdict" }

# What kind of result: ok, paused (HQ\PAUSED: the sync does nothing on purpose), offline (the next run sends it), or a
# problem that waits for the user.
$state = Get-SyncTaskState $problems
$before = Read-SyncTaskStatus
$key = if ($state -eq 'problem') { Get-ContentId ($problems -join "`n") } else { '' }
$noticed = if ($before) { [string]$before.noticed } else { '' }
if ($state -eq 'ok') { $noticed = '' }                    # a problem that comes back after a good sync is news again
elseif ($state -eq 'problem' -and $key -ne $noticed) {
    $first = $problems[0]
    if ($first.Length -gt 180) { $first = $first.Substring(0, 180) + '...' }
    $more = if ($problems.Count -gt 1) { " (and $($problems.Count - 1) more)" } else { '' }
    if (-not $NoNotice) { [void](Show-AppNotice "$AppName`: the sync needs you" "$first$more`nDetails: open $AppName, Settings, Last sync details.") }
    $noticed = $key
}
$lastOk = if ($state -eq 'ok') { $started.ToString('o') } elseif ($before) { [string]$before.lastOk } else { '' }
$status = [ordered]@{
    state = $state
    time = $started.ToString('o')
    seconds = [int]((Get-Date) - $started).TotalSeconds
    lastOk = $lastOk
    problems = @($problems)
    notes = @($notes)
    noticed = $noticed
    pc = $env:COMPUTERNAME
}
try { [IO.File]::WriteAllText($SyncTaskFile, (ConvertTo-Json -InputObject $status -Depth 3)) } catch { }
try { [void](Update-ShortcutIcons) } catch { }              # a new logo reaches the shortcuts of every computer (2026-12-29)
# The memory (2026-12-27): the index follows what the sync brought, and once a week the safe part of the clean-up runs
# (brain.mjs, tidy --fix: old log entries to the archive, AGENTS.md in step, the index packed). The next sync sends it.
if (Test-Brain) {
    try {
        [void](Invoke-Brain @('index'))
        $mark = Join-Path $RepoRoot '.brain\tidied'
        if (-not (Test-Path -LiteralPath $mark) -or (Get-Item -LiteralPath $mark).LastWriteTime -lt (Get-Date).AddDays(-7)) {
            if ((Invoke-Brain @('tidy', '--fix')).Code -eq 0) { [IO.File]::WriteAllText($mark, (Get-Date).ToString('o')) }
        }
    } catch { }
}
# Claude Code and Codex stay current on every computer with the app (HQ\scripts\Update-Tools.ps1: each step once a day,
# nothing when HQ is paused). After the sync and its result, and inside this task: what it starts apart would be ended
# with the task (30 minutes at most, a second start is ignored meanwhile).
$tools = Join-Path $RepoRoot 'HQ\scripts\Update-Tools.ps1'
if ($state -in 'ok', 'problem' -and -not $NoNotice -and (Test-Path -LiteralPath $tools)) {
    try { & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $tools | Out-Null } catch { }
}
exit [int]($state -eq 'problem')
