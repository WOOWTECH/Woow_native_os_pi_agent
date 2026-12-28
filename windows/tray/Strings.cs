// The tray's words in English and Traditional Chinese (Taiwan). Upstream Pi Web reads .lproj tables shipped next to
// its exe; the tray is one file, so its two tables live here. The Chinese follows the kit's Taiwan usage (資料夾,
// 紀錄, 連接埠) rather than upstream's wording.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text.RegularExpressions;

namespace PiAgentTray
{
    static class L
    {
        static readonly Dictionary<string, string> En = new Dictionary<string, string>
        {
            { "app.name", "Pi Agent" },
            { "menu.open", "Open Pi Web" },
            { "menu.status.checking", "Pi Web: checking…" },
            { "menu.status.running", "Pi Web is running: %@" },
            { "menu.status.down", "Pi Web is not answering at %@" },
            { "menu.restart", "Restart Pi Web" },
            { "menu.stop", "Stop Pi Web" },
            { "menu.start", "Start Pi Web" },
            { "menu.showLog", "Show Pi Web Log" },
            { "menu.port", "Port: %@…" },
            { "menu.remote", "Access from Other Devices: not available on WSL2" },
            { "menu.login", "Start Tray at Login" },
            { "menu.version", "Pi Agent Tray %@ (%@)" },
            { "menu.checkUpdates", "Check for Updates…" },
            { "menu.checking", "Checking for Updates…" },
            { "menu.updateAvailable", "Pi Agent %@ Is Available…" },
            { "menu.quit", "Quit Pi Agent Tray" },
            { "button.ok", "OK" },
            { "button.cancel", "Cancel" },
            { "button.quit", "Quit" },
            { "button.restart", "Restart" },
            { "button.stop", "Stop" },
            { "button.change", "Change" },
            { "button.openRelease", "Open the Release Page" },
            { "button.later", "Later" },
            { "button.openDocs", "Open the WSL2 Guide" },
            { "restart.title", "Restart Pi Web?" },
            { "restart.detail", "Every conversation that runs in Pi Web (and in Omnigent) on this computer ends." },
            { "stop.title", "Stop Pi Web?" },
            { "stop.detail", "Every conversation that runs in Pi Web ends. Pi Web stays stopped until you start it again from this menu, run pi-agent start inside WSL, or WSL starts again." },
            { "port.title", "Change the port?" },
            { "port.detail", "Pi Web restarts at the new address and the conversations that run in it end. Bookmarks, an installed web app and what the browser keeps for Pi Web (its theme, for example) belong to the old address and do not come along." },
            { "port.invalid", "Enter a number from 1024 to 65535." },
            { "port.unavailable", "Port %@ is in use or reserved on Windows. Choose another one." },
            { "port.failed", "Pi Agent did not change the port" },
            { "remote.title", "Access from other devices is not available on WSL2" },
            { "remote.detail", "On WSL2 the first version of Pi Agent serves this computer only. Opening it to the network needs Windows administrator rights and mirrored networking or a port proxy, which Pi Agent does not set up. Pi Agent inside WSL says:\n\n%@" },
            { "login.failed", "Pi Agent Tray could not change this setting" },
            { "update.upToDate", "Pi Agent %@ is up to date" },
            { "update.title", "Pi Agent %@ is available" },
            { "update.detail", "Installed inside WSL: %@. The tray does not download or install anything. To update, open a WSL terminal and follow the steps on the release page (rerun install.sh from the new tag); then restart Pi Web from this menu. The installer keeps your data and the port." },
            { "update.failed", "Pi Agent could not check for updates" },
            { "update.tryLater", "Try again later, or look at the releases page." },
            { "error.title", "Pi Agent Tray cannot start" },
            { "error.noWsl", "wsl.exe was not found. Pi Agent on Windows runs inside WSL2: install WSL first (wsl --install), then Pi Agent inside it." },
            { "error.noDistro", "No WSL2 distribution was found for Pi Agent (wanted: %@). Install Pi Agent inside a WSL2 distribution, then start the tray again." },
            { "error.wsl1", "The distribution %@ runs as WSL 1. Pi Agent needs WSL 2: wsl --set-version %@ 2" },
            { "error.noKit", "Pi Agent is not installed in %@ yet (no ~/.local/share/pi-agent/bin/pi-agent).\n\n%@" },
            { "error.command", "pi-agent %@ ended with exit code %@." },
            { "notice.waiting", "Pi Web did not answer at %@ in time. It may still be starting: look at Show Pi Web Log." },
        };

