param([Parameter(Mandatory)][string]$App, [Parameter(Mandatory)][string]$Out, [int]$Dpi = 96)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class Ime {
    [StructLayout(LayoutKind.Sequential)] struct Keyboard { public ushort key, scan; public uint flags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Sequential)] struct Mouse { public int x, y; public uint data, flags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Explicit)] struct Either { [FieldOffset(0)] public Keyboard keyboard; [FieldOffset(0)] public Mouse mouse; }
    [StructLayout(LayoutKind.Sequential)] struct Input { public uint kind; public Either either; }
    [StructLayout(LayoutKind.Sequential)] public struct Point2 { public int x, y; }
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int left, top, right, bottom; }

    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint count, Input[] inputs, int size);
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr window);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr window, ref Point2 point);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int w, int h, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr LoadKeyboardLayout(string name, uint flags);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);

    static Process process;
    static IntPtr window;
    static StreamWriter log;

    public static void Note(string line) { lock (log) { log.WriteLine(line); log.Flush(); } }

    public static uint Start(string program, string screen, string trace) {
        SetProcessDpiAwarenessContext(new IntPtr(-4));
        log = new StreamWriter(trace, false, new UTF8Encoding(false));
        var info = new ProcessStartInfo(program, "\"" + screen + "\" --verbose --size 420x560") {
            UseShellExecute = false, RedirectStandardError = true, StandardErrorEncoding = Encoding.UTF8
        };
        info.EnvironmentVariables["LOOM_HOST_TRACE"] = "1";
        process = Process.Start(info);
        process.ErrorDataReceived += (sender, e) => { if (e.Data != null) Note(e.Data); };
        process.BeginErrorReadLine();
        for (int i = 0; i < 200 && window == IntPtr.Zero; i++) {
            Thread.Sleep(100);
            process.Refresh();
            if (process.HasExited) throw new Exception("LoomDesktop exited with " + process.ExitCode);
            window = process.MainWindowHandle;
        }
        if (window == IntPtr.Zero) throw new Exception("no window");
        SetWindowPos(window, new IntPtr(-1), 40, 20, 0, 0, 0x41);
        Tap(0x12, 0, 0);
        SetForegroundWindow(window);
        Thread.Sleep(700);
        PostMessage(window, 0x50, IntPtr.Zero, LoadKeyboardLayout("00000411", 1));
        Thread.Sleep(1000);
        if (GetForegroundWindow() != window) throw new Exception("the window is not in front; is the console locked?");
        return GetDpiForWindow(window);
    }

    static void Send(Input input) {
        if (SendInput(1, new[] { input }, Marshal.SizeOf(typeof(Input))) != 1) throw new Exception("SendInput failed: " + Marshal.GetLastWin32Error());
    }

    static void Key(ushort key, ushort scan, uint flags) {
        Send(new Input { kind = 1, either = new Either { keyboard = new Keyboard { key = key, scan = scan, flags = flags } } });
    }

    public static void Tap(ushort key, ushort scan, uint flags) { Key(key, scan, flags); Thread.Sleep(15); Key(key, scan, flags | 2); }

    public static void Control(ushort key) { Key(0x11, 0, 0); Tap(key, 0, 0); Key(0x11, 0, 2); }

    public static void Unicode(int code) { foreach (char unit in char.ConvertFromUtf32(code)) Tap(0, unit, 4); }

    static double Scale { get { return GetDpiForWindow(window) / 96.0; } }

    public static void Click(double x, double y) {
        var at = new Point2 { x = (int)Math.Round(x * Scale), y = (int)Math.Round(y * Scale) };
        ClientToScreen(window, ref at);
        SetCursorPos(at.x, at.y);
        Thread.Sleep(100);
        Send(new Input { kind = 0, either = new Either { mouse = new Mouse { flags = 2 } } });
        Thread.Sleep(30);
        Send(new Input { kind = 0, either = new Either { mouse = new Mouse { flags = 4 } } });
    }

    public static void Shot(string path) {
        Rect rect;
        GetClientRect(window, out rect);
        var at = new Point2();
        ClientToScreen(window, ref at);
        using (var image = new Bitmap(rect.right, rect.bottom, PixelFormat.Format24bppRgb))
        using (var graphics = Graphics.FromImage(image)) {
            graphics.CopyFromScreen(at.x, at.y, 0, 0, image.Size);
            image.Save(path, ImageFormat.Png);
        }
    }

    public static long Peak() { process.Refresh(); return process.HasExited ? -1 : process.PeakWorkingSet64; }

    public static void Stop() {
        if (process != null && !process.HasExited) { process.Kill(); process.WaitForExit(); }
        if (log != null) log.Close();
    }
}
'@
$null = New-Item $Out -ItemType Directory -Force
$keys = @{ enter = 13; space = 32; escape = 27; tab = 9; backspace = 8; left = 37; right = 39 }
try {
    $found = [Ime]::Start("$App\LoomDesktop.exe", "$App\demo\input.loom", "$Out\trace.log")
    if ($found -ne $Dpi) { throw "the display is at $found DPI, not $Dpi" }
    foreach ($line in Get-Content "$PSScriptRoot\scenario.txt") {
        $command, $words = $line.Split(' ')
        $word = @($words)[0]
        switch ($command) {
            step { [Ime]::Note("LoomDesktop: step $word") }
            click { [Ime]::Click($words[0], $words[1]) }
            ime { $key = if ($word -eq 'on') { 0x16 } else { 0x1a }; [Ime]::Tap($key, 0, 0) }
            text { foreach ($letter in $word.ToUpper().ToCharArray()) { [Ime]::Tap([int]$letter, 0, 0); Start-Sleep -Milliseconds 80 } }
            key { [Ime]::Tap($keys[$word], 0, 0) }
            unicode { [Ime]::Unicode([Convert]::ToInt32($word, 16)) }
            ctrl { [Ime]::Control([int]$word.ToUpper()[0]) }
            shot { [Ime]::Shot("$Out\$word.png") }
        }
        Start-Sleep -Milliseconds 250
    }
    $peak = [Ime]::Peak()
    if ($peak -lt 0) { throw 'LoomDesktop exited' }
    "PeakWorkingSet $([int]($peak / 1024)) kB" | Tee-Object "$Out\memory.txt"
} finally {
    [Ime]::Stop()
}
