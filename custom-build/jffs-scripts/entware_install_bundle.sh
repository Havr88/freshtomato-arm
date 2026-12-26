#!/bin/sh
# Instala el paquete curado de utilidades Entware (armv7sf-k2.6) en /jffs/opt (sin USB)
# Nota: Se omiten php8-cli y openssl-util por defecto porque el firmware dir868l_custom
# ya incluye /usr/sbin/php-cli, /usr/sbin/php-fpm y OpenSSL 3.5.10 (PQC) integrados.
#
# Prerrequisito: haber ejecutado /jffs/scripts/entware_jffs_setup.sh

set -e

OPKG="/opt/bin/opkg"
if [ ! -x "$OPKG" ]; then
  echo "[ERROR] Entware no esta instalado en /opt. Ejecute primero entware_jffs_setup.sh." >&2
  exit 1
fi

"$OPKG" update

# 1) Utilidades esenciales de sistema, red y SSH (ligeras, ideales para /jffs/opt)
CORE_PKGS="jq rsync lsof bash mc wget-ssl openssh-sftp-server file strace fping iftop arp-scan lua"

# 2) Utilidades compatibles con Nginx (htpasswd, FastCGI ligero, analizador de logs)
NGINX_PKGS="apache-utils spawn-fcgi goaccess"

# 3) Interpretes pesados opcionales (descomente solo los que realmente necesite en /jffs)
# OPT_RUNTIMES="python3-light perl"

echo "[INFO] Instalando paquetes esenciales en /jffs/opt..."
"$OPKG" install $CORE_PKGS

echo "[INFO] Instalando utilidades compatibles con Nginx..."
"$OPKG" install $NGINX_PKGS

if [ -n "${OPT_RUNTIMES:-}" ]; then
  echo "[INFO] Instalando interpretes opcionales: $OPT_RUNTIMES"
  "$OPKG" install $OPT_RUNTIMES
fi

echo ""
echo "[OK] Instalacion completada. Espacio restante en /jffs:"
df -h /jffs | tail -n 1
