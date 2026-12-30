#!/bin/zsh
# GENERATED from the owner-Mac runbook for PR #50 (b76ad78), sha256 in runbook.sha256 -- do not edit by hand.
# Owner-specific names (user, tailnet name, tailnet IP) are replaced by runner stand-ins; see adaptations.json.
# Every change from the runbook text is listed in adaptations.json next to this file.
# Runs as the runner user. Never prints the test password (it lives only in $W/rpw, mode 0600, removed at the end).

print -r -- "=== SECTION 0-setup $(date '+%F %T %Z')"
# --- runbook block 0
W=$HOME/pi-agent-0229-test
mkdir -p "$W" && chmod 700 "$W"
[ -d "$W/backup-0228" ] && mv "$W/backup-0228" "$W/backup-0228.747.$(date +%s)"
mkdir -p "$W"/{evidence,backup-0228,dl,new}
cd "$W"
PH=~/.local/share/pi-agent
PA=$PH/bin/pi-agent
LOG=$PH/logs/pi-web.log
TSAPP=/Applications/Tailscale.app/Contents/MacOS/Tailscale
TS=$(command -v tailscale || echo $TSAPP)
HEAD=b76ad78c0d6a7d0ad628e0faa070012508b049f1
RAW=https://raw.githubusercontent.com/WOOWTECH/Woow_native_os_pi_agent
# 回 HTTP 狀態碼；hcp 從 0600 檔讀密碼，經 stdin 給 curl（不進指令列、不印出）
hc()  { curl -s -o /dev/null -m 8 -w '%{http_code}' "$@"; }
hcp() { printf 'user = "pi:%s"\n' "$(cat "$W/rpw")" | curl -s -o /dev/null -m 8 -w '%{http_code}' -K - "$@"; }
hcbad() { printf 'user = "pi:%s"\n' "wrong-$(date +%s)" | curl -s -o /dev/null -m 8 -w '%{http_code}' -K - "$@"; }
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION 1-snapshot-before-2-1 $(date '+%F %T %Z')"
# --- runbook block 1
{ echo "== $(date '+%F %T %Z')"; sw_vers; uname -m
  echo "== kit"; cat $PH/VERSION 2>/dev/null; $PA status; $PA url; $PA port; $PA remote status
  echo "== bin sha256"; shasum -a 256 $PH/bin/pi-agent $PH/bin/pi-agent-settings.sh $PH/bin/pi-web-start.sh
  echo "== tailscale (read only)"; echo "TS=$TS"; [ -x $TSAPP ] && echo "app CLI present: $TSAPP" || echo "app CLI MISSING"
  $TS version | head -1; $TS ip -4; $TS serve status
  echo "== listeners, every user (netstat)"; netstat -an -p tcp | grep -E '\.(30141|30157)[[:space:]]' | grep LISTEN
  echo "== listeners, this user (lsof)"; lsof -nP -iTCP -sTCP:LISTEN | grep -E ':(30141|30157) '
  echo "== http"; echo "127.0.0.1:30141 / -> $(hc http://127.0.0.1:30141/)"; echo "127.0.0.1:30157 / -> $(hc http://127.0.0.1:30157/)"
  echo "== menu app"; pgrep -x PiAgent || echo "menu app not running"
} > evidence/00-snapshot.txt 2>&1; cat evidence/00-snapshot.txt
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION 1-names $(date '+%F %T %Z')"
# --- runbook block 2
TSN=mymac.tailb7a69b.ts.net   # 照 serve status 實際的名字改
TSIP=$($TS ip -4 | head -1)
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION 2-1-install-v0.2.28 $(date '+%F %T %Z')"
# --- runbook block 3
cd "$W/dl"
PKG=WoowPiAgent-0.2.28-macos-arm64-unsigned.pkg; PKGSHA=a0f1ef17f9816a7ee21da2325b59fac577d9d74a8661d82cd1aee0c1b96ab768
[ "$(uname -m)" = x86_64 ] && { PKG=WoowPiAgent-0.2.28-macos-x64-unsigned.pkg; PKGSHA=078a30adb8240b14136154571c2476adcd69499d17f59a1be376e171b9d4129a; }
curl -fL -o $PKG \
  https://github.com/WOOWTECH/Woow_native_os_pi_agent/releases/download/v0.2.28/$PKG
