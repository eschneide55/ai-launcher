# The chat mirror (dot-sourced by Sync.ps1): how a chat transcript (*.jsonl) of Claude Code is kept in step between
# this computer's chat folder (~\.claude\projects, the full original) and raw\chats (a compact copy on GitHub).
#   - The copy on GitHub keeps every line of the chat, in the same order, but leaves out what is large and not
#     needed to read or continue it: screenshots and other images, the long middle of long tool outputs, and the
#     duplicate of each tool result that Claude Code keeps for its screen. Claude's own messages stay untouched.
#   - Lines are matched one to one, so a chat can be continued on any computer: new lines made here go to GitHub
#     (compacted), new lines from another computer are added to the local file (as they are on GitHub).
#   - Only complete lines count (a chat being written right now ends in a half line).
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.

Add-Type -AssemblyName System.Web.Extensions
$script:ChatJson = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$script:ChatJson.MaxJsonLength = [int]::MaxValue
$script:ChatJson.RecursionLimit = 1000
$script:ChatLineMin = 8000      # shorter lines are copied as they are
$script:ChatTrimAt = 6000       # a longer text in a tool result keeps its first 3000 and last 1500 characters
$script:Utf8 = New-Object System.Text.UTF8Encoding($false)

function Compress-ChatText([string]$s) {
    if ($s.Length -le $script:ChatTrimAt) { return $s }
    $s.Substring(0, 3000) + "`n[... $($s.Length - 4500) characters left out of the synced copy ...]`n" + $s.Substring($s.Length - 1500)
}

# Content blocks of a message or a tool result. Images and documents become a short note; text is trimmed only
# inside tool results (what the user wrote stays whole).
function Compress-ChatBlocks($blocks, [bool]$inToolResult) {
    if (-not ($blocks -is [object[]])) { return }
    for ($i = 0; $i -lt $blocks.Length; $i++) {
        $b = $blocks[$i]
        if (-not ($b -is [Collections.IDictionary])) { continue }
        $t = [string]$b['type']
        # (Plain .NET objects only: a PowerShell wrapper would make the serializer fail, so ::new() and [string].)
        if ($t -eq 'image' -or $t -eq 'document') {
            $nb = [System.Collections.Generic.Dictionary[string, object]]::new()
            $nb.Add('type', 'text'); $nb.Add('text', [string]"[$t left out of the synced copy]")
            $blocks[$i] = $nb
        }
        elseif ($t -eq 'text' -and $inToolResult -and $b['text'] -is [string]) { $b['text'] = [string](Compress-ChatText $b['text']) }
        elseif ($t -eq 'tool_result') {
            $c = $b['content']
            if ($c -is [string]) { $b['content'] = [string](Compress-ChatText $c) }
            else { Compress-ChatBlocks $c $true }
        }
    }
}

# One line of a transcript, compacted. The same line always gives the same result, and a compacted line stays as
# it is (so lines can be compared across computers). Anything unexpected: the line as it is.
function Compress-ChatLine([string]$line) {
    if ($line.Length -lt $script:ChatLineMin) { return $line }
    try {
        $o = $script:ChatJson.DeserializeObject($line)
        if (-not ($o -is [Collections.IDictionary])) { return $line }
        if ([string]$o['type'] -eq 'assistant') { return $line }   # Claude's messages (and their signatures) stay whole
        if ($o.ContainsKey('toolUseResult')) { [void]$o.Remove('toolUseResult') }
        $m = $o['message']
        if ($m -is [Collections.IDictionary]) { Compress-ChatBlocks $m['content'] $false }
        $script:ChatJson.Serialize($o)
    } catch { $line }
}

# The complete lines of a file from a byte offset (which must be the start of a line): Lines, and End, the offset
# after the last complete line.
function Read-ChatLines([string]$file, [long]$offset) {
    $res = @{ Lines = @(); End = $offset }
    $fs = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
    try {
        $len = $fs.Length - $offset
        if ($len -le 0) { return $res }
        [void]$fs.Seek($offset, 'Begin')
        $buf = New-Object byte[] $len
        $got = 0
        while ($got -lt $len) { $n = $fs.Read($buf, $got, $len - $got); if ($n -le 0) { break }; $got += $n }
    } finally { $fs.Dispose() }
    $last = [Array]::LastIndexOf($buf, [byte]10, $got - 1)
    if ($last -lt 0) { return $res }
    $text = $script:Utf8.GetString($buf, 0, $last)
    $res.Lines = @($text -split "`n")
    $res.End = $offset + $last + 1
    $res
}

function Add-ChatLines([string]$file, [string[]]$lines) {
    if (-not $lines -or -not $lines.Count) { return }
    $parent = Split-Path $file
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    $bytes = $script:Utf8.GetBytes((($lines -join "`n") + "`n"))
    $fs = [IO.File]::Open($file, 'Append', 'Write', 'Read')
    try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
}

function Test-ChatLineStart([string]$file, [long]$offset) {
    if ($offset -eq 0) { return $true }
    $fs = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite')
    try {
        if ($fs.Length -lt $offset) { return $false }
        [void]$fs.Seek($offset - 1, 'Begin')
        $fs.ReadByte() -eq 10
    } finally { $fs.Dispose() }
}

