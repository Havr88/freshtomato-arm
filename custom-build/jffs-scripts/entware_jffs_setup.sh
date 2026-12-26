#!/bin/sh
# Instalador de Entware (armv7sf-k2.6) SIN USB usando /jffs/opt en D-Link DIR-868L (FreshTomato)
# - Aprovecha los ~93 MB libres de /jffs (NAND) con 0 bytes en NVRAM
# - Evite instalar bases de datos o logs continuos en /jffs para preservar la vida util de la NAND
#
# Uso en el router (por SSH):
#   sh /jffs/scripts/entware_jffs_setup.sh

set -e

if [ ! -d /jffs ]; then
  echo "[ERROR] /jffs no esta montado. Active JFFS2 primero." >&2
  exit 1
fi

FREE_KB="$(df -k /jffs | tail -n 1 | awk '{print $4}')"
if [ "${FREE_KB:-0}" -lt 30720 ]; then
  echo "[ERROR] Espacio insuficiente en /jffs (${FREE_KB} KB libres; minimo recomendado 30 MB)." >&2
  exit 1
fi

mkdir -p /jffs/opt /opt
if ! mount | grep -q ' on /opt '; then
  mount -o bind /jffs/opt /opt
fi

if [ ! -x /opt/bin/opkg ]; then
  echo "[INFO] Descargando e instalando Entware armv7sf-k2.6 en /opt (/jffs/opt)..."
  /usr/sbin/curl -fsSL --cacert /etc/ssl/certs/ca-certificates.crt \
    https://bin.entware.net/armv7sf-k2.6/installer/generic.sh -o /tmp/entware_generic.sh
  sh /tmp/entware_generic.sh
  rm -f /tmp/entware_generic.sh
else
  echo "[OK] Entware ya esta instalado en /opt."
fi

# Registrar montaje automatico en /jffs/scripts/hook_script_init.sh
HOOK="/jffs/scripts/hook_script_init.sh"
if [ -f "$HOOK" ] && ! grep -q '/jffs/opt' "$HOOK"; then
  cat << 'EOF' >> "$HOOK"

# Montar Entware desde JFFS2 al iniciar (sin USB)
if [ -d /jffs/opt ] && ! mount | grep -q ' on /opt '; then
  mkdir -p /opt
  mount -o bind /jffs/opt /opt
  [ -x /opt/etc/init.d/rc.unslung ] && /opt/etc/init.d/rc.unslung start
fi
EOF
  echo "[OK] Montaje automatico agregado a $HOOK"
fi

echo "[INFO] Actualizando indice opkg..."
/opt/bin/opkg update
echo ""
echo "[OK] Entware listo en /jffs/opt -> /opt."
echo "     Agregue /opt/bin:/opt/sbin a su PATH o ejecute /opt/bin/opkg install <paquete>."
echo "     Paquetes ligeros sugeridos para JFFS2: opkg install jq htop tcpdump arp-scan bind-dig iperf3"
