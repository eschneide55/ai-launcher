# Helpers for the wiki (see CLAUDE.md at the top of the repo): find chats not yet ingested, and read a chat
# as plain text (the .jsonl files are large and mostly tool output).
#   .\Wiki.ps1 -Pending                 chats in raw\chats that wiki\sources\chats.md does not list yet
#   .\Wiki.ps1 -Read <id or path>       the chat as text: what was asked and what Claude answered
#   .\Wiki.ps1 -Read <id> -Tools        the same, plus one line per tool call
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
param(
    [switch]$Pending,
    [string]$Read,
    [switch]$Tools,
    [int]$MaxChars = 4000   # longest text kept from one message
)
. (Join-Path $PSScriptRoot 'Common.ps1')
[Console]::OutputEncoding = [Text.Encoding]::UTF8

$catalog = Join-Path $RepoRoot 'wiki\sources\chats.md'

# The chats themselves, not the side files of subagents.
function Get-ChatFiles {
    if (-not (Test-Path -LiteralPath $HistoryDir)) { return }
    Get-ChildItem -LiteralPath $HistoryDir -Directory | ForEach-Object {
        Get-ChildItem -LiteralPath $_.FullName -Filter *.jsonl -File
    }
}

function Get-Text($content) {
    if ($content -is [string]) { return $content }
    $parts = foreach ($b in @($content)) {
        if ($b.type -eq 'text') { $b.text }
        elseif ($Tools -and $b.type -eq 'tool_use') {
            $arg = ''
            foreach ($k in @('description', 'command', 'file_path', 'pattern', 'url', 'query', 'prompt')) { if ($b.input.$k) { $arg = [string]$b.input.$k; break } }
            if ($arg.Length -gt 160) { $arg = $arg.Substring(0, 160) + '...' }
            "[tool $($b.name): $arg]"
        }
    }
    ($parts | Where-Object { $_ }) -join "`n"
}

function Test-Noise([string]$text) {
    $t = $text.TrimStart()
    (-not $t) -or $t.StartsWith('<local-command-caveat>') -or $t.StartsWith('<local-command-stdout></local-command-stdout>') -or $t.StartsWith('<system-reminder>')
}

# Each message as @{ when; who; text }.
function Read-Chat([string]$file) {
    foreach ($line in [IO.File]::ReadLines($file)) {
        if ($line -notmatch '^\{"parentUuid"|"type":"(user|assistant)"') { continue }
        try { $e = $line | ConvertFrom-Json } catch { continue }
        if ($e.type -notin @('user', 'assistant') -or $e.isMeta -or $e.isSidechain) { continue }
        $text = Get-Text $e.message.content
        if (Test-Noise $text) { continue }
        $text = $text -replace '<command-message>[^<]*</command-message>\s*', '' -replace '</?command-(name|args)>', ''
        if ($text.Length -gt $MaxChars) { $text = $text.Substring(0, $MaxChars) + " [... $($text.Length - $MaxChars) more characters]" }
        [pscustomobject]@{ when = [string]$e.timestamp; who = $(if ($e.type -eq 'user') { 'User' } else { 'Claude' }); text = $text.Trim() }
    }
}

if ($Pending) {
    $listed = if (Test-Path -LiteralPath $catalog) { [IO.File]::ReadAllText($catalog) } else { '' }
    $rows = foreach ($f in Get-ChatFiles) {
        $id = $f.BaseName
        if ($listed.Contains($id.Substring(0, [Math]::Min(8, $id.Length)))) { continue }
        $msgs = @(Read-Chat $f.FullName)
        $first = $msgs | Where-Object { $_.who -eq 'User' -and $_.text -notmatch '^\s*[<\/]' } | Select-Object -First 1
        $date = if ($msgs) { $msgs[0].when.Substring(0, 10) } else { $f.LastWriteTime.ToString('yyyy-MM-dd') }
        $prompt = if ($first) { ($first.text -replace '\s+', ' ') } else { '(no prompt)' }
        if ($prompt.Length -gt 100) { $prompt = $prompt.Substring(0, 100) + '...' }
        [pscustomobject]@{ Date = $date; Messages = $msgs.Count; Project = $f.Directory.Name; Id = $id.Substring(0, [Math]::Min(8, $id.Length)); KB = [int]($f.Length / 1KB); FirstPrompt = $prompt }
    }
    if ($rows) { $rows | Sort-Object Date | Format-Table -AutoSize -Wrap | Out-String -Width 220 }
    else { 'Every chat in raw\chats is listed in wiki\sources\chats.md.' }
    return
}

if ($Read) {
    $file = if (Test-Path -LiteralPath $Read) { (Get-Item -LiteralPath $Read).FullName }
            else { Get-ChatFiles | Where-Object { $_.BaseName.StartsWith($Read) } | Select-Object -First 1 -ExpandProperty FullName }
    if (-not $file -and $Read -match '^[0-9a-f-]{4,}$') {
        # Not in raw\chats (a project that is not synced, or an old chat kept only in the archive branch 'history'):
        # the original on this computer.
        $file = Get-ChildItem -LiteralPath (Join-Path $ClaudeHome 'projects') -Directory -ErrorAction SilentlyContinue |
            ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Filter "$Read*.jsonl" -File } | Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $file) { Write-Error "No chat '$Read' in $HistoryDir or in this computer's chat folders"; exit 1 }
    "# Chat $([IO.Path]::GetFileNameWithoutExtension($file)) ($(Split-Path (Split-Path $file) -Leaf))"
    foreach ($m in Read-Chat $file) {
        ''
        "## $($m.who) $($m.when -replace 'T(\d\d:\d\d).*', ' $1')"
        $m.text
    }
    return
}

Get-Help $MyInvocation.MyCommand.Path
