#!/bin/sh
# Second way to the owner's files and panel when the own domain is broken: the Cloudflare quick tunnel.
# Run as root on the VPS, after vps-domain-setup.sh, vps-tunnel-setup.sh and vps-panel-setup.sh:
#   sh /opt/teletvshare/helper/vps-fallback-setup.sh
# Adds a local-only Caddy site (127.0.0.1:8092) and points the tunnel at it. No port is opened. The helper checks
# the own domain every minute and the Worker switches the links to the tunnel, and back, by itself.
# Undo: restore /etc/caddy/Caddyfile.bak-fallback; put 8090 back in teletvshare-tunnel.service; restart both
set -e
CF=/etc/caddy/Caddyfile
UNIT=/etc/systemd/system/teletvshare-tunnel.service
[ -f "$UNIT" ] || { echo "tunnel is not installed (vps-tunnel-setup.sh) - nothing changed"; exit 1; }
if ! grep -q '^http://:8092 {' $CF; then
  cp $CF $CF.bak-fallback
  cat >> $CF <<'EOF'

# The tunnel's way in (vps-fallback-setup.sh): same routes, local only
http://:8092 {
	bind 127.0.0.1
	@media path /v/* /c/* /t/*
	handle @media {
		reverse_proxy 127.0.0.1:8090 {
			flush_interval -1
		}
	}
	@panel path /panel /panel/*
	handle @panel {
		reverse_proxy 127.0.0.1:8091
	}
	handle {
		respond 404
	}
}
EOF
  caddy validate --config $CF >/dev/null 2>&1 || { cp $CF.bak-fallback $CF; echo "Caddy rejected the new config - restored"; exit 1; }
  systemctl restart caddy
fi
sed -i 's#--url http://127.0.0.1:8090$#--url http://127.0.0.1:8092#' "$UNIT"
systemctl daemon-reload
systemctl restart teletvshare-tunnel teletvshare-helper
sleep 15
H=$(curl -s --max-time 5 http://127.0.0.1:20241/quicktunnel | sed -n 's/.*"hostname":"\([^"]*\)".*/\1/p')
echo "caddy: $(systemctl is-active caddy)  tunnel: $(systemctl is-active teletvshare-tunnel)  helper: $(systemctl is-active teletvshare-helper)  panel: $(systemctl is-active teletvshare-panel)  x-ui: $(systemctl is-active x-ui)"
echo "tunnel file check (403): $(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "https://$H/v/AAAAAAAAAAAAAAAA/x.mp4?sig=0")  panel (200): $(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "https://$H/panel")"