shasum -a 256 $PKG | tee "$W/evidence/01-pkg.sha256"; echo "expected $PKGSHA" >> "$W/evidence/01-pkg.sha256"
# 必須是 a0f1ef17f9816a7ee21da2325b59fac577d9d74a8661d82cd1aee0c1b96ab768
xattr -l $PKG   # 有 com.apple.quarantine 也不要刪，停下來回報
sudo /usr/sbin/installer -pkg $PKG -target / > "$W/evidence/01-installer.txt" 2>&1; echo "installer exit $?" >> "$W/evidence/01-installer.txt"; cat "$W/evidence/01-installer.txt"
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION 1-snapshot-after-2-1 $(date '+%F %T %Z')"
mv "$W/evidence/00-snapshot.txt" "$W/evidence/00-snapshot-before-2-1.txt"  # ADAPT: keep the pre-install snapshot; section 1 is run again after 2-1, as the runbook says
# --- runbook block 4
cd "$W"
for i in {1..90}; do c=$(hc http://127.0.0.1:30141/); [ "$c" = 200 ] && break; sleep 2; done; echo "30141 / -> $c"   # 要 200 才重跑第 1 節
# --- runbook block 1
{ echo "== $(date '+%F %T %Z')"; sw_vers; uname -m
  echo "== kit"; cat $PH/VERSION 2>/dev/null; $PA status; $PA url; $PA port; $PA remote status
  echo "== bin sha256"; shasum -a 256 $PH/bin/pi-agent $PH/bin/pi-agent-settings.sh $PH/bin/pi-web-start.sh
  echo "== tailscale (read only)"; echo "TS=$TS"; [ -x $TSAPP ] && echo "app CLI present: $TSAPP" || echo "app CLI MISSING"
  $TS version | head -1; $TS ip -4; $TS serve status
  echo "== listeners, every user (netstat)"; netstat -an -p tcp | grep -E '\.(30141|30157)[[:space:]]' | grep LISTEN
  echo "== listeners, this user (lsof)"; lsof -nP -iTCP -sTCP:LISTEN | grep -E ':(30141|30157) '
  echo "== http"; echo "127.0.0.1:30141 / -> $(hc http://127.0.0.1:30141/)"; echo "127.0.0.1:30157 / -> $(hc http://127.0.0.1:30157/)"
  echo "== menu app"; pgrep -x PiAgent || echo "menu app not running"
} > evidence/00-snapshot.txt 2>&1; cat evidence/00-snapshot.txt
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION 2-2-overlay-b76ad78 $(date '+%F %T %Z')"
# --- runbook block 5
cd "$W"
for f in pi-agent pi-agent-settings.sh pi-web-start.sh; do
  cp -p $PH/bin/$f backup-0228/$f
  curl -fsSL -o new/$f "$RAW/$HEAD/rootfs/bin/$f"
done
shasum -a 256 backup-0228/* > evidence/02-backup.sha256; shasum -a 256 new/* > evidence/02-new.sha256
cat evidence/02-backup.sha256 evidence/02-new.sha256
cat > evidence/02-expected-new.sha256 <<'EOF'
91419b4d736c5427c5b5baa4162750bef92d12d6f7b846c72e146e4c2e695bc8  new/pi-agent
67ed89de92422abce86699986889471732f3a7e370ca4bf1f38eacbbe5e2c2af  new/pi-agent-settings.sh
b5fc0d2960fffe3b265165220ef2acf3f0357eeb21355b46f671f679020f5d3a  new/pi-web-start.sh
EOF
shasum -a 256 -c evidence/02-expected-new.sha256    # 三行都要 OK
# --- runbook block 6
for f in pi-agent pi-agent-settings.sh pi-web-start.sh; do install -m 0755 new/$f $PH/bin/$f; done
shasum -a 256 $PH/bin/pi-agent $PH/bin/pi-agent-settings.sh $PH/bin/pi-web-start.sh > evidence/02-installed.sha256
echo "overlay $HEAD at $(date '+%F %T %Z'), VERSION file still $(cat $PH/VERSION)" > evidence/02-overlay.txt
n0=$(wc -l < $LOG)
$PA restart; for i in {1..60}; do c=$(hc http://127.0.0.1:30141/); [ "$c" = 200 ] && break; sleep 2; done; echo "/ -> $c"    # 遠端關著：要 200（GitHub 預演修正 2：輪詢，不用固定 sleep 5）
tail -n +$((n0+1)) $LOG > evidence/02-start-log.txt
grep -c 'gets Pi Web WITHOUT a password: access from other devices is off' evidence/02-start-log.txt   # 預期 >=1（serve 佔 30141）
grep -c 'tailscale serve reset' evidence/02-start-log.txt                                          # 預期 >=1
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION pw-test-password $(date '+%F %T %Z')"
# --- runbook block 7
( umask 077; openssl rand -hex 12 > "$W/rpw" ); ls -l "$W/rpw"     # 要 -rw-------
$PA remote password --stdin < "$W/rpw"
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION T1 $(date '+%F %T %Z')"
# --- runbook block 8
n0=$(wc -l < $LOG)
$PA remote on --restart < /dev/null > evidence/T1-remote-on.txt 2>&1; echo "exit $?" >> evidence/T1-remote-on.txt
for i in {1..90}; do c=$(hcp http://127.0.0.1:30141/api/home); [ "$c" = 200 ] && break; sleep 2; done
tail -n +$((n0+1)) $LOG > evidence/T1-start-log.txt
{ echo "with pw: $c"; echo "without pw: $(hc http://127.0.0.1:30141/api/home)"; echo "/ : $(hc http://127.0.0.1:30141/)"
  netstat -an -p tcp | grep -E '\.30141[[:space:]]' | grep LISTEN; lsof -nP -iTCP:30141 -sTCP:LISTEN; } > evidence/T1-http.txt 2>&1
cat evidence/T1-*.txt
grep -c "and Pi Web allows this machine's tailnet name ($TSN), so its devices sign in with the password too" evidence/T1-remote-on.txt
grep -c 'No tailscale name of this machine was found' evidence/T1-remote-on.txt                 # 要 0
grep -c 'after the restart, other devices open' evidence/T1-remote-on.txt                       # 要 0
grep -c "this machine's tailnet name is allowed as a Host (PI_WEB_ALLOWED_HOSTS): $TSN" evidence/T1-start-log.txt
grep -c "its devices that open this machine's tailnet name sign in with that password" evidence/T1-start-log.txt
grep -c 'refusing to start' evidence/T1-start-log.txt                                           # 要 0
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION T2 $(date '+%F %T %Z')"
# --- runbook block 9
{ U=https://$TSN:30141
  echo "ts.net /api/home without pw: $(hc $U/api/home)"
  echo "ts.net /api/home with pw:    $(hcp $U/api/home)"
  echo "ts.net / :                    $(hc $U/)"
  echo "ts.net / body: $(curl -s -m 8 $U/ | head -c 60)"
  echo "IP Host via serve without pw: $(hc -H "Host: $TSIP:30141" $U/api/home)"
  echo "IP Host via serve with pw:    $(hcp -H "Host: $TSIP:30141" $U/api/home)"
  echo "wrong pw (last): $(hcbad $U/api/home)"
} > evidence/T2-tailnet.txt 2>&1; cat evidence/T2-tailnet.txt
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION T3 $(date '+%F %T %Z')"
# --- runbook block 10
$PA remote status > evidence/T3-status.txt 2>&1; cat evidence/T3-status.txt
grep -c 'Pi Web now: listening on 127.0.0.1 only' evidence/T3-status.txt
grep -c 'WARN: access from other devices is on in the settings, but other devices cannot open Pi Web now' evidence/T3-status.txt
grep -c "another program listens on $TSIP:30141" evidence/T3-status.txt
grep -c "keeps it on 127.0.0.1 then and allows this machine's tailnet name ($TSN) from a start with access on" evidence/T3-status.txt
grep -c 'other devices open: http' evidence/T3-status.txt   # 要 0
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION T6a $(date '+%F %T %Z')"
# --- runbook block 11
pgrep -x PiAgent || open "/Applications/Pi Agent.app"
screencapture -x evidence/T6a-screen.png || echo "screencapture failed (no screen-recording permission on the runner)"   # nobody clicks the π menu on a runner: info only
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION T4 $(date '+%F %T %Z')"
# --- runbook block 12
n0=$(wc -l < $LOG)
$PA remote off --restart < /dev/null > evidence/T4-remote-off.txt 2>&1; echo "exit $?" >> evidence/T4-remote-off.txt
for i in {1..60}; do c=$(hc http://127.0.0.1:30141/api/home); [ "$c" = 200 ] && break; sleep 2; done
tail -n +$((n0+1)) $LOG > evidence/T4-start-log.txt
$PA remote status > evidence/T4-status.txt 2>&1
{ U=https://$TSN:30141
  echo "local /api/home no pw: $c"
  echo "ts.net /api/home no pw: $(hc $U/api/home)"
  echo "ts.net / no pw:         $(hc $U/)"
  echo "ts.net / body: $(curl -s -m 8 $U/ | head -c 60)"
  echo "IP Host via serve /api/home no pw: $(hc -H "Host: $TSIP:30141" $U/api/home)"
  echo "IP Host via serve / no pw:         $(hc -H "Host: $TSIP:30141" $U/)"
  echo "http://TSIP:30141 no pw (plain, info only): $(hc http://$TSIP:30141/api/home)"
} > evidence/T4-http.txt 2>&1
cat evidence/T4-*.txt
grep -c 'gets Pi Web WITHOUT a password once access is off: Pi Web lets IP addresses through' evidence/T4-remote-off.txt
grep -c 'turn that serve off: tailscale serve reset' evidence/T4-remote-off.txt
grep -c 'gets Pi Web WITHOUT a password: access from other devices is off, and Pi Web lets IP addresses through' evidence/T4-start-log.txt
grep -c 'turn that serve off: tailscale serve reset' evidence/T4-start-log.txt
grep -c "is allowed as a Host" evidence/T4-start-log.txt                                         # 要 0
grep -c 'access from other devices: off' evidence/T4-status.txt
grep -c 'Pi Web now: listening on 127.0.0.1 only' evidence/T4-status.txt
grep -c 'Pi Web refuses it with 403 "Untrusted request" (access is off, so the name is not allowed)' evidence/T4-status.txt
grep -c "(http://$TSIP:30141) gets Pi Web through it WITHOUT a password. turn that serve off: tailscale serve reset" evidence/T4-status.txt
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION T5 $(date '+%F %T %Z')"
# --- runbook block 13
netstat -an -p tcp | grep -E '\.30157[[:space:]]' | grep LISTEN || echo "30157 free"   # 必須是 free，否則換一個沒人用的埠並記下
$PA port 30157 --restart < /dev/null > evidence/T5-port.txt 2>&1
n0=$(wc -l < $LOG)
$PA remote on --restart < /dev/null > evidence/T5-remote-on.txt 2>&1
LAN=$(ipconfig getifaddr en0 || ipconfig getifaddr en1)
for i in {1..90}; do c=$(hcp http://$LAN:30157/api/home); [ "$c" = 200 ] && break; sleep 2; done
tail -n +$((n0+1)) $LOG > evidence/T5-start-log.txt
{ echo "LAN=$LAN"; lsof -nP -iTCP:30157 -sTCP:LISTEN
  echo "LAN / : $(hc http://$LAN:30157/)"
  echo "LAN /api/home no pw: $(hc http://$LAN:30157/api/home)"
  echo "LAN /api/home with pw: $c"
  echo "tailnet name direct /api/home no pw: $(hc --resolve $TSN:30157:$TSIP http://$TSN:30157/api/home)"
  echo "tailnet name direct /api/home with pw: $(hcp --resolve $TSN:30157:$TSIP http://$TSN:30157/api/home)"
  echo "LAN /api/home wrong pw (last): $(hcbad http://$LAN:30157/api/home)"; } > evidence/T5-http.txt 2>&1
$PA remote status > evidence/T5-status.txt 2>&1
cat evidence/T5-*.txt
grep -c 'another program listens' evidence/T5-remote-on.txt evidence/T5-status.txt
grep -c "after the restart, tailnet devices open: http://$TSN:30157" evidence/T5-remote-on.txt
grep -c "tailnet devices open: http://$TSN:30157" evidence/T5-status.txt
grep -c "this machine's tailnet name is allowed as a Host (PI_WEB_ALLOWED_HOSTS): $TSN" evidence/T5-start-log.txt
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION T6b $(date '+%F %T %Z')"
pgrep -x PiAgent || echo "menu app not running"
screencapture -x evidence/T6b-screen.png || echo "screencapture failed"  # ADAPT: T6b is prose only in the runbook; info only
print -r -- "=== SECTION T9-revert-settings $(date '+%F %T %Z')"
# --- runbook block 14
$PA remote off --restart < /dev/null > evidence/T9-off.txt 2>&1
$PA port 30141 --restart < /dev/null > evidence/T9-port.txt 2>&1
for i in {1..60}; do c=$(hc http://127.0.0.1:30141/); [ "$c" = 200 ] && break; sleep 2; done
{ echo "local 30141 / : $c"; echo "LAN 30157: $(hc http://$LAN:30157/)"
  echo "ts.net 30141 /api/home no pw: $(hc https://$TSN:30141/api/home)"; $PA remote status; } > evidence/T9-after.txt 2>&1
cat evidence/T9-after.txt
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION R-rollback-v0.2.28 $(date '+%F %T %Z')"
# --- runbook block 15
cd "$W"
$PA remote off --no-restart < /dev/null > evidence/R-off.txt 2>&1
for f in pi-agent pi-agent-settings.sh pi-web-start.sh; do install -m 0755 backup-0228/$f $PH/bin/$f; done
shasum -a 256 $PH/bin/pi-agent $PH/bin/pi-agent-settings.sh $PH/bin/pi-web-start.sh > evidence/R-restored.sha256
diff <(awk '{print $1}' evidence/02-backup.sha256) <(awk '{print $1}' evidence/R-restored.sha256) && echo "restored = backup"
cat > evidence/R-expected.sha256 <<'EOF'
d5c43b08374446b49aa6adb3c84678529f0aa289e1f3c80e91576cb2cbec1987
a5e05e943777d0a8a9dc1de1d42943de6fad69c71f9dc9d3bdf78fdb0a374c4e
15ccf8571b3061e962e4cc9bab44b265667182e2dcc8c1440909d67989702acb
EOF
diff evidence/R-expected.sha256 <(awk '{print $1}' evidence/R-restored.sha256) && echo "restored = v0.2.28 (342e479e)"
$PA port 30141 --no-restart < /dev/null; $PA restart; for i in {1..60}; do c=$(hc http://127.0.0.1:30141/); [ "$c" = 200 ] && break; sleep 2; done   # GitHub 預演修正 2：輪詢，不用固定 sleep 5
{ echo "30141 / -> $(hc http://127.0.0.1:30141/)"
  echo "ts.net /api/home no pw -> $(hc https://$TSN:30141/api/home)"
  echo "IP Host via serve /api/home no pw -> $(hc -H "Host: $TSIP:30141" https://$TSN:30141/api/home)"
  $PA remote status; } > evidence/R-after.txt 2>&1; cat evidence/R-after.txt
rm -f "$W/rpw"
cd "$W"  # ADAPT: every section after 2-1 assumes cwd $W (2-1 cds into dl)
print -r -- "=== SECTION END $(date '+%F %T %Z')"