# A local line (original or received) and a line on GitHub are the same line of the chat.
function Test-SameChatLine([string]$localLine, [string]$mirrorLine) {
    ($localLine -ceq $mirrorLine) -or ((Compress-ChatLine $localLine) -ceq $mirrorLine)
}

# Keep one transcript in step. $state is the hashtable Sync.ps1 saves after a successful upload; the entry
# "jl:<id>" = "<local end>|<mirror end>" says where both files were alike after the last sync.
# Returns: none | sent | received | conflict | waiting | toobig.
function Sync-ChatTranscript([string]$local, [string]$mirror, $state, [string]$id, [long]$maxBytes) {
    $key = "jl:$id"
    $hasL = Test-Path -LiteralPath $local -PathType Leaf
    $hasM = Test-Path -LiteralPath $mirror -PathType Leaf
    if ($hasL -and -not $hasM) {
        $r = Read-ChatLines $local 0
        if (-not $r.Lines.Count) { return 'none' }
        Add-ChatLines $mirror @($r.Lines | ForEach-Object { Compress-ChatLine $_ })
        $mlen = (Get-Item -LiteralPath $mirror).Length
        if ($mlen -gt $maxBytes) { Remove-Item -LiteralPath $mirror -Force; return 'toobig' }
        $state[$key] = "$($r.End)|$mlen"
        return 'sent'
    }
    if ($hasM -and -not $hasL) {
        $parent = Split-Path $local
        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        Copy-Item -LiteralPath $mirror -Destination $local -Force
        $len = (Get-Item -LiteralPath $local).Length
        $state[$key] = "$len|$len"
        return 'received'
    }
    if (-not $hasL) { return 'none' }

    # Both exist: the new lines on each side since the last sync.
    $lEnd = -1; $mEnd = -1
    if ($state[$key] -match '^(\d+)\|(\d+)$') { $lEnd = [long]$Matches[1]; $mEnd = [long]$Matches[2] }
    $valid = $lEnd -ge 0 -and (Test-ChatLineStart $local $lEnd) -and (Test-ChatLineStart $mirror $mEnd)
    if ($valid) {
        $rl = Read-ChatLines $local $lEnd; $rm = Read-ChatLines $mirror $mEnd
        $newL = @($rl.Lines); $newM = @($rm.Lines)
    } else {
        # First time for this file on this computer (or a file was replaced): compare line by line.
        $rl = Read-ChatLines $local 0; $rm = Read-ChatLines $mirror 0
        $n = [Math]::Min($rl.Lines.Count, $rm.Lines.Count)
        if ($n -gt 0 -and -not (Test-SameChatLine $rl.Lines[$n - 1] $rm.Lines[$n - 1])) { return 'conflict' }
        $newL = @(if ($rl.Lines.Count -gt $n) { $rl.Lines[$n..($rl.Lines.Count - 1)] })
        $newM = @(if ($rm.Lines.Count -gt $n) { $rm.Lines[$n..($rm.Lines.Count - 1)] })
    }
    # Lines that are on both sides already (an earlier sync that did not reach GitHub) are skipped.
    $same = 0
    while ($same -lt $newL.Count -and $same -lt $newM.Count -and (Test-SameChatLine $newL[$same] $newM[$same])) { $same++ }
    if ($same -lt $newL.Count -and $same -lt $newM.Count) { return 'conflict' }   # continued on two computers at once
    $result = 'none'
    if ($newL.Count -gt $same) {
        $before = (Get-Item -LiteralPath $mirror).Length
        Add-ChatLines $mirror @($newL[$same..($newL.Count - 1)] | ForEach-Object { Compress-ChatLine $_ })
        if ((Get-Item -LiteralPath $mirror).Length -gt $maxBytes) {
            # Too big for GitHub even compact: the copy there stays as it was, the rest stays on this computer.
            $fs = [IO.File]::Open($mirror, 'Open', 'Write', 'Read')
            try { $fs.SetLength($before) } finally { $fs.Dispose() }
            return 'toobig'
        }
        $result = 'sent'
    } elseif ($newM.Count -gt $same) {
        $item = Get-Item -LiteralPath $local
        if ($item.Length -ne $rl.End) {
            # A half line at the end: a session writing right now (wait), or, untouched for half an hour, the cut end
            # of a copy made by the old sync (Claude Code writes whole lines): dropped, the complete lines follow.
            if ($item.LastWriteTimeUtc -gt [DateTime]::UtcNow.AddMinutes(-30)) { return 'waiting' }
            $fs = [IO.File]::Open($local, 'Open', 'Write', 'Read')
            try { $fs.SetLength($rl.End) } finally { $fs.Dispose() }
        }
        Add-ChatLines $local @($newM[$same..($newM.Count - 1)])
        $result = 'received'
    }
    $lAfter = if ($result -eq 'received') { (Get-Item -LiteralPath $local).Length } else { $rl.End }
    $state[$key] = "$lAfter|$((Get-Item -LiteralPath $mirror).Length)"
    $result
}
