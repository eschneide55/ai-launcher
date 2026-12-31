# Dark theme for the Claude Projects window and its dialogs (dot-sourced by Claude-Launcher.ps1).
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without BOM.

function ConvertTo-Color([string]$hex) { [System.Drawing.ColorTranslator]::FromHtml($hex) }

$Theme = @{
    Back      = ConvertTo-Color '#1B1B1F'   # window
    Card      = ConvertTo-Color '#25252B'   # tree, info card
    Raised    = ConvertTo-Color '#2E2E35'   # buttons, inputs
    Hover     = ConvertTo-Color '#3A3A43'
    Line      = ConvertTo-Color '#3A3A42'   # borders
    Text      = ConvertTo-Color '#ECEAE6'
    Muted     = ConvertTo-Color '#9C9A95'
    Faint     = ConvertTo-Color '#66656A'
    Accent    = ConvertTo-Color '#D97757'   # Claude's terracotta
    AccentHot = ConvertTo-Color '#E68C6E'
    AccentDim = ConvertTo-Color '#3B2A25'   # selected row
    Good      = ConvertTo-Color '#7CC48F'
    Bad       = ConvertTo-Color '#EF6F64'
}
# One colour per category, used for the dots in front of its projects.
$CategoryColors = @('#D97757', '#6FA8DC', '#8FC27F', '#C79BE0', '#E3B65A', '#5FBDB4') | ForEach-Object { ConvertTo-Color $_ }

# Segoe UI Variable on Windows 11, Segoe UI before.
$fontFamilies = @([System.Drawing.FontFamily]::Families | ForEach-Object { $_.Name })
function New-UiFont([single]$size, [string]$weight = 'Regular') {
    $family = if ($weight -eq 'Semibold') {
        if ($fontFamilies -contains 'Segoe UI Variable Display Semib') { 'Segoe UI Variable Display Semib' } else { 'Segoe UI Semibold' }
    } elseif ($fontFamilies -contains 'Segoe UI Variable Text') { 'Segoe UI Variable Text' } else { 'Segoe UI' }
    New-Object System.Drawing.Font($family, $size)
}

if (-not ('CpNative' -as [type])) {
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class CpNative {
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr hwnd, string app, string idList);
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr hwnd, int msg, IntPtr w, IntPtr l);
    // Dark title bar (Windows 10 2004+), and on Windows 11 the caption in the window's own colour.
    public static void DarkTitle(IntPtr hwnd, Color caption) {
        int on = 1;
        DwmSetWindowAttribute(hwnd, 20, ref on, 4);
        int rgb = caption.R | (caption.G << 8) | (caption.B << 16);
        DwmSetWindowAttribute(hwnd, 35, ref rgb, 4);
    }
    // Dark scroll bars for lists and trees.
    public static void DarkScrollbars(IntPtr hwnd) { SetWindowTheme(hwnd, "DarkMode_Explorer", null); }
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
    // The window as the screen shows it. Control.DrawToBitmap stacks overlapping controls the other way round, so it hid a
    // label that covered the buttons under it (2026-12-30). 2 = PW_RENDERFULLCONTENT.
    public static bool Picture(IntPtr hwnd, Graphics g) {
        IntPtr hdc = g.GetHdc();
        try { return PrintWindow(hwnd, hdc, 2); } finally { g.ReleaseHdc(hdc); }
    }
    // TVS_EX_DOUBLEBUFFER: no flicker while the owner-drawn tree repaints.
    public static void TreeDoubleBuffer(IntPtr hwnd) { SendMessage(hwnd, 0x112C, (IntPtr)4, (IntPtr)4); }
}

public class CpColorTable : ProfessionalColorTable {
    Color back, hover, line;
    public CpColorTable(Color back, Color hover, Color line) { this.back = back; this.hover = hover; this.line = line; UseSystemColors = false; }
    public override Color MenuStripGradientBegin { get { return back; } }
    public override Color MenuStripGradientEnd { get { return back; } }
    public override Color ToolStripDropDownBackground { get { return back; } }
    public override Color ImageMarginGradientBegin { get { return back; } }
    public override Color ImageMarginGradientMiddle { get { return back; } }
    public override Color ImageMarginGradientEnd { get { return back; } }
    public override Color MenuItemSelected { get { return hover; } }
    public override Color MenuItemSelectedGradientBegin { get { return hover; } }
    public override Color MenuItemSelectedGradientEnd { get { return hover; } }
    public override Color MenuItemPressedGradientBegin { get { return hover; } }
    public override Color MenuItemPressedGradientMiddle { get { return hover; } }
    public override Color MenuItemPressedGradientEnd { get { return hover; } }
    public override Color MenuItemBorder { get { return hover; } }
    public override Color MenuBorder { get { return line; } }
    public override Color SeparatorDark { get { return line; } }
    public override Color SeparatorLight { get { return back; } }
    public override Color CheckBackground { get { return hover; } }
    public override Color CheckSelectedBackground { get { return hover; } }
    public override Color CheckPressedBackground { get { return hover; } }
}

