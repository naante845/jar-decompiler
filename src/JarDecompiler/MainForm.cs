using System.Diagnostics;
using System.Text;

namespace JarDecompiler;

public partial class MainForm : Form
{
    private readonly string _baseDir;
    private readonly TextBox _log = new();
    private readonly Label _status = new();
    private readonly Button _btnDecompile = new();
    private readonly Button _btnExport = new();
    private readonly Button _btnClean = new();
    private readonly Button _btnOpenDrop = new();
    private readonly Button _btnOpenOut = new();
    private readonly Button _btnAddJars = new();
    private bool _busy;

    public MainForm()
    {
        _baseDir = AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        InitializeComponent();
        BuildUi();
        AllowDrop = true;
        DragEnter += (_, e) =>
        {
            if (e.Data?.GetDataPresent(DataFormats.FileDrop) == true)
                e.Effect = DragDropEffects.Copy;
        };
        DragDrop += OnDragDropFiles;
        Load += (_, _) =>
        {
            EnsureDirs();
            AppendLog($"工作目录: {_baseDir}");
            AppendLog(HasJava() ? "已检测到 Java。" : "未检测到 Java！请安装 JDK 17+ 并加入 PATH。");
            AppendLog("把 .jar 拖进窗口，或点「添加 JAR」，再点「开始反编译」。");
        };
    }

    private void BuildUi()
    {
        Text = "JAR 反编译工具  v1.0";
        BackColor = Color.FromArgb(245, 246, 248);
        Font = new Font("Segoe UI", 10F);
        MinimumSize = new Size(720, 480);

        var top = new FlowLayoutPanel
        {
            Dock = DockStyle.Top,
            Height = 56,
            Padding = new Padding(10, 10, 10, 6),
            WrapContents = false,
            AutoSize = false
        };

        StyleButton(_btnAddJars, "添加 JAR", Color.FromArgb(37, 99, 235));
        StyleButton(_btnDecompile, "开始反编译", Color.FromArgb(22, 163, 74));
        StyleButton(_btnExport, "导出 ZIP", Color.FromArgb(217, 119, 6));
        StyleButton(_btnClean, "清空", Color.FromArgb(220, 38, 38));
        StyleButton(_btnOpenDrop, "打开 drop", Color.FromArgb(71, 85, 105));
        StyleButton(_btnOpenOut, "打开 output", Color.FromArgb(71, 85, 105));

        _btnAddJars.Click += (_, _) => PickJars();
        _btnDecompile.Click += async (_, _) => await RunScriptAsync("decompile-all.ps1");
        _btnExport.Click += async (_, _) => await RunScriptAsync("export.ps1");
        _btnClean.Click += async (_, _) =>
        {
            if (MessageBox.Show(this, "确认清空 drop / output / export？", "清空",
                    MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes)
                return;
            await RunScriptAsync("clean.ps1");
        };
        _btnOpenDrop.Click += (_, _) => OpenDir(Path.Combine(_baseDir, "drop"));
        _btnOpenOut.Click += (_, _) => OpenDir(Path.Combine(_baseDir, "output"));

        top.Controls.AddRange([_btnAddJars, _btnDecompile, _btnExport, _btnClean, _btnOpenDrop, _btnOpenOut]);

        _status.Dock = DockStyle.Bottom;
        _status.Height = 28;
        _status.TextAlign = ContentAlignment.MiddleLeft;
        _status.Padding = new Padding(12, 0, 0, 0);
        _status.Text = "就绪";

        _log.Dock = DockStyle.Fill;
        _log.Multiline = true;
        _log.ScrollBars = ScrollBars.Both;
        _log.ReadOnly = true;
        _log.Font = new Font("Consolas", 10F);
        _log.BackColor = Color.FromArgb(24, 24, 27);
        _log.ForeColor = Color.FromArgb(228, 228, 231);
        _log.BorderStyle = BorderStyle.None;
        _log.WordWrap = false;

        var tip = new Label
        {
            Dock = DockStyle.Top,
            Height = 36,
            TextAlign = ContentAlignment.MiddleLeft,
            Padding = new Padding(12, 0, 0, 0),
            Text = "引擎: CFR 0.152（主） + Vineflower（回退） · 支持 jar 内嵌 jar · 需要本机 Java"
        };

        Controls.Add(_log);
        Controls.Add(tip);
        Controls.Add(top);
        Controls.Add(_status);
    }

    private static void StyleButton(Button b, string text, Color bg)
    {
        b.Text = text;
        b.AutoSize = true;
        b.Padding = new Padding(12, 6, 12, 6);
        b.Margin = new Padding(0, 0, 8, 0);
        b.FlatStyle = FlatStyle.Flat;
        b.FlatAppearance.BorderSize = 0;
        b.BackColor = bg;
        b.ForeColor = Color.White;
        b.Cursor = Cursors.Hand;
    }

    private void EnsureDirs()
    {
        foreach (var name in new[] { "drop", "output", "export", "tools", "scripts" })
            Directory.CreateDirectory(Path.Combine(_baseDir, name));
    }

    private static bool HasJava()
    {
        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "java",
                Arguments = "-version",
                RedirectStandardError = true,
                RedirectStandardOutput = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using var p = Process.Start(psi);
            p?.WaitForExit(5000);
            return p is not null && p.HasExited;
        }
        catch
        {
            return false;
        }
    }

