#!/bin/sh
# Make Caddy use certbot's certificate for the own domain. Run as root on the VPS, after vps-domain-setup.sh:
#   sh /opt/teletvshare/helper/vps-cert-setup.sh
# Why: when the domain is proxied by Cloudflare (orange cloud), Caddy's own TLS-ALPN challenge can't reach this
# server, so its certificate would never renew. certbot's HTTP challenge (port 80) passes through Cloudflare.
# Cloudflare must let /.well-known/acme-challenge/ through (no country block or bot challenge on that path).
# What it does: copies the certificate for Caddy to read, adds a certbot deploy hook that repeats this after
# every renewal, and switches the tls block of the Caddyfile. Other hooks and services are not touched.
# Undo: restore /etc/caddy/Caddyfile.bak-cert; rm the hook below; systemctl restart caddy
set -e
CF=/etc/caddy/Caddyfile
HOOK=/etc/letsencrypt/renewal-hooks/deploy/teletvshare-caddy.sh
DOMAIN=$(sed -n 's/^https:\/\/\([a-z0-9.-]*\) {$/\1/p' $CF | head -1)
[ -n "$DOMAIN" ] || { echo "own domain not found in $CF - nothing changed"; exit 1; }
LIVE=/etc/letsencrypt/live/$DOMAIN
[ -s "$LIVE/fullchain.pem" ] || { echo "no certbot certificate for the own domain - nothing changed"; exit 1; }
openssl x509 -in "$LIVE/fullchain.pem" -noout -checkend 86400 >/dev/null || { echo "certbot's certificate has expired - nothing changed"; exit 1; }

cat > "$HOOK" <<EOT
#!/bin/sh
# TeleTVShare: give Caddy the renewed certificate (helper/vps-cert-setup.sh)
set -e
[ -z "\$RENEWED_LINEAGE" ] || [ "\$RENEWED_LINEAGE" = "$LIVE" ] || exit 0
install -d -o root -g caddy -m 750 /etc/caddy/tls
install -o root -g caddy -m 640 "$LIVE/fullchain.pem" /etc/caddy/tls/fullchain.pem
install -o root -g caddy -m 640 "$LIVE/privkey.pem" /etc/caddy/tls/privkey.pem
[ "\$1" = "--no-restart" ] || systemctl restart caddy
EOT
chmod 755 "$HOOK"
"$HOOK" --no-restart

if ! grep -q '/etc/caddy/tls/fullchain.pem' $CF; then
  cp $CF $CF.bak-cert
  awk '
    /^\ttls \{$/ && !done { print "\ttls /etc/caddy/tls/fullchain.pem /etc/caddy/tls/privkey.pem"; skip = 1; done = 1; next }
    skip { if (/^\t\}$/) skip = 0; next }
    { print }
  ' $CF.bak-cert > $CF
  grep -q '/etc/caddy/tls/fullchain.pem' $CF && caddy validate --config $CF >/dev/null 2>&1 \
    || { cp $CF.bak-cert $CF; echo "Caddy rejected the new config - restored"; exit 1; }
fi
systemctl restart caddy
sleep 3
if ! systemctl is-active -q caddy && [ -f $CF.bak-cert ]; then cp $CF.bak-cert $CF; systemctl restart caddy; echo "Caddy did not start - restored"; exit 1; fi
echo "caddy: $(systemctl is-active caddy)"
echo | openssl s_client -connect 127.0.0.1:443 -servername "$DOMAIN" 2>/dev/null | openssl x509 -noout -enddate
echo "link check (should be 403): $(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "https://$DOMAIN/v/AAAAAAAAAAAAAAAA/x.mp4?sig=0")"
