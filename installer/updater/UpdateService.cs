using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

internal sealed class UpdateInfo
{
    internal string Version, Name, Digest;
    internal Uri Url;
    internal long Size;
}

internal static class UpdateService
{
    internal const string Releases = "https://github.com/G134T/G134Office/releases";
    internal const string Api = "https://api.github.com/repos/G134T/G134Office/releases/latest";
    internal const long MaxAsset = 1024L * 1024 * 1024;
    private const int MaxMetadata = 1024 * 1024;

    private static Version ParseVersion(string value)
    {
        Version result;
        if (value == null || !Regex.IsMatch(value, @"^\d{1,5}\.\d{1,5}\.\d{1,5}$") ||
            !Version.TryParse(value, out result) || result.ToString(3) != value)
            throw new InvalidDataException("Некорректный номер версии.");
        return result;
    }

    private static string Text(Dictionary<string, object> obj, string key)
    {
        object value;
        return obj.TryGetValue(key, out value) ? value as string : null;
    }

    internal static UpdateInfo Parse(string json, string current, bool lite)
    {
        var root = new JavaScriptSerializer { MaxJsonLength = MaxMetadata }.DeserializeObject(json)
                   as Dictionary<string, object>;
        if (root == null) throw new InvalidDataException("Некорректный ответ GitHub.");
        object draft, prerelease, assets;
        if (!root.TryGetValue("draft", out draft) || !root.TryGetValue("prerelease", out prerelease) ||
            !(draft is bool) || !(prerelease is bool) || (bool)draft || (bool)prerelease)
            throw new InvalidDataException("Выпуск не является стабильным.");
        string tag = Text(root, "tag_name");
        if (tag == null || !tag.StartsWith("v", StringComparison.Ordinal))
            throw new InvalidDataException("Неизвестный тег выпуска.");
        string version = tag.Substring(1);
        if (ParseVersion(version) <= ParseVersion(current)) return null;
        string name = (lite ? "G134Office-Lite-Setup-" : "G134Office-Setup-") + version + ".exe";
        string expected = Releases + "/download/" + tag + "/" + name;
        if (!root.TryGetValue("assets", out assets) || !(assets is object[]))
            throw new InvalidDataException("Нет списка файлов выпуска.");

        UpdateInfo info = null;
        foreach (object item in (object[])assets)
        {
            var asset = item as Dictionary<string, object>;
            if (asset == null || Text(asset, "name") != name) continue;
            if (info != null) throw new InvalidDataException("Неоднозначный файл выпуска.");
            if (Text(asset, "browser_download_url") != expected || Text(asset, "state") != "uploaded")
                throw new InvalidDataException("Неожиданный адрес или состояние файла.");
            string digest = Text(asset, "digest");
            if (digest == null || !Regex.IsMatch(digest, @"^sha256:[0-9a-fA-F]{64}$"))
                throw new InvalidDataException("GitHub не предоставил SHA-256. Скачивание отменено.");
            object sizeValue;
            long size;
            if (!asset.TryGetValue("size", out sizeValue) ||
                !long.TryParse(Convert.ToString(sizeValue, CultureInfo.InvariantCulture), out size) ||
                size < 4096 || size > MaxAsset)
                throw new InvalidDataException("Недопустимый размер файла.");
            info = new UpdateInfo {
                Version = version, Name = name, Digest = digest.Substring(7).ToLowerInvariant(),
                Size = size, Url = new Uri(expected)
            };
        }
        if (info == null) throw new InvalidDataException("Для этой редакции нет установщика в последнем выпуске.");
        return info;
    }

    internal static bool AllowedDownloadHost(Uri uri)
    {
        return uri != null && uri.IsAbsoluteUri && uri.Scheme == "https" && uri.IsDefaultPort &&
            String.IsNullOrEmpty(uri.UserInfo) &&
            (uri.Host == "github.com" || uri.Host == "release-assets.githubusercontent.com" ||
             uri.Host == "objects.githubusercontent.com" || uri.Host == "github-releases.githubusercontent.com");
    }

