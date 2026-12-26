#!/bin/sh
# Accion segura del boton fisico WPS/SES (reemplaza el telnetd sin clave en puerto 233)
# - Pulsacion corta (< 5s): alterna LEDs (encendido / apagado manual)
# - Pulsacion larga (>= 5s): ejecuta respaldo incremental NVRAM y notifica por Telegram

SECS="${1:-1}"
LED_MANUAL="/tmp/dir868l_led_manual_off"
NOTIFY="/jffs/scripts/telegram_notify.sh"

if [ "$SECS" -ge 5 ]; then
  led diag on 2>/dev/null || true
  OUT="$(/jffs/scripts/jffs_backup_rotate.sh 2>&1)"
  led diag off 2>/dev/null || true
  [ ! -f "$LED_MANUAL" ] && led white on 2>/dev/null || true
  logger -t button_action "Respaldo manual por boton fisico: $OUT"
  [ -x "$NOTIFY" ] && "$NOTIFY" "DIR-868L-2x2 (Boton fisico): ${OUT}"
else
  if [ -f "$LED_MANUAL" ]; then
    rm -f "$LED_MANUAL"
    led diag off 2>/dev/null || true
    led white on 2>/dev/null || true
    logger -t button_action "LEDs encendidos por boton fisico."
  else
    touch "$LED_MANUAL"
    led white off 2>/dev/null || true
    led diag off 2>/dev/null || true
    logger -t button_action "LEDs apagados (modo manual) por boton fisico."
  fi
fi
