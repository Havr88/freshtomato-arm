#!/bin/sh
# Control Anti-Hotspot / Anti-Tethering mediante TTL=1 hacia LAN (br0) en tabla mangle
# - Los clientes autorizados conectados directo al DIR-868L navegan normal (reciben TTL=1)
# - Si intentan compartir Internet (hotspot movil / Windows / router secundario), TTL baja a 0 y se descarta
# - Configuracion en /jffs/etc/anti_hotspot.conf (0 bytes en NVRAM)
# - IPs exentas opcionales (1 por linea) en /jffs/etc/anti_hotspot_exempt.txt
#
# Uso: anti_hotspot.sh <on|off|status|apply>

CONF="/jffs/etc/anti_hotspot.conf"
EXEMPT="/jffs/etc/anti_hotspot_exempt.txt"
CHAIN="ANTI_HOTSPOT"

mkdir -p /jffs/etc
[ -f "$CONF" ] || echo 'ENABLED="0"' > "$CONF"
# shellcheck disable=SC1090
. "$CONF"
[ -z "$ENABLED" ] && ENABLED="0"

apply_ttl() {
  # Limpiar reglas previas IPv4 e IPv6
  iptables -t mangle -D POSTROUTING -o br0 -j "$CHAIN" 2>/dev/null || true
  iptables -t mangle -F "$CHAIN" 2>/dev/null || true
  iptables -t mangle -X "$CHAIN" 2>/dev/null || true
  ip6tables -t mangle -D POSTROUTING -o br0 -j "$CHAIN" 2>/dev/null || true
  ip6tables -t mangle -F "$CHAIN" 2>/dev/null || true
  ip6tables -t mangle -X "$CHAIN" 2>/dev/null || true

  if [ "$ENABLED" != "1" ]; then
    logger -t anti_hotspot "Anti-Hotspot (TTL=1) DESACTIVADO."
    return 0
  fi

  modprobe xt_HL 2>/dev/null || true

  iptables -t mangle -N "$CHAIN"
  if [ -f "$EXEMPT" ]; then
    while read -r ip; do
      [ -z "$ip" ] && continue
      case "$ip" in \#*) continue ;; esac
      iptables -t mangle -A "$CHAIN" -d "$ip" -j RETURN 2>/dev/null || true
    done < "$EXEMPT"
  fi
  # No tocar trafico originado por el propio router (10.0.0.1); solo trafico reenviado hacia LAN
  LAN_IP="$(nvram get lan_ipaddr 2>/dev/null || echo 10.0.0.1)"
  iptables -t mangle -A "$CHAIN" -s "$LAN_IP" -j RETURN
  iptables -t mangle -A "$CHAIN" -j TTL --ttl-set 1
  iptables -t mangle -I POSTROUTING 1 -o br0 -j "$CHAIN"

  # IPv6 Hop Limit = 1 (si ip6tables soporta HL)
  if ip6tables -t mangle -N "$CHAIN" 2>/dev/null; then
    ip6tables -t mangle -A "$CHAIN" -j HL --hl-set 1 2>/dev/null && \
    ip6tables -t mangle -I POSTROUTING 1 -o br0 -j "$CHAIN" 2>/dev/null || true
  fi

  logger -t anti_hotspot "Anti-Hotspot (TTL=1 hacia br0) ACTIVADO."
}

case "$1" in
  on)
    echo 'ENABLED="1"' > "$CONF"
    ENABLED="1"
    apply_ttl
    echo "Anti-Hotspot ACTIVADO (TTL=1 hacia br0 en mangle POSTROUTING)."
    ;;
  off)
    echo 'ENABLED="0"' > "$CONF"
    ENABLED="0"
    apply_ttl
    echo "Anti-Hotspot DESACTIVADO."
    ;;
  apply)
    apply_ttl
    echo "Anti-Hotspot aplicado (ENABLED=${ENABLED})."
    ;;
  status|"")
    CNT="$(iptables -t mangle -L "$CHAIN" -n 2>/dev/null | grep -c 'TTL set to 1' || echo 0)"
    echo "Anti-Hotspot (TTL=1): ENABLED=${ENABLED} | Regla mangle activa: ${CNT}"
    ;;
  *)
    echo "Uso: anti_hotspot.sh <on|off|status|apply>"
    exit 1
    ;;
esac
