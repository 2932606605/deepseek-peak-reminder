param(
    [int]$Index = 0,
    [string]$ConfigPath = (Join-Path $PSScriptRoot 'config.json')
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $ConfigPath) { $ConfigPath = Join-Path $scriptDir 'config.json' }

function Write-NotifyLog([string]$msg) {
    try {
        $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
        Add-Content -LiteralPath (Join-Path $scriptDir 'notify.log') -Value $line -Encoding UTF8
    } catch { }
}

# ---------------------------------------------------------------- config
$cfg = $null
try {
    $cfgText = [System.IO.File]::ReadAllText($ConfigPath, [System.Text.Encoding]::UTF8)
    $cfg = $cfgText | ConvertFrom-Json
} catch {
    Write-NotifyLog ('config read error: ' + $_.Exception.Message)
    exit 1
}

$triggers = @($cfg.triggers)
if ($triggers.Count -eq 0) { exit 1 }
if ($Index -lt 0 -or $Index -ge $triggers.Count) { $Index = 0 }
$t = $triggers[$Index]

$title    = [string]$t.title
$message  = [string]$t.message
$badge    = [string]$t.badge
$accent   = [string]$t.accent
if ([string]::IsNullOrWhiteSpace($accent)) { $accent = '#D9480F' }
$footnote = [string]$cfg.footnote
$okText   = 'OK'
if ($cfg.popup -and $cfg.popup.okText) { $okText = [string]$cfg.popup.okText }
$soundName = 'Exclamation'
if ($cfg.popup -and $cfg.popup.sound) { $soundName = [string]$cfg.popup.sound }
$appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
if ($cfg.toast -and $cfg.toast.appId) { $appId = [string]$cfg.toast.appId }

# ---------------------------------------------------------------- toast (Windows notification center)
function Show-Toast([string]$toastTitle, [string]$toastBody, [string]$toastAppId) {
    try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $escTitle = [System.Security.SecurityElement]::Escape($toastTitle)
        $escBody  = [System.Security.SecurityElement]::Escape($toastBody)
        $xmlText = @"
<toast duration="long">
  <visual>
    <binding template="ToastGeneric">
      <text>$escTitle</text>
      <text>$escBody</text>
    </binding>
  </visual>
  <audio silent="true"/>
</toast>
"@
        $doc = [Windows.Data.Xml.Dom.XmlDocument]::new()
        $doc.LoadXml($xmlText)
        $toast = [Windows.UI.Notifications.ToastNotification]::new($doc)
        $notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($toastAppId)
        $notifier.Show($toast)
        return $true
    } catch {
        Write-NotifyLog ('toast error: ' + $_.Exception.Message)
        return $false
    }
}

if (-not ($cfg.toast -and $cfg.toast.enabled -eq $false)) {
    [void](Show-Toast $title $message $appId)
}

# ---------------------------------------------------------------- sound
if ($soundName -and $soundName -ne 'none') {
    try {
        switch ($soundName) {
            'Exclamation' { [System.Media.SystemSounds]::Exclamation.Play() }
            'Asterisk'    { [System.Media.SystemSounds]::Asterisk.Play() }
            'Question'    { [System.Media.SystemSounds]::Question.Play() }
            'Hand'        { [System.Media.SystemSounds]::Hand.Play() }
            'Beep'        { [System.Media.SystemSounds]::Beep.Play() }
            default       { [System.Media.SystemSounds]::Exclamation.Play() }
        }
    } catch { }
}