public class CpRenderer : ToolStripProfessionalRenderer {
    Color text, faint, accent;
    public CpRenderer(CpColorTable table, Color text, Color faint, Color accent) : base(table) {
        this.text = text; this.faint = faint; this.accent = accent; RoundedEdges = false;
    }
    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) {
        e.TextColor = e.Item.Enabled ? text : faint;
        base.OnRenderItemText(e);
    }
    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e) {
        e.ArrowColor = text;
        base.OnRenderArrow(e);
    }
    protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e) {
        Rectangle r = e.ImageRectangle;
        e.Graphics.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        using (Pen p = new Pen(accent, 2f)) {
            e.Graphics.DrawLines(p, new PointF[] {
                new PointF(r.Left + r.Width * 0.2f, r.Top + r.Height * 0.55f),
                new PointF(r.Left + r.Width * 0.42f, r.Top + r.Height * 0.75f),
                new PointF(r.Left + r.Width * 0.8f, r.Top + r.Height * 0.3f) });
        }
    }
}
'@
}

$MenuRenderer = New-Object CpRenderer((New-Object CpColorTable($Theme.Card, $Theme.Hover, $Theme.Line)), $Theme.Text, $Theme.Faint, $Theme.Accent)

function New-RoundedPath([System.Drawing.RectangleF]$r, [single]$radius) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $radius * 2
    $p.AddArc($r.X, $r.Y, $d, $d, 180, 90)
    $p.AddArc($r.Right - $d, $r.Y, $d, $d, 270, 90)
    $p.AddArc($r.Right - $d, $r.Bottom - $d, $d, $d, 0, 90)
    $p.AddArc($r.X, $r.Bottom - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    $p
}

function Fill-Rounded($g, $color, [System.Drawing.RectangleF]$r, [single]$radius, $border = $null) {
    $path = New-RoundedPath $r $radius
    $brush = New-Object System.Drawing.SolidBrush($color)
    $g.FillPath($brush, $path)
    if ($border) { $pen = New-Object System.Drawing.Pen($border); $g.DrawPath($pen, $path); $pen.Dispose() }
    $brush.Dispose(); $path.Dispose()
}

# ---------- buttons: rounded, flat, painted here ----------
$script:buttonState = @{}   # button -> 'hot' / 'down'

function Set-ButtonStyle($b, [string]$kind = 'normal') {   # kind: normal, primary, ghost; segment and segment-on: the parts of a switch with several positions
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.UseVisualStyleBackColor = $false
    $b.Cursor = 'Hand'
    $b.AccessibleDescription = $kind
    $b.Add_MouseEnter({ $script:buttonState[$this] = 'hot'; $this.Invalidate() })
    $b.Add_MouseLeave({ $script:buttonState.Remove($this); $this.Invalidate() })
    $b.Add_MouseDown({ $script:buttonState[$this] = 'down'; $this.Invalidate() })
    $b.Add_MouseUp({ $script:buttonState[$this] = 'hot'; $this.Invalidate() })
    $b.Add_EnabledChanged({ $this.Invalidate() })
    $b.Add_Paint({ param($s, $e) Draw-Button $s $e })
}

