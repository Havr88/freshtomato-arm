#!/bin/sh
# Instalador opcional del Dashboard Web moderno en /jffs/www/ (D-Link DIR-868L FreshTomato)
# - Configura HTTPS 8443 (TLS 1.3 PQC + ECDSA P-384) + redireccion 8080 (solo LAN 10.0.0.1)
# - Crea HTTP Basic Auth en /jffs/etc/nginx/htpasswd (chmod 600, 0 bytes en NVRAM)
# - Precomprime activos (.gz) para gzip_static y minimiza uso de NAND
#
# Uso en el router:
#   sh install_dashboard.sh [usuario_web] [contrasena_web]

set -e

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
WEB_USER="${1:-admin}"
WEB_PASS="${2:-}"

if [ ! -d /jffs ]; then
  echo "[ERROR] /jffs no esta montado. Active JFFS2 primero." >&2
  exit 1
fi

if [ -z "$WEB_PASS" ]; then
  printf "Ingrese contrasena para HTTP Basic Auth (%s): " "$WEB_USER"
  stty -echo 2>/dev/null || true
  read -r WEB_PASS
  stty echo 2>/dev/null || true
  echo ""
  if [ -z "$WEB_PASS" ]; then
    echo "[ERROR] La contrasena no puede estar vacia." >&2
    exit 1
  fi
fi

mkdir -p /jffs/www /jffs/etc/nginx /jffs/ssl /tmp/nginx_client /tmp/nginx_fastcgi /tmp/nginx_proxy

# 1. Copiar frontend y API a /jffs/www/
cp -r "$SRC_DIR/www/"* /jffs/www/
cp "$SRC_DIR/nginx/nginx.conf" /jffs/etc/nginx/nginx.conf

# Precomprimir activos estaticos para gzip_static
for f in /jffs/www/assets/*.js /jffs/www/assets/*.css /jffs/www/assets/vendor/*.js /jffs/www/assets/vendor/*.css; do
  [ -f "$f" ] && gzip -9 -kf "$f" 2>/dev/null || true
done

# 2. Generar certificado autofirmado ECDSA P-384 (SHA-384) si no existe
if [ ! -f /jffs/ssl/dashboard.crt ] || [ ! -f /jffs/ssl/dashboard.key ]; then
  echo "[INFO] Generando certificado TLS ECDSA P-384 en /jffs/ssl/..."
  openssl ecparam -name secp384r1 -genkey -noout -out /jffs/ssl/dashboard.key
  openssl req -new -x509 -sha384 -days 1825 \
    -key /jffs/ssl/dashboard.key \
    -out /jffs/ssl/dashboard.crt \
    -subj "/CN=DIR868L-2x2/O=FreshTomato-LAN" \
    -addext "subjectAltName=IP:10.0.0.1,DNS:DIR868L-2x2.local" 2>/dev/null || \
  openssl req -new -x509 -sha384 -days 1825 \
    -key /jffs/ssl/dashboard.key \
    -out /jffs/ssl/dashboard.crt \
    -subj "/CN=DIR868L-2x2/O=FreshTomato-LAN"
  chmod 600 /jffs/ssl/dashboard.key
fi

# 3. Crear archivo HTTP Basic Auth (SHA-512 crypt via openssl)
HASH="$(openssl passwd -6 "$WEB_PASS")"
printf '%s:%s\n' "$WEB_USER" "$HASH" > /jffs/etc/nginx/htpasswd
chmod 600 /jffs/etc/nginx/htpasswd

# 4. Activar Nginx + PHP-FPM en FreshTomato usando overridefile (minimo impacto NVRAM)
nvram set nginx_enable=1
nvram set nginx_php=1
nvram set nginx_docroot=/jffs/www
nvram set nginx_remote=0
nvram set nginx_user=root
nvram set nginx_override=1
nvram set nginx_overridefile=/jffs/etc/nginx/nginx.conf
nvram commit

service nginx restart
echo ""
echo "[OK] Dashboard instalado correctamente."
echo "     Acceda desde LAN en: https://10.0.0.1:8443 (usuario: ${WEB_USER})"
echo "     HTTP http://10.0.0.1:8080 redirige automaticamente a HTTPS 8443."