# ---------------------------------------------------------------- popup
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$cs = @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class PeakReminderForm : Form
{
    [DllImport("user32.dll")] private static extern int GetDpiForSystem();
    [DllImport("shcore.dll")] private static extern int SetProcessDpiAwareness(int value);

    private float s;

    public static void EnableDpiAwareness()
    {
        try { SetProcessDpiAwareness(2); } catch { }
    }

    public PeakReminderForm(string badge, string title, string message, string footnote, string accentColor, string okText)
    {
        Color accent = ColorTranslator.FromHtml(accentColor);
        int dpi = 96;
        try { dpi = GetDpiForSystem(); } catch { }
        if (dpi <= 0) dpi = 96;
        s = dpi / 96f;

        int W = (int)Math.Round(480 * s);
        int H = (int)Math.Round(262 * s);
        string fam = PickFontFamily();

        this.Text = title;
        this.FormBorderStyle = FormBorderStyle.None;
        this.StartPosition = FormStartPosition.CenterScreen;
        this.TopMost = true;
        this.ShowInTaskbar = true;
        this.BackColor = Color.White;
        this.ClientSize = new Size(W, H);
        this.KeyPreview = true;

        Panel header = new Panel();
        header.BackColor = accent;
        header.Location = new Point(0, 0);
        header.Size = new Size(W, (int)Math.Round(76 * s));

        Label badgeLabel = new Label();
        badgeLabel.AutoSize = false;
        badgeLabel.BackColor = accent;
        badgeLabel.ForeColor = Color.White;
        badgeLabel.Font = new Font(fam, 27f * s, FontStyle.Bold, GraphicsUnit.Pixel);
        badgeLabel.Text = "\u25CF " + badge;
        badgeLabel.Location = new Point((int)Math.Round(26 * s), 0);
        badgeLabel.Size = new Size(W - (int)Math.Round(52 * s), (int)Math.Round(76 * s));
        badgeLabel.TextAlign = ContentAlignment.MiddleLeft;

        Label messageLabel = new Label();
        messageLabel.AutoSize = false;
        messageLabel.ForeColor = Color.FromArgb(31, 41, 55);
        messageLabel.Font = new Font(fam, 17f * s, FontStyle.Regular, GraphicsUnit.Pixel);
        messageLabel.Text = message;
        messageLabel.Location = new Point((int)Math.Round(30 * s), (int)Math.Round(98 * s));
        messageLabel.Size = new Size(W - (int)Math.Round(60 * s), (int)Math.Round(68 * s));
        messageLabel.TextAlign = ContentAlignment.MiddleLeft;

        Label footnoteLabel = new Label();
        footnoteLabel.AutoSize = false;
        footnoteLabel.ForeColor = Color.FromArgb(120, 126, 138);
        footnoteLabel.Font = new Font(fam, 12.5f * s, FontStyle.Regular, GraphicsUnit.Pixel);
        footnoteLabel.Text = footnote;
        footnoteLabel.Location = new Point((int)Math.Round(30 * s), H - (int)Math.Round(42 * s));
        footnoteLabel.Size = new Size(W - (int)Math.Round(150 * s), (int)Math.Round(20 * s));
        footnoteLabel.TextAlign = ContentAlignment.MiddleLeft;

        Button okButton = new Button();
        okButton.Font = new Font(fam, 14.5f * s, FontStyle.Bold, GraphicsUnit.Pixel);
        okButton.FlatStyle = FlatStyle.Flat;
        okButton.FlatAppearance.BorderSize = 0;
        okButton.FlatAppearance.MouseOverBackColor = ControlPaint.Light(accent, 0.15f);
        okButton.FlatAppearance.MouseDownBackColor = ControlPaint.Dark(accent, 0.05f);
        okButton.BackColor = accent;
        okButton.ForeColor = Color.White;
        okButton.Text = okText;
        okButton.Cursor = Cursors.Hand;
        okButton.TabStop = false;
        int bw = (int)Math.Round(96 * s);
        int bh = (int)Math.Round(36 * s);
        okButton.Location = new Point(W - bw - (int)Math.Round(28 * s), H - bh - (int)Math.Round(26 * s));
        okButton.Size = new Size(bw, bh);
        okButton.Click += delegate(object sender, EventArgs e) { this.Close(); };

        this.Controls.Add(header);
        header.Controls.Add(badgeLabel);
        this.Controls.Add(messageLabel);
        this.Controls.Add(footnoteLabel);
        this.Controls.Add(okButton);

        this.Load += delegate(object sender, EventArgs e)
        {
            using (GraphicsPath path = RoundedRect(new Rectangle(0, 0, this.Width, this.Height), (int)Math.Round(16 * s)))
            {
                this.Region = new Region(path);
            }
        };
        this.KeyDown += delegate(object sender, KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Escape) this.Close();
        };
    }

    private static string PickFontFamily()
    {
        string[] names = new string[] { "Microsoft YaHei UI", "Microsoft YaHei", "Microsoft JhengHei UI", "Microsoft JhengHei", "SimHei", "SimSun", "Segoe UI" };
        foreach (string name in names)
        {
            foreach (FontFamily ff in FontFamily.Families)
            {
                if (string.Equals(ff.Name, name, StringComparison.OrdinalIgnoreCase)) return name;
            }
        }
        return SystemFonts.MessageBoxFont.FontFamily.Name;
    }

    private static GraphicsPath RoundedRect(Rectangle bounds, int radius)
    {
        int d = radius * 2;
        GraphicsPath path = new GraphicsPath();
        path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
        path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
        path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
        path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    protected override bool ShowWithoutActivation { get { return true; } }

    protected override CreateParams CreateParams
    {
        get
        {
            CreateParams cp = base.CreateParams;
            cp.ClassStyle |= 0x20000;
            return cp;
        }
    }
}
'@

try {
    Add-Type -TypeDefinition $cs -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing'
    [PeakReminderForm]::EnableDpiAwareness()
    $form = New-Object PeakReminderForm($badge, $title, $message, $footnote, $accent, $okText)
    [System.Windows.Forms.Application]::Run($form)
    $form.Dispose()
} catch {
    Write-NotifyLog ('popup error: ' + $_.Exception.Message)
    exit 1
}
