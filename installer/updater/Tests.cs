using System;
using System.IO;
using System.Security.Cryptography;

internal static class Tests
{
    private static void Assert(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }

    private static void Reject(string json, string message)
    {
        try { UpdateService.Parse(json, "1.0.2", false); }
        catch (InvalidDataException) { return; }
        throw new Exception("Accepted invalid release: " + message);
    }

    private static string Release(string version, string name, string url, string digest, long size)
    {
        return "{\"tag_name\":\"v" + version + "\",\"draft\":false,\"prerelease\":false,\"assets\":[{\"name\":\"" +
            name + "\",\"state\":\"uploaded\",\"browser_download_url\":\"" + url + "\",\"digest\":\"" +
            digest + "\",\"size\":" + size + "}]}";
    }

    public static void Main()
    {
        string full = "G134Office-Setup-1.0.10.exe";
        string lite = "G134Office-Lite-Setup-1.0.10.exe";
        string url = UpdateService.Releases + "/download/v1.0.10/" + full;
        string digest = "sha256:" + new string('a', 64);
        string json = Release("1.0.10", full, url, digest, 100000);
        var info = UpdateService.Parse(json, "1.0.2", false);
        Assert(info != null && info.Version == "1.0.10" && info.Name == full && info.Size == 100000, "Full release selection failed");
        Assert(UpdateService.Parse(json, "1.0.10", false) == null, "Same version offered");
        Assert(UpdateService.Parse(json, "1.1.0", false) == null, "Downgrade offered");
        var liteInfo = UpdateService.Parse(Release("1.0.10", lite, UpdateService.Releases + "/download/v1.0.10/" + lite, digest, 100000), "1.0.2", true);
        Assert(liteInfo.Name == lite, "Wrong Lite release asset");
        Reject(Release("1.0.10", full, "https://evil.invalid/" + full, digest, 100000), "unknown URL");
        Reject(Release("1.0.10", full, url, "", 100000), "missing digest");
        Reject(Release("1.0.10", full, url, digest, 2), "invalid size");
        Reject(Release("1.0.10", lite, url, digest, 100000), "wrong edition");
        Reject(json.Replace("\"prerelease\":false", "\"prerelease\":true"), "prerelease");
        Assert(UpdateService.AllowedDownloadHost(new Uri("https://release-assets.githubusercontent.com/a")), "GitHub CDN rejected");
        Assert(!UpdateService.AllowedDownloadHost(new Uri("https://github.com.evil.invalid/a")), "deceptive host allowed");
        Assert(!UpdateService.AllowedDownloadHost(new Uri("http://github.com/a")), "HTTP allowed");
        Assert(!UpdateService.AllowedDownloadHost(new Uri("https://github.com:444/a")), "unexpected port allowed");
        using (var sha = SHA256.Create())
            Assert(UpdateService.Hex(sha.ComputeHash(new byte[0])) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "SHA-256 encoding incorrect");
        Console.WriteLine("Updater release policy tests passed.");
    }
}