        static readonly Dictionary<string, string> ZhHant = new Dictionary<string, string>
        {
            { "app.name", "Pi Agent" },
            { "menu.open", "打開 Pi Web" },
            { "menu.status.checking", "Pi Web：檢查中…" },
            { "menu.status.running", "Pi Web 執行中：%@" },
            { "menu.status.down", "Pi Web 沒有回應：%@" },
            { "menu.restart", "重新啟動 Pi Web" },
            { "menu.stop", "停止 Pi Web" },
            { "menu.start", "啟動 Pi Web" },
            { "menu.showLog", "顯示 Pi Web 紀錄" },
            { "menu.port", "連接埠：%@…" },
            { "menu.remote", "允許其他裝置連線：WSL2 不提供" },
            { "menu.login", "登入時啟動托盤" },
            { "menu.version", "Pi Agent 托盤 %@（%@）" },
            { "menu.checkUpdates", "檢查更新…" },
            { "menu.checking", "正在檢查更新…" },
            { "menu.updateAvailable", "Pi Agent %@ 已推出…" },
            { "menu.quit", "結束 Pi Agent 托盤" },
            { "button.ok", "好" },
            { "button.cancel", "取消" },
            { "button.quit", "結束" },
            { "button.restart", "重新啟動" },
            { "button.stop", "停止" },
            { "button.change", "更改" },
            { "button.openRelease", "打開版本頁面" },
            { "button.later", "稍後" },
            { "button.openDocs", "打開 WSL2 說明" },
            { "restart.title", "重新啟動 Pi Web？" },
            { "restart.detail", "這台電腦上 Pi Web（和 Omnigent）裡正在進行的對話都會中斷。" },
            { "stop.title", "停止 Pi Web？" },
            { "stop.detail", "Pi Web 裡正在進行的對話都會中斷。之後要從這個選單啟動、在 WSL 裡執行 pi-agent start，或等 WSL 重新啟動，Pi Web 才會再開。" },
            { "port.title", "更改連接埠？" },
            { "port.detail", "Pi Web 會用新的位址重新啟動，正在進行的對話會中斷。書籤、安裝過的網頁 App，以及瀏覽器替 Pi Web 記住的設定（例如主題）都屬於舊位址，不會帶過來。" },
            { "port.invalid", "請輸入 1024 到 65535 之間的數字。" },
            { "port.unavailable", "連接埠 %@ 在 Windows 上已被占用或保留，請換一個。" },
            { "port.failed", "Pi Agent 沒有更改連接埠" },
            { "remote.title", "WSL2 上不提供其他裝置連線" },
            { "remote.detail", "WSL2 上的第一版 Pi Agent 只給這台電腦用。要讓區網連進來，需要 Windows 系統管理員權限，再加上 mirrored 網路模式或 port proxy，Pi Agent 不會替你設定。WSL 裡的 Pi Agent 回報：\n\n%@" },
            { "login.failed", "Pi Agent 托盤無法更改這項設定" },
            { "update.upToDate", "Pi Agent %@ 已是最新版本" },
            { "update.title", "Pi Agent %@ 已推出" },
            { "update.detail", "WSL 裡目前裝的是 %@。托盤不會自己下載或安裝。要更新時，開一個 WSL 終端機，照版本頁面的步驟做（用新版本的 tag 重跑 install.sh），再從這個選單重新啟動 Pi Web。安裝程式會保留你的資料和連接埠。" },
            { "update.failed", "Pi Agent 無法檢查更新" },
            { "update.tryLater", "請稍後再試，或直接看版本頁面。" },
            { "error.title", "Pi Agent 托盤無法啟動" },
            { "error.noWsl", "找不到 wsl.exe。Windows 上的 Pi Agent 跑在 WSL2 裡：請先安裝 WSL（wsl --install），再在裡面安裝 Pi Agent。" },
            { "error.noDistro", "找不到可以給 Pi Agent 用的 WSL2 發行版（指定的是：%@）。請先在 WSL2 發行版裡安裝 Pi Agent，再開一次托盤。" },
            { "error.wsl1", "發行版 %@ 是 WSL 1。Pi Agent 需要 WSL 2：wsl --set-version %@ 2" },
            { "error.noKit", "%@ 裡還沒有安裝 Pi Agent（找不到 ~/.local/share/pi-agent/bin/pi-agent）。\n\n%@" },
            { "error.command", "pi-agent %@ 結束代碼 %@。" },
            { "notice.waiting", "Pi Web 在 %@ 沒有及時回應，可能還在啟動中：請看「顯示 Pi Web 紀錄」。" },
        };

        static readonly Dictionary<string, string> Table = Pick(CultureInfo.CurrentUICulture);

        /// zh-TW, zh-HK, zh-MO and zh-Hant reach the Chinese table through .NET's culture parents; anything else English.
        /// PI_AGENT_TRAY_LANG=en|zh-Hant overrides it (CI and screenshots).
        static Dictionary<string, string> Pick(CultureInfo culture)
        {
            var forced = Environment.GetEnvironmentVariable("PI_AGENT_TRAY_LANG");
            if (forced == "en") return En;
            if (forced == "zh-Hant") return ZhHant;
            for (var c = culture; c != null && c.Name != ""; c = c.Parent)
            {
                if (string.Equals(c.Name, "zh-Hant", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(c.Name, "zh-TW", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(c.Name, "zh-HK", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(c.Name, "zh-MO", StringComparison.OrdinalIgnoreCase)) return ZhHant;
            }
            return En;
        }

        public static string T(string key, params string[] args)
        {
            string format;
            if (!Table.TryGetValue(key, out format) && !En.TryGetValue(key, out format)) format = key;
            var next = 0;
            return Regex.Replace(format, "%@", m => next < args.Length ? args[next++] : "");
        }

        /// Every key of one table is in the other (the self-test checks it).
        public static string MissingKeys()
        {
            var missing = new List<string>();
            foreach (var key in En.Keys) if (!ZhHant.ContainsKey(key)) missing.Add("zh-Hant:" + key);
            foreach (var key in ZhHant.Keys) if (!En.ContainsKey(key)) missing.Add("en:" + key);
            return string.Join(",", missing);
        }
    }
}
