#!/bin/sh
# Semaforo LED + Housecall de arranque + Detector de caidas de Internet para D-Link DIR-868L
# - Todo el estado transitorio vive en /tmp (RAM) -> 0 escrituras en NAND/JFFS2, 0 bytes en NVRAM
# - Programado cada 5 minutos en cron desde /jffs/scripts/hook_script_init.sh

NOTIFY="/jffs/scripts/telegram_notify.sh"
BOOT_FLAG="/tmp/dir868l_boot_notified"
DOWN_FILE="/tmp/dir868l_wan_down_since"
LED_MANUAL="/tmp/dir868l_led_manual_off"

# 0. Expirar sesiones vencidas del portal cautivo (si existe)
[ -x /jffs/scripts/portal_users.sh ] && /jffs/scripts/portal_users.sh expire >/dev/null 2>&1 || true

# 1. Comprobar conectividad real a Internet (doble objetivo para evitar falsos positivos)
WAN_OK=0
if ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 || ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1; then
  WAN_OK=1
fi

# 2. Leer salud local (temperatura CPU y NVRAM 32 KB)
CPU_TEMP="$(cat /proc/dmu/temperature 2>/dev/null | sed -n 's/.*: *\([0-9]*\).*/\1/p')"
[ -z "$CPU_TEMP" ] && CPU_TEMP=0
USED_NVRAM="$(nvram show 2>/dev/null | awk '{s += length($0) + 1} END {print s + 0}')"
NVRAM_PCT=$((USED_NVRAM * 100 / 32768))

# 3. Control de semaforo LED (salvo apagado manual desde /led off)
ALERT=0
[ "$WAN_OK" -eq 0 ] && ALERT=1
[ "$CPU_TEMP" -ge 80 ] && ALERT=1
[ "$NVRAM_PCT" -ge 92 ] && ALERT=1

if [ ! -f "$LED_MANUAL" ]; then
  if [ "$ALERT" -eq 1 ]; then
    led white off 2>/dev/null || true
    led diag on 2>/dev/null || true
  else
    led diag off 2>/dev/null || true
    led white on 2>/dev/null || true
  fi
fi

# 4. Registro de caidas y restablecimiento de Internet
NOW_TS="$(date +%s)"
NOW_HM="$(date '+%Y-%m-%d %H:%M:%S')"

if [ "$WAN_OK" -eq 0 ]; then
  if [ ! -f "$DOWN_FILE" ]; then
    echo "${NOW_TS}|${NOW_HM}" > "$DOWN_FILE"
    logger -t led_watchdog -p user.warn "Sin conexion a Internet detectada (${NOW_HM})."
  fi
  exit 0
fi

# 5. Internet disponible: si hubo caida previa, notificar duracion exacta
if [ -f "$DOWN_FILE" ]; then
  START_TS="$(cut -d'|' -f1 "$DOWN_FILE")"
  START_HM="$(cut -d'|' -f2 "$DOWN_FILE")"
  rm -f "$DOWN_FILE"
  DIFF=$((NOW_TS - START_TS))
  [ "$DIFF" -lt 0 ] && DIFF=0
  MINS=$((DIFF / 60))
  SECS=$((DIFF % 60))
  WAN_IP="$(nvram get wan_ipaddr 2>/dev/null)"
  MSG="DIR-868L-2x2: Internet RESTABLECIDO tras caida de ${MINS}m ${SECS}s
Inicio: ${START_HM}
Fin: ${NOW_HM}
WAN IP: ${WAN_IP:-N/A}"
  logger -t led_watchdog -p user.notice "$MSG"
  [ -x "$NOTIFY" ] && "$NOTIFY" "$MSG"
fi

# 6. Housecall unico tras cada encendido/reinicio (cuando ya hay Internet)
if [ ! -f "$BOOT_FLAG" ]; then
  WAN_IP="$(nvram get wan_ipaddr 2>/dev/null)"
  UP="$(uptime | sed 's/^ *//')"
  W0_TX="$(wl -i eth1 txchain 2>/dev/null || echo '?')"
  W1_TX="$(wl -i eth2 txchain 2>/dev/null || echo '?')"
  MSG="DIR-868L-2x2 ENCENDIDO y con acceso a Internet
Fecha: ${NOW_HM}
WAN IP: ${WAN_IP:-N/A} | CPU: ${CPU_TEMP} C
NVRAM: ${USED_NVRAM}/32768 B (${NVRAM_PCT}%)
Wi-Fi 2x2: eth1 tx=${W0_TX}, eth2 tx=${W1_TX}
Uptime: ${UP}"
  if [ -x "$NOTIFY" ]; then
    "$NOTIFY" "$MSG"
  fi
  touch "$BOOT_FLAG"
  logger -t led_watchdog "Housecall de inicio ejecutado."
fi
