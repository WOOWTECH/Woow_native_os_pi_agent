#!/bin/bash
# Stand-in for the Tailscale app's CLI (/Applications/Tailscale.app/Contents/MacOS/Tailscale) on a GitHub runner.
# Read-only subcommands answer like a logged-in node whose MagicDNS name is $TSN and tailnet IP $TSIP, with
# `tailscale serve --https=30141 http://127.0.0.1:30141` in place. Anything else (serve reset/off, up, down, set ...) is
# refused and logged, so the rehearsal proves the runbook never changes tailscale.
TSN=mymac.tailb7a69b.ts.net
TSIP=127.0.0.2
echo "$(date '+%F %T') uid=$(id -u) $*" >> /private/tmp/ts-stub-calls.log
case "$1 $2" in
  "version "*) echo "1.92.3-stub"; echo "  stub for the GitHub rehearsal" ;;
  "ip -4") echo "$TSIP" ;;
  "ip "*) echo "$TSIP" ;;
  "status --json")
    printf '{"Version":"1.92.3-stub","BackendState":"Running","Self":{"HostName":"mymac","DNSName":"%s.","TailscaleIPs":["%s"],"Online":true},"MagicDNSSuffix":"tailb7a69b.ts.net","CurrentTailnet":{"Name":"stub","MagicDNSSuffix":"tailb7a69b.ts.net","MagicDNSEnabled":true}}\n' "$TSN" "$TSIP" ;;
  "status "*|"status") echo "$TSIP  mymac  stub@  macOS  -" ;;
  "serve status")
    echo ""; echo "https://$TSN:30141 (tailnet only)"; echo "|-- / proxy http://127.0.0.1:30141"; echo "" ;;
  *) echo "STUB REFUSED: tailscale $* (the rehearsal must not change tailscale)" | tee -a /private/tmp/ts-stub-calls.log >&2; exit 64 ;;
esac
