# What the launcher's tabs Knowledge and Skills show. Knowledge: every page the AIs have written down and the links between them (brain graph).
# Skills: pages of know-how for one kind of work, which an AI is told of at the start of a chat and reads when the work calls for it
#. The library is app\skills, checked by hand; a new one needs the same check (app\README.md).
# Dot-sourced by Page.ps1. Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.

# ---------- knowledge ----------
function Get-ObsidianExe { foreach ($p in (Join-Path $env:LOCALAPPDATA 'Programs\Obsidian\Obsidian.exe'), (Join-Path $env:LOCALAPPDATA 'Obsidian\Obsidian.exe'), (Join-Path $env:ProgramFiles 'Obsidian\Obsidian.exe')) { if (Test-Path -LiteralPath $p) { return $p } } }
function Start-Graph {
    if (-not (Test-Brain)) { Send-Page @{ type = 'graph'; problem = 'This needs Node on this computer: Settings, Set up this computer.' }; return }
    $script:graphLine = ''
    Start-Helper 'graph' $NodeExe @($BrainFile, 'graph') '' { param($l) $script:graphLine = $l } {
        param($ok)
        if ($ok -and $script:graphLine -like '{*}') { $glass.Post($script:graphLine.Substring(0, $script:graphLine.Length - 1) + ',"obsidian":' + $(if (Get-ObsidianExe) { 'true' } else { 'false' }) + '}') }
        else { Send-Page @{ type = 'graph'; problem = 'The notes could not be read.' } }
    }
}
function Find-InGraph([string]$q) { $q = ($q -replace '^-+', '').Trim(); if ($q -and (Test-Brain)) { Start-Helper 'webfind' $NodeExe @($BrainFile, 'webfind', $q) '' { param($l) $glass.Post($l) } $null } }
# A page of the web by its path in the repo: only notes, and only from where notes are.
function Get-NoteFile([string]$id) {
    if ($id -notmatch '^(wiki|raw/sources|HQ/wiki|HQ/ventures)/.+\.md$') { return }
    $f = [IO.Path]::GetFullPath((Join-Path $RepoRoot $id.Replace('/', '\'))); $top = Join-Path $RepoRoot ($Matches[1].Replace('/', '\'))
    if ((Test-InsidePath $f $top) -and (Test-Path -LiteralPath $f)) { $f }
}
function Send-NoteText([string]$id) { $f = Get-NoteFile $id; if ($f) { Send-Page @{ type = 'note'; id = $id; text = [IO.File]::ReadAllText($f) } } }
function Open-InObsidian([string]$id) { $f = Get-NoteFile $id; if ($f -and (Get-ObsidianExe)) { Start-Process ('obsidian://open?path=' + [Uri]::EscapeDataString($f)) } }

# ---------- skills ----------
$script:skillList = $null
function Get-SkillFolders {
    foreach ($d in @(Get-ChildItem -LiteralPath $SkillsDir -Directory -ErrorAction SilentlyContinue)) { @{ kind = 'library'; id = $d.Name; file = (Join-Path $d.FullName 'SKILL.md') } }
    $mine = Join-Path $ClaudeHome 'skills'; $seen = @{}
    foreach ($d in @(Get-ChildItem -LiteralPath $mine -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'synced' }) + @(Get-ChildItem -LiteralPath (Join-Path $mine 'synced') -Directory -ErrorAction SilentlyContinue | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory -ErrorAction SilentlyContinue })) {
        if ($seen[$d.Name]) { continue }; $seen[$d.Name] = $true; @{ kind = 'claude'; id = "claude/$($d.Name)"; file = (Join-Path $d.FullName 'SKILL.md') }
    }
    foreach ($d in @(Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'HQ\.claude\skills') -Directory -ErrorAction SilentlyContinue)) { @{ kind = 'company'; id = "company/$($d.Name)"; file = (Join-Path $d.FullName 'SKILL.md') } }
}
function Get-Skills([switch]$Again) {
    if ($script:skillList -and -not $Again) { return $script:skillList }
    $script:skillList = @(foreach ($s in Get-SkillFolders) {
        if (-not (Test-Path -LiteralPath $s.file)) { continue }
        $t = [IO.File]::ReadAllText($s.file); $h = Get-SkillHead $t; $about = $h.description; if ($about.Length -gt 240) { $about = $about.Substring(0, 240) -replace '\s+\S*$', ''; $about += '...' }
        @{ id = $s.id; kind = $s.kind; file = $s.file; name = $(if ($h.title) { $h.title } elseif ($h.name) { $h.name } else { Split-Path (Split-Path $s.file) -Leaf }); about = $about; from = $h.from; licence = $h.licence; checked = $h.checked; words = [regex]::Matches($t, '\S+').Count }
    })
    $script:skillList
}
function Get-ProjectSkills($node) { $p = Get-Project $node; if ($p) { @($p.skills | Where-Object { $_ -and (Test-Path -LiteralPath (Join-Path $SkillsDir "$_\SKILL.md")) }) } }
function Send-Skills {
    $on = @{}; foreach ($n in Get-AllProjectNodes) { $s = @(Get-ProjectSkills $n); if ($s.Count) { $on[[string]$n.Tag.path] = $s } }
    Send-Page @{ type = 'skills'; on = $on; list = @(Get-Skills | ForEach-Object { $s = @{} + $_; $s.Remove('file'); $s }) }
}
function Send-SkillText([string]$id) { $s = Get-Skills | Where-Object { $_.id -eq $id } | Select-Object -First 1; if ($s) { Send-Page @{ type = 'skill'; id = $id; text = ([IO.File]::ReadAllText($s.file) -replace '(?s)\A---\r?\n.*?\r?\n---\r?\n', '') } } }
function Open-SkillFile([string]$id) { $s = Get-Skills | Where-Object { $_.id -eq $id } | Select-Object -First 1; if ($s) { Edit-File $s.file '' } }
# Every new chat of this project gets it (projects.json, so on every computer).
function Set-ProjectSkill([string]$path, [string]$id, [bool]$on) {
    $n = Get-AllProjectNodes | Where-Object { $_.Tag.path -eq $path } | Select-Object -First 1; if (-not $n -or $id -notmatch '^[a-z0-9-]+$' -or -not (Test-Path -LiteralPath (Join-Path $SkillsDir "$id\SKILL.md"))) { return }
    $now = @(Get-ProjectSkills $n | Where-Object { $_ -ne $id }); if ($on) { $now += $id }
    if ($now.Count) { $n.Tag['skills'] = $now } else { $n.Tag.Remove('skills') }
    Save-Config; Send-Skills
}