function Draw-Button($b, $e) {
    $g = $e.Graphics
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear($b.Parent.BackColor)
    $state = $script:buttonState[$b]
    $kind = $b.AccessibleDescription
    $fore = $Theme.Text; $border = $null
    if (-not $b.Enabled) { $fill = if ($kind -eq 'ghost') { $b.Parent.BackColor } else { $Theme.Raised }; $fore = $Theme.Faint }
    elseif ($kind -eq 'primary') {
        $fill = if ($state) { $Theme.AccentHot } else { $Theme.Accent }
        $fore = [System.Drawing.Color]::White
    } elseif ($kind -eq 'segment-on') {
        $fill = $Theme.Accent; $fore = [System.Drawing.Color]::White
    } elseif ($kind -eq 'segment') {
        $fill = if ($state) { $Theme.Hover } else { $b.Parent.BackColor }
        if (-not $state) { $fore = $Theme.Muted }
    } elseif ($kind -eq 'ghost') {
        $fill = if ($state) { $Theme.Hover } else { $b.Parent.BackColor }
        $border = $Theme.Line
    } else {
        $fill = if ($state -eq 'down') { $Theme.Line } elseif ($state) { $Theme.Hover } else { $Theme.Raised }
    }
    $r = New-Object System.Drawing.RectangleF(0.5, 0.5, ($b.Width - 1.5), ($b.Height - 1.5))
    Fill-Rounded $g $fill $r 7 $border
    $flags = [System.Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, SingleLine, EndEllipsis'
    [System.Windows.Forms.TextRenderer]::DrawText($g, $b.Text, $b.Font, $b.ClientRectangle, $fore, $flags)
}

# ---------- on/off switches: what a CheckBox looks like here ----------
# (Windows paints the text of a disabled one embossed, which is unreadable on a dark window.)
function Set-SwitchStyle($c) {
    $c.Cursor = 'Hand'; $c.AccessibleDescription = 'switch'
    $c.Add_Paint({ param($s, $e) Draw-Switch $s $e })
}

function Draw-Switch($c, $e) {
    $g = $e.Graphics
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear($c.Parent.BackColor)
    $y = [Math]::Floor(($c.Height - 18) / 2)
    $track = New-Object System.Drawing.RectangleF(1.5, ($y + 0.5), 32, 17)
    if ($c.Checked) { Fill-Rounded $g $(if ($c.Enabled) { $Theme.Accent } else { $Theme.AccentDim }) $track 8.5 $(if ($c.Enabled) { $null } else { $Theme.Line }) }
    else { Fill-Rounded $g $Theme.Raised $track 8.5 $(if ($c.Enabled) { $Theme.Faint } else { $Theme.Line }) }
    $color = if (-not $c.Enabled) { $Theme.Faint } elseif ($c.Checked) { [System.Drawing.Color]::White } else { $Theme.Muted }
    $knob = New-Object System.Drawing.SolidBrush($color)
    $g.FillEllipse($knob, $(if ($c.Checked) { 19 } else { 4 }), ($y + 3), 12, 12); $knob.Dispose()
    $rect = New-Object System.Drawing.Rectangle(41, 0, ($c.Width - 41), $c.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($g, $c.Text, $c.Font, $rect, $(if ($c.Enabled) { $Theme.Text } else { $Theme.Muted }), [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, SingleLine, EndEllipsis, NoPrefix')
}

# ---------- any form and what is on it ----------
function Set-Theme($control) {
    switch ($control.GetType().Name) {
        'Form' { $control.BackColor = $Theme.Back; $control.ForeColor = $Theme.Text }
        'Label' { if ($control.ForeColor -eq [System.Drawing.SystemColors]::ControlText) { $control.ForeColor = $Theme.Text } }
        'TextBox' { $control.BackColor = $Theme.Raised; $control.ForeColor = $Theme.Text; $control.BorderStyle = 'FixedSingle' }
        'ListBox' { $control.BackColor = $Theme.Card; $control.ForeColor = $Theme.Text; $control.BorderStyle = 'None' }
        'ComboBox' { $control.BackColor = $Theme.Raised; $control.ForeColor = $Theme.Text; $control.FlatStyle = 'Flat' }
        'CheckBox' { $control.ForeColor = $Theme.Text; if (-not $control.AccessibleDescription) { Set-SwitchStyle $control } }
        'Button' {
            if (-not $control.AccessibleDescription) {
                $form0 = $control.FindForm()
                Set-ButtonStyle $control $(if ($form0 -and $form0.AcceptButton -eq $control) { 'primary' } else { 'normal' })
            }
        }
    }
    foreach ($c in $control.Controls) { Set-Theme $c }
}

# Dark title bar and scroll bars. Call it from the window's Load event, when the handles exist.
function Complete-DarkWindow($f) {
    [CpNative]::DarkTitle($f.Handle, $Theme.Back)
    $stack = New-Object System.Collections.Stack
    foreach ($c in $f.Controls) { $stack.Push($c) }
    while ($stack.Count) {
        $c = $stack.Pop()
        if ($c -is [System.Windows.Forms.ListBox] -or $c -is [System.Windows.Forms.TreeView]) { [CpNative]::DarkScrollbars($c.Handle) }
        if ($c -is [System.Windows.Forms.TreeView]) { [CpNative]::TreeDoubleBuffer($c.Handle) }
        foreach ($k in $c.Controls) { $stack.Push($k) }
    }
}