    private void PickJars()
    {
        using var dlg = new OpenFileDialog
        {
            Filter = "JAR files (*.jar)|*.jar|All files (*.*)|*.*",
            Multiselect = true,
            Title = "选择要反编译的 JAR"
        };
        if (dlg.ShowDialog(this) != DialogResult.OK) return;
        CopyJars(dlg.FileNames);
    }

    private void OnDragDropFiles(object? sender, DragEventArgs e)
    {
        if (e.Data?.GetData(DataFormats.FileDrop) is not string[] files) return;
        CopyJars(files.Where(f => f.EndsWith(".jar", StringComparison.OrdinalIgnoreCase)));
    }

    private void CopyJars(IEnumerable<string> files)
    {
        EnsureDirs();
        var drop = Path.Combine(_baseDir, "drop");
        var n = 0;
        foreach (var f in files)
        {
            if (!File.Exists(f)) continue;
            var dest = Path.Combine(drop, Path.GetFileName(f));
            File.Copy(f, dest, true);
            AppendLog($"已加入: {Path.GetFileName(f)}");
            n++;
        }
        _status.Text = n > 0 ? $"已添加 {n} 个 jar 到 drop\\" : "没有有效的 jar";
    }

    private async Task RunScriptAsync(string scriptName)
    {
        if (_busy) return;
        var script = Path.Combine(_baseDir, "scripts", scriptName);
        if (!File.Exists(script))
        {
            MessageBox.Show(this, $"缺少脚本: {script}", "错误", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }

        if (!HasJava() && scriptName.Contains("decompile", StringComparison.OrdinalIgnoreCase))
        {
            MessageBox.Show(this, "未找到 java，请先安装 JDK 17+ 并加入 PATH。", "缺少 Java",
                MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }

        _busy = true;
        SetBusy(true);
        AppendLog($"---- 运行 {scriptName} ----");
        _status.Text = $"正在执行 {scriptName} ...";

        try
        {
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = $"-NoProfile -ExecutionPolicy Bypass -File \"{script}\"",
                WorkingDirectory = _baseDir,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
            };
            psi.Environment["DECOMPILE_BASE"] = _baseDir;

            using var p = new Process { StartInfo = psi, EnableRaisingEvents = true };
            var tcs = new TaskCompletionSource<int>();
            p.OutputDataReceived += (_, e) => { if (e.Data is not null) BeginInvoke(() => AppendLog(e.Data)); };
            p.ErrorDataReceived += (_, e) => { if (e.Data is not null) BeginInvoke(() => AppendLog(e.Data)); };
            p.Exited += (_, _) => tcs.TrySetResult(p.ExitCode);

            p.Start();
            p.BeginOutputReadLine();
            p.BeginErrorReadLine();
            var code = await tcs.Task.ConfigureAwait(true);
            AppendLog($"退出码: {code}");
            _status.Text = code == 0 ? "完成" : $"失败 (exit {code})";
        }
        catch (Exception ex)
        {
            AppendLog("ERROR: " + ex.Message);
            _status.Text = "出错";
        }
        finally
        {
            _busy = false;
            SetBusy(false);
        }
    }

    private void SetBusy(bool busy)
    {
        foreach (Control c in new Control[] { _btnAddJars, _btnDecompile, _btnExport, _btnClean })
            c.Enabled = !busy;
        UseWaitCursor = busy;
    }

    private void AppendLog(string line)
    {
        _log.AppendText(line + Environment.NewLine);
    }

    private static void OpenDir(string path)
    {
        Directory.CreateDirectory(path);
        Process.Start(new ProcessStartInfo { FileName = path, UseShellExecute = true });
    }
}
