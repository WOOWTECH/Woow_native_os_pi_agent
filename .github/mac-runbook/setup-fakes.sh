#!/bin/bash
# Run with sudo. Builds the stand-ins for Tailscale on a GitHub macOS runner (see holder.mjs, tailscale-stub.sh).
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"; OUT="$1"; RUN_USER="$2"; NODE="$3"
TSN=mymac.tailb7a69b.ts.net; TSIP=127.0.0.2; F=/private/var/root/rehearsal-fakes
mkdir -p "$F" "$OUT"; chmod 700 "$F"
{ echo "== tailscale on PATH before (must be none): $(sudo -u "$RUN_USER" -i command -v tailscale || echo none)"
  [ ! -e /Applications/Tailscale.app ] || { echo "a real Tailscale.app exists on this runner; stop"; exit 1; }
  mkdir -p /Applications/Tailscale.app/Contents/MacOS
  install -m 0755 "$D/tailscale-stub.sh" /Applications/Tailscale.app/Contents/MacOS/Tailscale
  : > /private/tmp/ts-stub-calls.log; chmod 666 /private/tmp/ts-stub-calls.log
  echo "== stub CLI installed at the app path"
  /sbin/ifconfig lo0 alias $TSIP up; /sbin/ifconfig lo0 | grep "inet $TSIP"
  grep -q " $TSN\$" /etc/hosts || echo "$TSIP $TSN" >> /etc/hosts
  dscacheutil -flushcache; killall -HUP mDNSResponder 2>/dev/null || true
  echo "== /etc/hosts: $(grep " $TSN\$" /etc/hosts)"
  cd "$F"
  cat > ca.cnf <<CNF
[req]
distinguished_name=dn
prompt=no
[dn]
CN=rehearsal stand-in tailscale CA
[v3_ca]
basicConstraints=critical,CA:TRUE
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
[v3_leaf]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:$TSN
CNF
  openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 7 -config ca.cnf -extensions v3_ca 2>/dev/null
  openssl req -new -newkey rsa:2048 -nodes -keyout leaf.key -out leaf.csr -subj "/CN=$TSN" 2>/dev/null
  openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out leaf.pem -days 7 -extfile ca.cnf -extensions v3_leaf 2>/dev/null
  cat leaf.pem ca.pem > chain.pem
  security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain ca.pem
  cp ca.pem "$OUT/standin-ca.pem"
  echo "== stand-in CA trusted in the System keychain"
  : > /private/tmp/holder.log; chmod 644 /private/tmp/holder.log
  nohup "$NODE" "$D/holder.mjs" $TSIP 30141 $TSN "$F/leaf.key" "$F/chain.pem" 30141 /private/tmp/holder.log > /private/tmp/holder.out 2>&1 < /dev/null &
  echo $! > /private/tmp/holder.pid
  for _ in $(seq 1 20); do netstat -an -p tcp | grep -q "$TSIP.30141 .*LISTEN" && break; sleep 0.5; done
  echo "== holder (root) pid $(cat /private/tmp/holder.pid):"; netstat -an -p tcp | grep -E '\.30141[[:space:]]' | grep LISTEN
} 2>&1 | tee "$OUT/fakes-setup.txt"
