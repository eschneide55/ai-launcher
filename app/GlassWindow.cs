// The window of the AI Launcher: no title bar, the page (ui\index.html) fills it, WebView2 shows it. Compiled by Glass.ps1 (C# 5).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

public class PageEventArgs : EventArgs { public string Json; public string[] Files; }   // Files: dropped on the page, with their full paths

// What the launcher asks Windows about other windows: which one is looked at, is anybody there, where are the terminals.
public static class Desk {
    [StructLayout(LayoutKind.Sequential)] struct LAST { public int Size; public uint Time; }
    delegate bool Each(IntPtr h, IntPtr p);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LAST l);
    [DllImport("user32.dll")] static extern bool EnumWindows(Each e, IntPtr p);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int how);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    static string Text(IntPtr h, bool kind) { System.Text.StringBuilder s = new System.Text.StringBuilder(512); if (kind) GetClassName(h, s, 512); else GetWindowText(h, s, 512); return s.ToString(); }
    public static string LookedAt() { return Text(GetForegroundWindow(), false); }
    public static int IdleSeconds() { LAST l = new LAST(); l.Size = 8; return GetLastInputInfo(ref l) ? (int)(unchecked((uint)Environment.TickCount - l.Time) / 1000) : 0; }
    public static IntPtr[] Terminals() {                          // Windows Terminal's windows, the front one first
        List<IntPtr> all = new List<IntPtr>(); EnumWindows(delegate(IntPtr h, IntPtr p) { if (Text(h, true) == "CASCADIA_HOSTING_WINDOW_CLASS") all.Add(h); return true; }, IntPtr.Zero); return all.ToArray();
    }
    // A program that has to end when the launcher ends, also when that is cut off: Windows closes the job with its last handle.
    [StructLayout(LayoutKind.Sequential)] struct LIMITS { public long T1, T2; public uint Flags; public UIntPtr Min, Max; public uint Active; public UIntPtr Affinity; public uint Priority, Schedule; public ulong I1, I2, I3, I4, I5, I6; public UIntPtr M1, M2, M3, M4; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr a, string name);
    [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr j, int kind, ref LIMITS l, int size);
    [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr j, IntPtr p);
    static IntPtr job;
    public static bool EndWithMe(IntPtr process) {
        if (job == IntPtr.Zero) { job = CreateJobObject(IntPtr.Zero, null); LIMITS l = new LIMITS(); l.Flags = 0x2000; SetInformationJobObject(job, 9, ref l, Marshal.SizeOf(typeof(LIMITS))); }
        return AssignProcessToJobObject(job, process);
    }
    public static void BringUp(IntPtr h) { if (IsIconic(h)) ShowWindow(h, 9); SetForegroundWindow(h); }
}

