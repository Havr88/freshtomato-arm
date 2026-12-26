#!/bin/sh
# Bot ligero de comandos por Telegram para FreshTomato (BusyBox ash)
# - Solo acepta ordenes del CHAT_ID autorizado en /jffs/etc/telegram.conf
# - Guarda el offset en /tmp/telegram_offset (0 escrituras en NAND/JFFS2)
# - Comandos: /status, /wifi, /clients, /backup, /help

CONF="/jffs/etc/telegram.conf"
OFFSET_FILE="/tmp/telegram_offset"
NOTIFY="/jffs/scripts/telegram_notify.sh"

[ ! -f "$CONF" ] && exit 0
# shellcheck disable=SC1090
. "$CONF"
[ -z "$BOT_TOKEN" ] || [ -z "$CHAT_ID" ] && exit 0

CURL_BIN="/usr/sbin/curl"
[ -x "$CURL_BIN" ] || CURL_BIN="$(command -v curl 2>/dev/null || true)"
[ -z "$CURL_BIN" ] && exit 1

OFFSET="$(cat "$OFFSET_FILE" 2>/dev/null || echo 0)"
RESP="$("$CURL_BIN" -fsS --max-time 10 \
  --cacert /etc/ssl/certs/ca-certificates.crt \
  "https://api.telegram.org/bot${BOT_TOKEN}/getUpdates?offset=${OFFSET}&limit=5" 2>/dev/null)" || exit 0

# Extraer ultimo update_id, chat.id y text de forma segura sin jq
LAST_ID="$(echo "$RESP" | grep -o '"update_id":[0-9]*' | tail -n 1 | cut -d: -f2)"
[ -z "$LAST_ID" ] && exit 0
echo $((LAST_ID + 1)) > "$OFFSET_FILE"

# Verificar que el mensaje provenga del CHAT_ID autorizado
echo "$RESP" | grep -q "\"chat\":{\"id\":${CHAT_ID}" || exit 0

CMD="$(echo "$RESP" | grep -o '"text":"[^"]*"' | tail -n 1 | sed 's/"text":"//;s/"$//')"

case "$CMD" in
  /status|/diag)
    if [ -x /jffs/scripts/jffs_health.sh ]; then
      OUT="$(/jffs/scripts/jffs_health.sh 2>&1)"
      "$NOTIFY" "[FastPath · 0 tokens]
${OUT}"
    else
      "$NOTIFY" "jffs_health.sh no disponible."
    fi
    ;;
  /heal|/diagnose)
    "$NOTIFY" "$(/jffs/scripts/telegram_ai_agent.sh "heal" 2>&1)"
    ;;
  /conntrack|/guard)
    "$NOTIFY" "$(/jffs/scripts/telegram_ai_agent.sh "conntrack" 2>&1)"
    ;;
  /kb)
    if [ -f /jffs/etc/router_kb.txt ]; then
      "$NOTIFY" "$(cat /jffs/etc/router_kb.txt)"
    else
      "$NOTIFY" "Base de conocimiento /jffs/etc/router_kb.txt no encontrada."
    fi
    ;;
  /wifi)
    W0="eth1: tx=$(wl -i eth1 txchain 2>/dev/null) rx=$(wl -i eth1 rxchain 2>/dev/null) radio=$(wl -i eth1 radio 2>/dev/null) ch=$(wl -i eth1 chanspec 2>/dev/null)"
    W1="eth2: tx=$(wl -i eth2 txchain 2>/dev/null) rx=$(wl -i eth2 rxchain 2>/dev/null) radio=$(wl -i eth2 radio 2>/dev/null) ch=$(wl -i eth2 chanspec 2>/dev/null)"
    "$NOTIFY" "[FastPath · 0 tokens] DIR-868L Wi-Fi 2x2
${W0}
${W1}"
    ;;
  /clients|/dhcp)
    REG="/jffs/etc/mac_registry.tsv"
    LEASES="$(awk '{print $3 "|" $4 "|" toupper($2)}' /var/lib/misc/dnsmasq.leases 2>/dev/null | head -n 20)"
    if [ -z "$LEASES" ]; then
      "$NOTIFY" "[FastPath · 0 tokens] Sin clientes DHCP activos."
    else
      OUT="[FastPath · 0 tokens] Clientes DHCP (enriquecidos):"
      for row in $LEASES; do
        ip="$(printf '%s' "$row" | cut -d'|' -f1)"
        hn="$(printf '%s' "$row" | cut -d'|' -f2)"
        mc="$(printf '%s' "$row" | cut -d'|' -f3)"
        priv="No"; echo "$mc" | grep -Eq '^[0-9A-F][26AE]:' && priv="SI"
        reg_info="NoReg"
        if [ -f "$REG" ]; then
          hit="$(grep -i "^${mc}|" "$REG" | head -n 1)"
          [ -n "$hit" ] && reg_info="$(printf '%s' "$hit" | cut -d'|' -f2):$(printf '%s' "$hit" | cut -d'|' -f5)"
        fi
        OUT="${OUT}
- ${hn} (${ip}) ${mc} [Priv:${priv}|${reg_info}]"
      done
      "$NOTIFY" "$OUT"
    fi
    ;;
  /backup)
    OUT="$(/jffs/scripts/jffs_backup_rotate.sh 2>&1)"
    "$NOTIFY" "DIR-868L Respaldo NVRAM:
${OUT}"
    ;;
  /user|/user\ *)
    SUB="$(printf '%s' "$CMD" | sed 's/^\/user *//')"
    if [ -x /jffs/scripts/portal_users.sh ]; then
      if [ -z "$SUB" ]; then
        OUT="$(/jffs/scripts/portal_users.sh help 2>&1)"
      else
        SUB_CMD="$(printf '%s' "$SUB" | awk '{print $1}')"
        SUB_REST="$(printf '%s' "$SUB" | sed 's/^[^ ]* *//')"
        [ "$SUB_CMD" = "$SUB" ] && SUB_REST=""
        OUT="$(/jffs/scripts/portal_users.sh "$SUB_CMD" "$SUB_REST" 2>&1)"
      fi
      "$NOTIFY" "$OUT"
    else
      "$NOTIFY" "portal_users.sh no instalado."
    fi
    ;;
  /hotspot|/hotspot\ *)
    ACT="$(printf '%s' "$CMD" | awk '{print $2}')"
    [ -z "$ACT" ] && ACT="status"
    if [ -x /jffs/scripts/anti_hotspot.sh ]; then
      "$NOTIFY" "[FastPath · 0 tokens] $(/jffs/scripts/anti_hotspot.sh "$ACT" 2>&1)"
    else
      "$NOTIFY" "anti_hotspot.sh no instalado."
    fi
    ;;
  /led|/led\ *)
    ACT="$(printf '%s' "$CMD" | awk '{print $2}')"
    LED_MANUAL="/tmp/dir868l_led_manual_off"
    case "$ACT" in
      on)
        rm -f "$LED_MANUAL"
        led diag off 2>/dev/null || true
        led white on 2>/dev/null || true
        "$NOTIFY" "[FastPath · 0 tokens] LED blanco encendido (semaforo automatico activo)."
        ;;
      off|night)
        touch "$LED_MANUAL"
        led white off 2>/dev/null || true
        led diag off 2>/dev/null || true
        "$NOTIFY" "[FastPath · 0 tokens] LEDs apagados (modo nocturno/manual)."
        ;;
      alert)
        rm -f "$LED_MANUAL"
        led white off 2>/dev/null || true
        led diag on 2>/dev/null || true
        "$NOTIFY" "[FastPath · 0 tokens] LED ambar (diag) encendido."
        ;;
      blink)
        for _i in 1 2 3 4 5; do
          led white off 2>/dev/null; led diag on 2>/dev/null; sleep 1
          led diag off 2>/dev/null; led white on 2>/dev/null; sleep 1
        done
        "$NOTIFY" "[FastPath · 0 tokens] Parpadeo de localizacion completado."
        ;;
      *)
        "$NOTIFY" "Uso: /led on | /led off | /led alert | /led blink"
        ;;
    esac
    ;;
  /ask\ *|/ia\ *)
    Q="$(printf '%s' "$CMD" | sed 's/^\/[a-z]* //')"
    if [ -x /jffs/scripts/telegram_ai_agent.sh ]; then
      ANS="$(/jffs/scripts/telegram_ai_agent.sh "$Q" 2>&1)"
      "$NOTIFY" "IA DIR-868L:
${ANS}"
    else
      "$NOTIFY" "telegram_ai_agent.sh no instalado."
    fi
    ;;
  /mac|/mac\ *)
    SUB="$(printf '%s' "$CMD" | sed 's/^\/mac *//')"
    if [ -x /jffs/scripts/mac_acl.sh ]; then
      if [ -z "$SUB" ]; then
        OUT="$(/jffs/scripts/mac_acl.sh help 2>&1)"
      else
        SUB_CMD="$(printf '%s' "$SUB" | awk '{print $1}')"
        SUB_REST="$(printf '%s' "$SUB" | sed 's/^[^ ]* *//')"
        [ "$SUB_CMD" = "$SUB" ] && SUB_REST=""
        OUT="$(/jffs/scripts/mac_acl.sh "$SUB_CMD" "$SUB_REST" 2>&1)"
      fi
      "$NOTIFY" "$OUT"
    else
      "$NOTIFY" "mac_acl.sh no instalado."
    fi
    ;;
  /help)
    "$NOTIFY" "Comandos DIR-868L (FastPath 0 tokens):
/diag o /status - Diagnostico completo
/wifi - Cadenas 2x2 y radios
/clients - Clientes DHCP activos
/backup - Respaldo incremental NVRAM
/kb - Ficha de hardware y capacidades
/mac - Control Internet por MAC (list, scan, get, add, edit, allow, block, del, mode)
/ask <pregunta> - Motor hibrido (0 tokens en consultas operativas; use '/ask ! <pregunta>' para forzar IA)"
    ;;
  "")
    ;;
  *)
    # Mensajes naturales sin slash pasan directo por el Motor Hibrido (FastPath 0 tokens primero)
    if [ -x /jffs/scripts/telegram_ai_agent.sh ]; then
      ANS="$(/jffs/scripts/telegram_ai_agent.sh "$CMD" 2>&1)"
      "$NOTIFY" "$ANS"
    fi
    ;;
esac
