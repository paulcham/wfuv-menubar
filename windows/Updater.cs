using System;
using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Reflection;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

class Release {
    public Version Number;
    public string Url, Digest;
}

/// Finds new Windows versions on GitHub and swaps them in. Nothing is installed without a click.
/// Windows releases are tagged windows-vX.Y.Z. The repo's "latest" release is always the Mac app.
static class Updater {
    const string tag = "windows-v", asset = "WFUV.exe";
#if TEST
    static readonly string feed = Environment.GetEnvironmentVariable("WFUV_TEST_FEED");
    static readonly string source = Environment.GetEnvironmentVariable("WFUV_TEST_SOURCE");
#else
    const string feed = "https://api.github.com/repos/paulcham/wfuv-menubar/releases?per_page=100";
    const string source = "https://github.com/paulcham/wfuv-menubar/releases/download/";
#endif
    static readonly AssemblyName self = Assembly.GetExecutingAssembly().GetName();
    static readonly string exe = Assembly.GetExecutingAssembly().Location;
    static readonly string fresh = exe + ".new", old = exe + ".old";

    public static Version Current { get { return Short(self.Version); } }
    static Version Short(Version v) { return new Version(v.Major, v.Minor, v.Build); }

    static HttpClient Client(int seconds) {
        var http = new HttpClient { Timeout = TimeSpan.FromSeconds(seconds) };
        // GitHub turns away requests that don't name the app.
        http.DefaultRequestHeaders.UserAgent.ParseAdd("WFUV-Radio/" + Current);
        return http;
    }

    /// Returns the newest Windows release if it's newer than this copy, or null.
    public static async Task<Release> Find() {
        string json;
        using (var http = Client(15)) json = await http.GetStringAsync(feed);
        dynamic releases = new JavaScriptSerializer { MaxJsonLength = int.MaxValue }.DeserializeObject(json);
        Release best = null;
        foreach (dynamic release in releases) {
            string name = (string)release["tag_name"];
            if ((bool)release["draft"] || (bool)release["prerelease"] || !name.StartsWith(tag, StringComparison.Ordinal)) continue;
            Version number;
            if (!Version.TryParse(name.Substring(tag.Length), out number) || number.Build < 0) continue;
            number = Short(number);
            if (number <= Current || (best != null && number <= best.Number)) continue;
            foreach (dynamic file in release["assets"]) {
                if ((string)file["name"] != asset) continue;
                best = new Release { Number = number, Url = (string)file["browser_download_url"], Digest = (string)file["digest"] };
            }
        }
        return best;
    }

    /// Downloads, checks and swaps in the new version. The old one stays put if any step fails.
    public static async Task Install(Release release) {
        const string mismatch = "The download didn't match the published version, so it wasn't installed.";
        if (release.Digest == null || !release.Url.StartsWith(source, StringComparison.Ordinal)) throw new Exception(mismatch);

        byte[] data = null;
        try { using (var http = Client(300)) data = await http.GetByteArrayAsync(release.Url); } catch { }
        if (data == null) throw new Exception("Couldn't download the update. Check your connection and try again.");
        string hash;
        using (var sha = SHA256.Create()) hash = BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "");
        if (!String.Equals("sha256:" + hash, release.Digest, StringComparison.OrdinalIgnoreCase)) throw new Exception(mismatch);

        bool matches;
        try {
            File.WriteAllBytes(fresh, data);
            var name = AssemblyName.GetAssemblyName(fresh);
            matches = name.Name == self.Name && Short(name.Version) == release.Number;
            if (matches) {
                // Windows won't overwrite a running app, but it will rename one.
                File.Delete(old);
                File.Move(exe, old);
                try { File.Move(fresh, exe); } catch { File.Move(old, exe); throw; }
            } else File.Delete(fresh);
        } catch (Exception) {
            throw new Exception("WFUV couldn't replace itself in this folder. Move WFUV.exe somewhere else, such as Documents, and try again.");
        }
        if (!matches) throw new Exception(mismatch);
    }

    /// Starts the new version, which waits for this one to quit.
    public static void Restart() { Process.Start(exe, "--updated"); }

    /// Removes the previous version. It can stay locked for a moment after it quits.
    public static async void CleanUp() {
        for (int i = 0; i < 10 && File.Exists(old); i++) {
            try { File.Delete(old); } catch { }
            await Task.Delay(500);
        }
    }
}
