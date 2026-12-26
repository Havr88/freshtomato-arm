#!/bin/sh
# Desinstalador limpio del Dashboard Web opcional en /jffs/www/
# No afecta scripts de /jffs/scripts/, respaldos ni configuracion Wi-Fi/MAC.

set -e
service nginx stop 2>/dev/null || true
nvram set nginx_enable=0
nvram set nginx_php=0
nvram set nginx_override=0
nvram set nginx_overridefile=""
nvram commit

rm -rf /jffs/www /jffs/etc/nginx /jffs/ssl
echo "[OK] Dashboard Web desinstalado limpiamente."
