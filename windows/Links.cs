using System;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32;

/// Opens wfuv-menubar:// links, which Spotify uses to finish a sign-in, as it does with the Mac app. Windows starts a new copy of the
/// app for each link, so the new copy hands the link to the one already running and quits.
static class Links {
    public const string scheme = "wfuv-menubar";
    static readonly string name = "WFUVRadio-" + Process.GetCurrentProcess().SessionId;
    static Mutex only;

    [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int process);

    /// True if this is the only copy running. After an update, waits for the old copy to quit.
    public static bool First(bool wait) {
        bool created;
        only = new Mutex(true, @"Local\" + name, out created);
        if (created) return true;
        if (!wait) return false;
        try { return only.WaitOne(15000); } catch (AbandonedMutexException) { return true; }
    }

    /// Points wfuv-menubar:// links at this copy of the app, for this Windows account only.
    public static void Register() {
        try {
            using (var key = Registry.CurrentUser.CreateSubKey(@"Software\Classes\" + scheme)) {
                key.SetValue("", "URL:WFUV Radio");
                key.SetValue("URL Protocol", "");
                using (var command = key.CreateSubKey(@"shell\open\command"))
                    command.SetValue("", "\"" + Assembly.GetExecutingAssembly().Location + "\" \"%1\"");
            }
        } catch { }
    }

    public static void Send(string text) {
        try {
            AllowSetForegroundWindow(-1);
            using (var pipe = new NamedPipeClientStream(".", name, PipeDirection.Out)) {
                pipe.Connect(5000);
                using (var writer = new StreamWriter(pipe)) writer.WriteLine(text);
            }
        } catch { }
    }

    public static async void Listen(Action<string> received) {
        while (true) {
            bool failed = false;
            try {
                using (var pipe = new NamedPipeServerStream(name, PipeDirection.In, 1,
                        PipeTransmissionMode.Byte, PipeOptions.Asynchronous)) {
                    await pipe.WaitForConnectionAsync();
                    var line = new StreamReader(pipe).ReadLineAsync();
                    if (await Task.WhenAny(line, Task.Delay(5000)) == line && await line != null) received(await line);
                }
            } catch { failed = true; }
            if (failed) await Task.Delay(1000);
        }
    }
}
