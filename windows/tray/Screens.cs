// Pi Agent Tray.exe --screenshots DIR: draws the tray menu and the dialogs on the desktop with the real data from the
// kit inside WSL, saves a picture of the screen for each, and quits. For CI and the release review (a person can see
// what the tray shows without a Windows PC); nothing is clicked and nothing is changed.

using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Threading;
using System.Windows.Forms;

namespace PiAgentTray
{
    sealed class Screens
    {
        readonly TrayApp app;
        readonly string dir;

        public Screens(TrayApp app, string dir)
        {
            this.app = app;
            this.dir = Path.GetFullPath(dir);
        }

        static void Pump(int ms)
        {
            var until = DateTime.UtcNow.AddMilliseconds(ms);
            while (DateTime.UtcNow < until)
            {
                Application.DoEvents();
                Thread.Sleep(30);
            }
        }

        void Capture(string name)
        {
            var bounds = Screen.PrimaryScreen.Bounds;
            using (var bitmap = new Bitmap(bounds.Width, bounds.Height))
            {
                using (var graphics = Graphics.FromImage(bitmap)) graphics.CopyFromScreen(bounds.Location, Point.Empty, bounds.Size);
                bitmap.Save(Path.Combine(dir, name), ImageFormat.Png);
            }
            app.Log("[screenshots] " + name);
        }

        void Shoot(Form form, string name)
        {
            using (form)
            {
                form.Show();
                form.Activate();
                Pump(1200);
                Capture(name);
                form.Close();
            }
            Pump(300);
        }

        public int Run()
        {
            try
            {
                Directory.CreateDirectory(dir);
                app.Refresh(true);
                var lang = Environment.GetEnvironmentVariable("PI_AGENT_TRAY_LANG") ?? "auto";

                var menu = app.Menu;
                var area = Screen.PrimaryScreen.WorkingArea;
                menu.Show(new Point(area.Right - 16, area.Bottom - 8), ToolStripDropDownDirection.AboveLeft);
                Pump(1500);
                Capture("tray-menu-" + lang + ".png");
                menu.Close();
                Pump(300);

                Action<int> none = index => { };
                Shoot(Dialog.Build(L.T("restart.title"), L.T("restart.detail"), new[] { L.T("button.restart"), L.T("button.cancel") }, none),
                    "dialog-restart-" + lang + ".png");
                var remote = app.RemoteStatus();
                Shoot(Dialog.Build(L.T("remote.title"), L.T("remote.detail", remote.Text(8)), new[] { L.T("button.ok") }, none),
                    "dialog-remote-" + lang + ".png");
                TextBox box;
                Shoot(PortDialog.Build(L.T("port.title"), L.T("port.detail"), L.T("button.change"), app.Port ?? "30141", null, none, out box),
                    "dialog-port-" + lang + ".png");
                RunResult check;
                var info = app.CheckUpdates(out check);
                if (info != null && !info.Available)
                    Shoot(Dialog.Build(L.T("update.upToDate", info.Installed), "", new[] { L.T("button.ok") }, none), "dialog-update-" + lang + ".png");
                else if (info != null)
                    Shoot(Dialog.Build(L.T("update.title", info.Latest), L.T("update.detail", info.Installed), new[] { L.T("button.openRelease"), L.T("button.later") }, none),
                        "dialog-update-" + lang + ".png");
                else
                    Shoot(Dialog.Build(L.T("update.failed"), L.T("update.tryLater"), new[] { L.T("button.ok"), L.T("button.openRelease") }, none),
                        "dialog-update-" + lang + ".png");
                app.Shutdown();
                return 0;
            }
            catch (Exception e)
            {
                app.Log("[screenshots] " + e);
                app.Shutdown();
                return 1;
            }
        }
    }
}
