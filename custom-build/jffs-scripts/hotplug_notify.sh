#!/bin/sh
# Eventos hotplug reactivos (estilo procd) con notificacion instantanea por Telegram
# Enlazar en NVRAM:
#   script_wanup     -> /jffs/scripts/hotplug_notify.sh wanup
#   script_usbmount  -> /jffs/scripts/hotplug_notify.sh usbmount
#   script_usbumount -> /jffs/scripts/hotplug_notify.sh usbumount

EVENT="${1:-unknown}"
NOTIFY="/jffs/scripts/telegram_notify.sh"
TS="$(date '+%Y-%m-%d %H:%M:%S')"

case "$EVENT" in
  wanup)
    WAN_IP="$(nvram get wan_ipaddr 2>/dev/null)"
    WAN_GW="$(nvram get wan_gateway 2>/dev/null)"
    MSG="DIR-868L-2x2 [Hotplug WAN UP]
Fecha: ${TS}
WAN IP: ${WAN_IP:-N/A} | Gateway: ${WAN_GW:-N/A}"
    logger -t hotplug "$MSG"
    [ -x "$NOTIFY" ] && "$NOTIFY" "$MSG"
    ;;
  usbmount)
    DEVS="$(df -h 2>/dev/null | grep -E '/mnt/|/tmp/mnt/' | awk '{print $6 " (" $2 ", libre " $4 ")"}' | tr '\n' ' ')"
    MSG="DIR-868L-2x2 [Hotplug USB MONTADO]
Fecha: ${TS}
Unidades: ${DEVS:-detectada}"
    logger -t hotplug "$MSG"
    [ -x "$NOTIFY" ] && "$NOTIFY" "$MSG"
    ;;
  usbumount)
    MSG="DIR-868L-2x2 [Hotplug USB DESMONTADO]
Fecha: ${TS}"
    logger -t hotplug "$MSG"
    [ -x "$NOTIFY" ] && "$NOTIFY" "$MSG"
    ;;
esac
