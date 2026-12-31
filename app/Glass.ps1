# The glass window of the AI Launcher, first half: compiles the window (GlassWindow.cs) once, opens it and starts its page (ui\), so that
# it is there while the rest of the launcher loads. The second half, what the page gets and asks, is Page.ps1.
# Dot-sourced by Claude-Launcher.ps1. Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.
$GlassHome = Join-Path $env:LOCALAPPDATA 'AI-Launcher'   # this computer only: the compiled window, WebView2's own files
$GlassBin = Join-Path $GlassHome 'bin'

# Compiles C# once and keeps the result (a second the first time, nothing after that). The files are used from there, not from
# the app folder, so that a sync can replace those while the launcher runs.
function Import-Code([string]$name, [string]$code, [string[]]$references) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $id = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($code))).Replace('-', '').Substring(0, 12)
    $dll = Join-Path $GlassBin "$name-$id.dll"
    if (-not (Test-Path -LiteralPath $dll)) {
        [void][IO.Directory]::CreateDirectory($GlassBin)
        Get-ChildItem -LiteralPath $GlassBin -Filter "$name-*.dll" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue   # older ones; one in use stays
        $new = Join-Path $GlassBin "new-$PID-$name.dll"
        Add-Type -TypeDefinition $code -ReferencedAssemblies $references -OutputAssembly $new -OutputType Library -ErrorAction Stop
        try { [IO.File]::Move($new, $dll) } catch { if (-not (Test-Path -LiteralPath $dll)) { throw } }
    }
    [void][Reflection.Assembly]::LoadFrom($dll)
}

function Import-GlassWindow {
    $lib = Join-Path $AppRoot 'lib\webview2'
    $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
    [void][IO.Directory]::CreateDirectory($GlassBin)
    $files = @{ 'Microsoft.Web.WebView2.Core.dll' = "$lib\Microsoft.Web.WebView2.Core.dll"; 'Microsoft.Web.WebView2.WinForms.dll' = "$lib\Microsoft.Web.WebView2.WinForms.dll"; 'WebView2Loader.dll' = "$lib\$arch\WebView2Loader.dll" }
    foreach ($f in $files.Keys) {
        $to = Join-Path $GlassBin $f
        if (-not (Test-Path -LiteralPath $to) -or (Get-Item -LiteralPath $to).Length -ne (Get-Item -LiteralPath $files[$f]).Length) { Copy-Item -LiteralPath $files[$f] -Destination $to -Force -ErrorAction Stop }
    }
    $core = Join-Path $GlassBin 'Microsoft.Web.WebView2.Core.dll'; $winForms = Join-Path $GlassBin 'Microsoft.Web.WebView2.WinForms.dll'
    [void][Reflection.Assembly]::LoadFrom($core); [void][Reflection.Assembly]::LoadFrom($winForms)
    Import-Code 'GlassWindow' ([IO.File]::ReadAllText((Join-Path $AppRoot 'GlassWindow.cs'))) @('System.dll', 'System.Core.dll', 'System.Drawing.dll', 'System.Windows.Forms.dll', $core, $winForms)
    [GlassWindow]::Prepare((Join-Path $GlassBin 'WebView2Loader.dll'))
}

function Open-GlassWindow([bool]$visible, [string]$query = '') {
    $icon = New-Object System.Drawing.Icon((Join-Path $AppRoot $AppIcon))
    $w = New-Object GlassWindow((Join-Path $AppRoot 'ui'), (Join-Path $GlassHome $(if ($quietRun) { 'webview-test' } else { 'webview' })), $AppName, $icon)
    $w.SetLook($settings.clear -ne 'off')
    $w.Place(980, 640)
    if ($quietRun) { $w.Quiet = $true; $w.ShowInTaskbar = $false; $w.Location = New-Object System.Drawing.Point(-4000, -4000); $w.ToTray = $false }
    if ($visible) { $w.Show() }
    $w.Begin($query)
    [System.Windows.Forms.Application]::DoEvents()
    $w
}
