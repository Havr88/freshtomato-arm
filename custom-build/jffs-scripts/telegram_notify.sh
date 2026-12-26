#!/bin/sh
# Envio de notificaciones a Telegram para FreshTomato (BusyBox ash)
# Configuracion en /jffs/etc/telegram.conf (chmod 600, 0 bytes en NVRAM):
#   BOT_TOKEN="123456789:AA..."
#   CHAT_ID="987654321"
#
# Uso: /jffs/scripts/telegram_notify.sh "Mensaje de alerta"

CONF="/jffs/etc/telegram.conf"
MSG="$1"

[ -z "$MSG" ] && exit 1
[ ! -f "$CONF" ] && exit 0

# shellcheck disable=SC1090
. "$CONF"

[ -z "$BOT_TOKEN" ] || [ -z "$CHAT_ID" ] && exit 0

CURL_BIN="/usr/sbin/curl"
[ -x "$CURL_BIN" ] || CURL_BIN="$(command -v curl 2>/dev/null || true)"
[ -z "$CURL_BIN" ] && { logger -t telegram "curl no disponible"; exit 1; }

"$CURL_BIN" -fsS --max-time 10 \
  --cacert /etc/ssl/certs/ca-certificates.crt \
  -X POST "https://api.telegram.org/bot${BOT_TOKEN}/sendMessage" \
  --data-urlencode "chat_id=${CHAT_ID}" \
  --data-urlencode "text=${MSG}" \
  >/dev/null 2>&1 || logger -t telegram "Error al enviar mensaje a Telegram"