public class GlassWindow : Form {
    [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
    [DllImport("user32.dll")] static extern int GetDpiForWindow(IntPtr h);
    [DllImport("user32.dll")] static extern int GetSystemMetricsForDpi(int i, uint dpi);
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mod, uint key);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h, int id);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int pid);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint flags);
    [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll")] static extern bool WaitMessage();
    [DllImport("user32.dll")] static extern bool ReleaseCapture();
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, int m, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] struct BLUR { public int Flags; [MarshalAs(UnmanagedType.Bool)] public bool On; public IntPtr Region; [MarshalAs(UnmanagedType.Bool)] public bool Max; }
    [DllImport("dwmapi.dll")] static extern int DwmEnableBlurBehindWindow(IntPtr h, ref BLUR b);
    [DllImport("gdi32.dll")] static extern IntPtr CreateRectRgn(int l, int t, int r, int b);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int size);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SetCurrentProcessExplicitAppUserModelID(string id);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr LoadLibrary(string f);
    [StructLayout(LayoutKind.Sequential)] struct BAR { public int Size; public IntPtr Window; public int Message, Edge; public RECT Screen; public IntPtr More; }
    [DllImport("shell32.dll")] static extern IntPtr SHAppBarMessage(int m, ref BAR b);

    public WebView2 Web;
    public NotifyIcon Tray;
    public bool Ready;                       // the page has loaded and asked for its data
    public bool ToTray = true;               // closing hides the window
    public bool Quiet;                       // tests: never takes the keyboard
    public string Look = "square";            // "clear": the desktop shows through the slab; "solid": only around its round corners; "square": not at all (Windows cannot)
    public string Failed;                    // why the page could not be shown
    public event EventHandler<PageEventArgs> Page;   // a message of the page
    public event EventHandler Shown2;        // brought up again: by the hotkey, the tray or a second start
    public event EventHandler Hidden2;
    public event EventHandler BrokeDown;
    readonly string uiDir, dataDir;
    EventWaitHandle signal; RegisteredWaitHandle waiting;
    string answer; bool asking, quitting, see;
    public event EventHandler Hotkey2;       // the second hotkey

    // Called once, before any window exists: sharp text at every scaling, and an own place in the task bar.
    public static void Prepare(string loader) {
        try { SetProcessDpiAwarenessContext((IntPtr)(-4)); } catch { }
        try { SetCurrentProcessExplicitAppUserModelID("AILauncher.Window"); } catch { }
        LoadLibrary(loader);
    }
    // The first launcher of this user gets true. A later one brings that one to the front, gets false and ends.
    public static Mutex Only(string name) {
        bool first; Mutex m = new Mutex(true, "Local\\" + name, out first);
        if (first) return m;
        m.Dispose();
        try { AllowSetForegroundWindow(-1); EventWaitHandle.OpenExisting("Local\\" + name + "-show").Set(); } catch { }
        return null;
    }

    public GlassWindow(string ui, string data, string title, Icon icon) {
        uiDir = ui; dataDir = data; Text = title; Icon = icon; BackColor = Color.Black;   // black is see-through where the window is
        FormBorderStyle = FormBorderStyle.Sizable; StartPosition = FormStartPosition.Manual; AutoScaleMode = AutoScaleMode.None;
        Browser();
    }
    void Browser() { Web = new WebView2(); Web.Dock = DockStyle.Fill; Web.BackColor = Color.Black; Web.DefaultBackgroundColor = Color.Transparent; Controls.Add(Web); }
    // See-through or not. Not the blurred glass of Windows: that is gone when "Transparency effects" are off in its settings; this is the
    // alpha of the page itself, with "blur behind" for an empty region, which only tells Windows to respect it.
    public void SetLook(bool through) { see = through; if (IsHandleCreated) ApplyLook(); }
    void ApplyLook() {
        IntPtr none = CreateRectRgn(0, 0, -1, -1); BLUR b = new BLUR(); b.Flags = 3; b.On = true; b.Region = none;
        int r = -1; try { r = DwmEnableBlurBehindWindow(Handle, ref b); } catch { }
        DeleteObject(none); Look = r != 0 ? "square" : see ? "clear" : "solid"; Invalidate(true);
    }
    protected override bool ShowWithoutActivation { get { return Quiet; } }
    double Zoom { get { return IsHandleCreated ? GetDpiForWindow(Handle) / 96.0 : 1; } }
    // Size in points at 100 %; centred on the screen that has the pointer.
    public void Place(int w, int h) {
        IntPtr touch = Handle; double k = Zoom; Rectangle a = Screen.FromPoint(Cursor.Position).WorkingArea;
        MinimumSize = new Size((int)(800 * k), (int)(540 * k));
        w = Math.Min((int)(w * k), a.Width - 20); h = Math.Min((int)(h * k), a.Height - 20);
        Bounds = new Rectangle(a.X + (a.Width - w) / 2, a.Y + (a.Height - h) / 2, w, h);
    }
    protected override void OnHandleCreated(EventArgs e) {
        base.OnHandleCreated(e);
        int on = 1, square = 1, off = 1, none = unchecked((int)0xFFFFFFFE);      // the page draws the slab with its own corners and shadow: none of Windows'
        DwmSetWindowAttribute(Handle, 20, ref on, 4); DwmSetWindowAttribute(Handle, 33, ref square, 4); DwmSetWindowAttribute(Handle, 34, ref none, 4); DwmSetWindowAttribute(Handle, 2, ref off, 4); ApplyLook();
        SetWindowPos(Handle, IntPtr.Zero, 0, 0, 0, 0, 0x37);     // apply the frame below
    }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x83 && m.WParam != IntPtr.Zero) {          // WM_NCCALCSIZE: no title bar and no frame, the page has the whole window (its edges: SizeFrom)
            if (IsZoomed(Handle)) {                                // a maximized window reaches over the screen by the width of its frame
                RECT r = (RECT)Marshal.PtrToStructure(m.LParam, typeof(RECT)); uint d = (uint)GetDpiForWindow(Handle); int w = GetSystemMetricsForDpi(32, d) + GetSystemMetricsForDpi(92, d), h = GetSystemMetricsForDpi(33, d) + GetSystemMetricsForDpi(92, d);
                r.L += w; r.R -= w; r.T += h; r.B -= h;
                Rectangle all = Screen.FromRectangle(Rectangle.FromLTRB(r.L, r.T, r.R, r.B)).Bounds;      // a task bar that hides itself needs a line of the screen to come up from
                for (int i = 0; i < 4; i++) {
                    BAR b = new BAR(); b.Size = Marshal.SizeOf(typeof(BAR)); b.Edge = i; b.Screen.L = all.Left; b.Screen.T = all.Top; b.Screen.R = all.Right; b.Screen.B = all.Bottom;
                    if (SHAppBarMessage(0xB, ref b) == IntPtr.Zero) continue;
                    if (i == 0) r.L += 2; else if (i == 1) r.T += 2; else if (i == 2) r.R -= 2; else r.B -= 2;
                }
                Marshal.StructureToPtr(r, m.LParam, false);
            }
            m.Result = IntPtr.Zero; return;
        }
        if (m.Msg == 0x85 || m.Msg == 0xAE || m.Msg == 0xAF) { m.Result = IntPtr.Zero; return; }                        // nothing of a frame is drawn,
        if (m.Msg == 0x86) { m.Result = (IntPtr)1; return; }      // also not when the window gets or loses the keyboard or comes back from the task bar: Windows then drew its old title bar behind the slab, even when told not to (seen 2026-12-31)
        if (m.Msg == 0x2E0) {                                     // WM_DPICHANGED: moved to a screen with another scaling
            RECT r = (RECT)Marshal.PtrToStructure(m.LParam, typeof(RECT)); double k = ((int)m.WParam & 0xFFFF) / 96.0;
            MinimumSize = new Size((int)(800 * k), (int)(540 * k)); Bounds = Rectangle.FromLTRB(r.L, r.T, r.R, r.B); return;
        }
        if (m.Msg == 0x312 && (int)m.WParam == 2) { if (Hotkey2 != null) Hotkey2(this, EventArgs.Empty); return; }
        if (m.Msg == 0x312) { if (Visible && ContainsFocus && WindowState != FormWindowState.Minimized) Away(); else Up(); return; }   // the hotkey: up, and down again
        base.WndProc(ref m);
    }

    // Starts the page. The browser part starts beside this one, so the caller can go on with its own work meanwhile.
    public async void Begin(string query) {
        try {
            CoreWebView2EnvironmentOptions o = new CoreWebView2EnvironmentOptions("--disk-cache-size=1");   // the page is on this disk: never show an old copy of it
            for (int i = 0; ; i++) {
                bool taken = false;                              // a launcher that was cut off while it started leaves its folder locked for some seconds; it holds nothing we need, so another does
                try { await Web.EnsureCoreWebView2Async(await CoreWebView2Environment.CreateAsync(null, i < 3 ? dataDir : dataDir + "-" + (i / 3 + 1), o)); }
                catch (COMException e) { if (i > 11 || (e.ErrorCode & 0xFFFF) != 170) throw; taken = true; }          // 170: in use
                if (!taken) break;
                await System.Threading.Tasks.Task.Delay(700);
                if (quitting || IsDisposed) return;
                Controls.Remove(Web); Web.Dispose(); Browser();
            }
            CoreWebView2 c = Web.CoreWebView2; CoreWebView2Settings s = c.Settings;
            s.AreDefaultContextMenusEnabled = false; s.IsStatusBarEnabled = false; s.IsZoomControlEnabled = false; s.AreBrowserAcceleratorKeysEnabled = false; s.IsNonClientRegionSupportEnabled = false;   // with it on, WebView2 kept this thread busy for seconds at the start
            s.AreDevToolsEnabled = false; s.IsPasswordAutosaveEnabled = false; s.IsGeneralAutofillEnabled = false; s.IsSwipeNavigationEnabled = false; s.IsPinchZoomEnabled = false;
            c.SetVirtualHostNameToFolderMapping("launcher.ui", uiDir, CoreWebView2HostResourceAccessKind.Deny);
            c.NavigationStarting += delegate(object x, CoreWebView2NavigationStartingEventArgs e) { if (!e.Uri.StartsWith("https://launcher.ui/")) e.Cancel = true; };
            // The microphone, for Auto, and nothing else.
            c.PermissionRequested += delegate(object x, CoreWebView2PermissionRequestedEventArgs e) { e.State = e.PermissionKind == CoreWebView2PermissionKind.Microphone && e.Uri.StartsWith("https://launcher.ui/") ? CoreWebView2PermissionState.Allow : CoreWebView2PermissionState.Deny; e.SavesInProfile = false; };
            c.NewWindowRequested += delegate(object x, CoreWebView2NewWindowRequestedEventArgs e) { e.Handled = true; };
            c.ProcessFailed += delegate(object x, CoreWebView2ProcessFailedEventArgs e) { if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited) Break("The browser part ended."); else if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited) c.Reload(); };
            c.WebMessageReceived += delegate(object x, CoreWebView2WebMessageReceivedEventArgs e) {
                string j = e.WebMessageAsJson; List<string> files = new List<string>();
                if (e.AdditionalObjects != null) foreach (object f in e.AdditionalObjects) { CoreWebView2File d = f as CoreWebView2File; if (d != null && !string.IsNullOrEmpty(d.Path)) files.Add(d.Path); }
                if (IsHandleCreated) BeginInvoke((MethodInvoker)delegate { Got(j, files.ToArray()); });      // later: WebView2 sends nothing while one of its events runs
            };
            c.Navigate("https://launcher.ui/index.html" + query);
        } catch (Exception e) { Break(e.Message); }
    }
    void Break(string why) { Failed = why; asking = false; if (BrokeDown != null) BrokeDown(this, EventArgs.Empty); }
    void Got(string json, string[] files) { if (Page != null) Page(this, new PageEventArgs { Json = json, Files = files }); }
    // The page's bar moves the window, and the edges it draws ("l", "tr", ...) size it; from there on it goes as at a title bar and a frame of Windows.
    public void MoveFrom() { ReleaseCapture(); PostMessage(Handle, 0xA1, (IntPtr)2, At()); }
    static IntPtr At() { Point p = Cursor.Position; return (IntPtr)((p.Y << 16) | (p.X & 0xFFFF)); }
    public void SizeFrom(string edge) {
        int at = Array.IndexOf(new string[] { "l", "r", "t", "tl", "tr", "b", "bl", "br" }, edge); if (at < 0 || WindowState != FormWindowState.Normal) return;
        ReleaseCapture(); PostMessage(Handle, 0xA1, (IntPtr)(10 + at), At());
    }
    bool wasMax;
    public void TellSize() { wasMax = WindowState == FormWindowState.Maximized; Post("{\"type\":\"size\",\"max\":" + (wasMax ? "true" : "false") + "}"); }
    protected override void OnSizeChanged(EventArgs e) { base.OnSizeChanged(e); if (Web != null && WindowState != FormWindowState.Minimized && wasMax != (WindowState == FormWindowState.Maximized)) TellSize(); }
    public void Post(string json) { if (Web.CoreWebView2 != null) Web.CoreWebView2.PostWebMessageAsJson(json); }
    // Shows a question on the page and waits for its answer (JSON), as ShowDialog does. null: the window is going away.
    public string Ask(string json) {
        if (Failed != null || quitting) return null;
        answer = null; asking = true; Post(json);
        while (asking && !IsDisposed && !quitting) { Application.DoEvents(); if (asking && !quitting) WaitMessage(); }
        asking = false; return answer;
    }
    public bool Asking { get { return asking; } }
    public void Answer(string json) { answer = json; asking = false; }
    public override Cursor Cursor { get { return base.Cursor; } set { base.Cursor = value; Post("{\"type\":\"busy\",\"on\":" + (value == Cursors.WaitCursor ? "true" : "false") + "}"); } }

    // ---------- up, away, quit ----------
    public void Listen(string name) {
        signal = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\" + name + "-show");
        waiting = ThreadPool.RegisterWaitForSingleObject(signal, delegate { try { BeginInvoke((MethodInvoker)Up); } catch { } }, null, -1, false);
    }
    public void Up() {
        if (quitting) return;
        bool was = Visible && WindowState != FormWindowState.Minimized;
        if (Web.CoreWebView2 != null) { try { Web.CoreWebView2.Resume(); Web.CoreWebView2.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Normal; } catch { } }
        if (!Visible) Show();
        if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
        if (!Quiet) { Activate(); SetForegroundWindow(Handle); Web.Focus(); }
        if (!was && Shown2 != null) Shown2(this, EventArgs.Empty);
    }
    public async void Away() {
        Hide(); if (Hidden2 != null) Hidden2(this, EventArgs.Empty);
        if (Web.CoreWebView2 == null) return;
        try { Web.CoreWebView2.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Low; await System.Threading.Tasks.Task.Delay(1500); if (!Visible) await Web.CoreWebView2.TrySuspendAsync(); } catch { }
    }
    public void Quit() { quitting = true; asking = false; Close(); }
    protected override void OnFormClosing(FormClosingEventArgs e) {
        if (!quitting && ToTray && e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Away(); return; }
        quitting = true; asking = false; base.OnFormClosing(e);
    }
    protected override void Dispose(bool all) {
        if (all) { if (Tray != null) { Tray.Visible = false; Tray.Dispose(); } if (waiting != null) waiting.Unregister(null); if (IsHandleCreated) { UnregisterHotKey(Handle, 1); UnregisterHotKey(Handle, 2); } }
        base.Dispose(all);
    }
    // "Ctrl+Alt+L"; '' takes it away. false: another program has it, or it is no such thing.
    public bool SetHotkey(string text) { return SetHotkey(text, 1); }
    public bool SetHotkey(string text, int id) {
        UnregisterHotKey(Handle, id); if (string.IsNullOrWhiteSpace(text)) return true;
        uint mod = 0x4000; Keys key = Keys.None;
        foreach (string p in text.Split('+')) {
            string t = p.Trim();
            switch (t.ToLowerInvariant()) { case "ctrl": case "strg": mod |= 2; break; case "alt": mod |= 1; break; case "shift": mod |= 4; break; case "win": mod |= 8; break;
                default: if (t.Length == 1 && char.IsDigit(t[0])) t = "D" + t; if (!Enum.TryParse(t, true, out key)) return false; break; }
        }
        if (key == Keys.None || (mod & 0xB) == 0) return false;
        return RegisterHotKey(Handle, id, mod, (uint)key);
    }
    public void Picture(string file) { using (Bitmap b = new Bitmap(Width, Height)) { using (Graphics g = Graphics.FromImage(b)) { IntPtr dc = g.GetHdc(); PrintWindow(Handle, dc, 2); g.ReleaseHdc(dc); } b.Save(file); } }
}
