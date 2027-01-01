using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        bool lite = args.Length == 1 && args[0] == "--lite";
        // TLS 1.2 is available on supported Windows; do not disable certificate validation.
        ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new UpdateWindow(lite));
    }
}

internal sealed class UpdateWindow : Form
{
    private readonly bool lite;
    private readonly Label heading = new Label(), status = new Label();
    private readonly ProgressBar progress = new ProgressBar();
    private readonly Button action = new Button(), cancel = new Button();
    private readonly LinkLabel releases = new LinkLabel();
    private CancellationTokenSource operation;
    private UpdateInfo found;
    private string downloaded;

    internal UpdateWindow(bool lite)
    {
        this.lite = lite;
        Text = "G134Office — обновления";
        AutoScaleMode = AutoScaleMode.Dpi;
        Font = new Font("Segoe UI", 10);
        StartPosition = FormStartPosition.CenterScreen;
        MinimumSize = new Size(480, 300);
        ClientSize = new Size(510, 270);
        var panel = new TableLayoutPanel {
            Dock = DockStyle.Fill, Padding = new Padding(20), ColumnCount = 1, RowCount = 5
        };
        panel.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        panel.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        panel.RowStyles.Add(new RowStyle(SizeType.Absolute, 24));
        panel.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        panel.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        heading.Text = (lite ? "G134Office Lite" : "G134Office") + " · " + BuildVersion.Value;
        heading.Font = new Font(Font.FontFamily, 15, FontStyle.Bold);
        heading.AutoSize = true;
        status.Dock = DockStyle.Fill;
        status.Text = "Проверка стабильных выпусков на GitHub.";
        status.Padding = new Padding(0, 12, 0, 8);
        progress.Dock = DockStyle.Fill;
        releases.Text = "Официальные выпуски на GitHub";
        releases.AutoSize = true;
        releases.LinkClicked += delegate { try { Process.Start(UpdateService.Releases); } catch { } };
        var buttons = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, FlowDirection = FlowDirection.RightToLeft };
        action.AutoSize = true; action.Text = "Проверить";
        cancel.AutoSize = true; cancel.Text = "Закрыть";
        buttons.Controls.Add(cancel); buttons.Controls.Add(action);
        panel.Controls.Add(heading); panel.Controls.Add(status); panel.Controls.Add(progress);
        panel.Controls.Add(releases); panel.Controls.Add(buttons);
        Controls.Add(panel);
        action.Click += async delegate {
            if (downloaded != null) {
                try { Process.Start("explorer.exe", "/select,\"" + downloaded + "\""); }
                catch { MessageBox.Show(this, downloaded); }
            } else if (found != null) await Download();
            else await Check();
        };
        cancel.Click += delegate { if (operation != null) operation.Cancel(); else Close(); };
        Shown += async delegate { await Check(); };
        FormClosing += delegate(object sender, FormClosingEventArgs e) {
            if (operation != null) { operation.Cancel(); e.Cancel = true; }
        };
    }

    private void BeginOperation(string message)
    {
        operation = new CancellationTokenSource();
        status.Text = message;
        action.Enabled = false;
        cancel.Text = "Отмена";
    }

    private void EndOperation()
    {
        operation.Dispose(); operation = null;
        action.Enabled = true;
        cancel.Text = "Закрыть";
        progress.Style = ProgressBarStyle.Blocks;
    }

    private void ShowError(Exception ex)
    {
        status.Text = ex is OperationCanceledException ? "Операция отменена или истекло время ожидания." :
            "Не удалось выполнить операцию.\r\n" + ex.Message;
    }

    private async Task Check()
    {
        BeginOperation("Проверяем последний стабильный выпуск…");
        progress.Style = ProgressBarStyle.Marquee;
        try
        {
            found = await UpdateService.CheckAsync(BuildVersion.Value, lite, operation.Token);
            if (found == null) {
                status.Text = "Установлена актуальная версия.";
                action.Text = "Проверить снова";
            } else {
                status.Text = "Доступно обновление " + found.Version + " (" +
                    (found.Size / 1024.0 / 1024.0).ToString("0.0") + " МБ).\r\n" +
                    "Файл будет скачан с GitHub и проверен по SHA-256. Установка — вручную.";
                action.Text = "Скачать обновление";
            }
        }
        catch (Exception ex) { ShowError(ex); action.Text = "Повторить"; }
        finally { EndOperation(); }
    }

    private async Task Download()
    {
        string destination;
        using (var dialog = new SaveFileDialog { FileName = found.Name, Filter = "Установщик (*.exe)|*.exe",
            AddExtension = true, DefaultExt = "exe", OverwritePrompt = false,
            InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) })
        {
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            destination = dialog.FileName;
            if (File.Exists(destination)) { status.Text = "Выберите новое имя или папку: существующие файлы не перезаписываются."; return; }
            if (!String.Equals(Path.GetExtension(destination), ".exe", StringComparison.OrdinalIgnoreCase)) {
                status.Text = "Для установщика требуется расширение .exe."; return;
            }
        }
        BeginOperation("Скачиваем и проверяем файл…");
        progress.Value = 0;
        try
        {
            await UpdateService.DownloadAsync(found, destination,
                new Progress<int>(p => { if (!IsDisposed) progress.Value = Math.Max(0, Math.Min(100, p)); }), operation.Token);
            downloaded = destination;
            status.Text = "Файл скачан, размер и SHA-256 совпадают.\r\nСохраните открытые документы и запустите установщик вручную. Не отключайте защиту Windows.";
            action.Text = "Показать файл";
        }
        catch (Exception ex) { ShowError(ex); action.Text = "Скачать снова"; }
        finally { EndOperation(); }
    }
}