    private static HttpClient NewClient()
    {
        // Never follow a redirect without checking its destination. Do not send tokens or cookies.
        var client = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false });
        client.Timeout = TimeSpan.FromSeconds(45);
        client.DefaultRequestHeaders.UserAgent.ParseAdd("G134OfficeUpdater/" + BuildVersion.Value);
        return client;
    }

    internal static async Task<UpdateInfo> CheckAsync(string current, bool lite, CancellationToken token)
    {
        using (var client = NewClient())
        using (var timeout = CancellationTokenSource.CreateLinkedTokenSource(token))
        {
            timeout.CancelAfter(TimeSpan.FromSeconds(45));
            client.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json");
            using (var response = await client.GetAsync(Api, HttpCompletionOption.ResponseHeadersRead, timeout.Token).ConfigureAwait(false))
            {
                response.EnsureSuccessStatusCode();
                using (var stream = await response.Content.ReadAsStreamAsync().ConfigureAwait(false))
                using (var buffer = new MemoryStream())
                {
                    var bytes = new byte[16384];
                    int n;
                    while ((n = await stream.ReadAsync(bytes, 0, bytes.Length, timeout.Token).ConfigureAwait(false)) != 0)
                    {
                        if (buffer.Length + n > MaxMetadata) throw new InvalidDataException("Слишком большой ответ API.");
                        buffer.Write(bytes, 0, n);
                    }
                    return Parse(System.Text.Encoding.UTF8.GetString(buffer.ToArray()), current, lite);
                }
            }
        }
    }

    private static async Task<HttpResponseMessage> OpenAssetAsync(HttpClient client, Uri uri, CancellationToken token)
    {
        for (int i = 0; i < 6; i++)
        {
            if (!AllowedDownloadHost(uri)) throw new InvalidDataException("Заблокирован неизвестный адрес загрузки.");
            var response = await client.GetAsync(uri, HttpCompletionOption.ResponseHeadersRead, token).ConfigureAwait(false);
            int status = (int)response.StatusCode;
            if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308)
            {
                Uri next;
                try { next = response.Headers.Location == null ? null : new Uri(uri, response.Headers.Location); }
                finally { response.Dispose(); }
                uri = next;
                continue;
            }
            try { response.EnsureSuccessStatusCode(); return response; }
            catch { response.Dispose(); throw; }
        }
        throw new InvalidDataException("Слишком много перенаправлений.");
    }

    internal static string Hex(byte[] value)
    {
        return BitConverter.ToString(value).Replace("-", "").ToLowerInvariant();
    }

    internal static async Task DownloadAsync(UpdateInfo info, string destination, IProgress<int> progress, CancellationToken token)
    {
        if (File.Exists(destination)) throw new IOException("Файл уже существует. Выберите другое имя или папку.");
        string part = destination + "." + Guid.NewGuid().ToString("N") + ".partial";
        bool created = false;
        try
        {
            using (var client = NewClient())
            using (var timeout = CancellationTokenSource.CreateLinkedTokenSource(token))
            {
                timeout.CancelAfter(TimeSpan.FromMinutes(30));
                using (var response = await OpenAssetAsync(client, info.Url, timeout.Token).ConfigureAwait(false))
                using (var input = await response.Content.ReadAsStreamAsync().ConfigureAwait(false))
                using (var hash = SHA256.Create())
                {
                    long? declared = response.Content.Headers.ContentLength;
                    if (declared.HasValue && declared.Value != info.Size)
                        throw new InvalidDataException("Размер файла не совпадает с данными выпуска.");
                    using (var output = new FileStream(part, FileMode.CreateNew, FileAccess.Write, FileShare.None, 65536, true))
                    {
                        created = true;
                        byte[] bytes = new byte[65536];
                        long received = 0;
                        int lastPercent = -1;
                        int n;
                        while ((n = await input.ReadAsync(bytes, 0, bytes.Length, timeout.Token).ConfigureAwait(false)) > 0)
                        {
                            received += n;
                            if (received > info.Size) throw new InvalidDataException("Превышен размер файла.");
                            hash.TransformBlock(bytes, 0, n, bytes, 0);
                            await output.WriteAsync(bytes, 0, n, timeout.Token).ConfigureAwait(false);
                            int percent = (int)(received * 100 / info.Size);
                            if (progress != null && percent != lastPercent) { progress.Report(percent); lastPercent = percent; }
                        }
                        hash.TransformFinalBlock(new byte[0], 0, 0);
                        if (received != info.Size || Hex(hash.Hash) != info.Digest)
                            throw new InvalidDataException("SHA-256 или размер не совпадает. Файл отклонён.");
                        await output.FlushAsync(timeout.Token).ConfigureAwait(false);
                    }
                }
            }
            token.ThrowIfCancellationRequested();
            // Preserve Windows' Internet-zone warning on NTFS; never launch the EXE automatically.
            try { File.WriteAllText(part + ":Zone.Identifier", "[ZoneTransfer]\r\nZoneId=3\r\n"); }
            catch (IOException) { }
            catch (NotSupportedException) { }
            catch (UnauthorizedAccessException) { }
            File.Move(part, destination);
            created = false;
        }
        finally
        {
            if (created) try { File.Delete(part); } catch { }
        }
    }
}
