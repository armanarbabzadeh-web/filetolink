#!/bin/sh
# Log each file/panel request on the VPS (journalctl -u caddy), to see which addresses a TV can reach.
# Only the file id is kept from the address: no file name, no signature, no cookies. Run as root:
#   sh /opt/teletvshare/helper/vps-access-log.sh
# Undo: restore /etc/caddy/Caddyfile.bak-log; systemctl restart caddy
set -e
CF=/etc/caddy/Caddyfile
if ! grep -q 'format filter' $CF; then
  cp $CF $CF.bak-log
  awk '{ print } /^http[^ ]* \{$/ {
    print "\tlog {"
    print "\t\tformat filter {"
    print "\t\t\trequest>uri regexp \"^(/[a-z]+/[A-Za-z0-9]+).*\" \"$1\""
    print "\t\t\trequest>headers>Cookie delete"
    print "\t\t\tresp_headers delete"
    print "\t\t}"
    print "\t}"
  }' $CF.bak-log > $CF
  caddy validate --config $CF >/dev/null 2>&1 || { cp $CF.bak-log $CF; echo "Caddy rejected the log settings - restored"; exit 1; }
fi
systemctl restart caddy
sleep 2
echo "caddy: $(systemctl is-active caddy)"
