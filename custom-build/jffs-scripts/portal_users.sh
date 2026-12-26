#!/bin/sh
# Gestor de usuarios (bcrypt via php-cli) y sesiones temporales del Portal Cautivo
# - Usuarios en /jffs/etc/portal_users.tsv (chmod 600, 0 bytes en NVRAM): USER|BCRYPT_HASH|TTL_HOURS|COMMENT
# - Sesiones activas en /tmp/portal_sessions.tsv (RAM, 0 desgaste NAND): MAC|USER|IP|EXPIRES_TS
#
# Uso (CLI o desde telegram_bot_poll.sh / cron):
#   portal_users.sh list
#   portal_users.sh sessions
#   portal_users.sh add <usuario>|<contrasena>|[horas_sesion_def_8]|[comentario]
#   portal_users.sh del <usuario>
#   portal_users.sh revoke <MAC>
#   portal_users.sh expire

USERS="/jffs/etc/portal_users.tsv"
SESS="/tmp/portal_sessions.tsv"
PHP="/usr/sbin/php-cli"

mkdir -p /jffs/etc
[ -f "$USERS" ] || { : > "$USERS"; chmod 600 "$USERS"; }
[ -f "$SESS" ] || : > "$SESS"

clean_field() {
  printf '%s' "$1" | tr '|\r\n' '   ' | sed 's/^ *//;s/ *$//'
}

CMD="$1"
shift 2>/dev/null || true

case "$CMD" in
  list)
    if [ ! -s "$USERS" ]; then
      echo "Sin usuarios registrados. Use: /user add usuario|clave|8|Invitado"
      exit 0
    fi
    echo "Usuarios del Portal Cautivo:"
    i=0
    while IFS='|' read -r usr _hash hrs comm; do
      [ -z "$usr" ] && continue
      i=$((i + 1))
      echo "${i}. ${usr} | Sesion: ${hrs}h | ${comm}"
    done < "$USERS"
    ;;
  sessions)
    if [ ! -s "$SESS" ]; then
      echo "Sin sesiones activas del portal."
      exit 0
    fi
    NOW="$(date +%s)"
    echo "Sesiones activas del Portal Cautivo:"
    while IFS='|' read -r mac usr ip exp; do
      [ -z "$mac" ] && continue
      REM=$(( (exp - NOW) / 60 ))
      [ "$REM" -lt 0 ] && REM=0
      echo "- ${usr} | ${mac} (${ip}) | Restan: ${REM} min"
    done < "$SESS"
    ;;
  add)
    ARGS="$*"
    USR="$(clean_field "$(printf '%s' "$ARGS" | cut -d'|' -f1)")"
    PWD="$(printf '%s' "$ARGS" | cut -d'|' -f2)"
    HRS="$(clean_field "$(printf '%s' "$ARGS" | cut -d'|' -f3)")"
    COMM="$(clean_field "$(printf '%s' "$ARGS" | cut -d'|' -f4)")"
    [ -z "$HRS" ] && HRS="8"
    [ -z "$COMM" ] && COMM="Invitado"

    if ! echo "$USR" | grep -Eq '^[A-Za-z0-9._-]{3,32}$' || [ -z "$PWD" ]; then
      echo "Uso: /user add usuario|contrasena|[horas]|[comentario]"
      exit 1
    fi
    if ! echo "$HRS" | grep -Eq '^[0-9]{1,4}$'; then
      echo "Error: horas invalidas."
      exit 1
    fi
    if [ ! -x "$PHP" ]; then
      echo "Error: php-cli no disponible para generar hash bcrypt."
      exit 1
    fi
    HASH="$("$PHP" -r 'echo password_hash($argv[1], PASSWORD_BCRYPT);' "$PWD")"
    grep -iv "^${USR}|" "$USERS" > "${USERS}.tmp" 2>/dev/null || true
    mv "${USERS}.tmp" "$USERS"
    echo "${USR}|${HASH}|${HRS}|${COMM}" >> "$USERS"
    chmod 600 "$USERS"
    echo "OK: Usuario '${USR}' guardado (sesion ${HRS}h, hash bcrypt)."
    ;;
  del)
    USR="$(clean_field "$1")"
    [ -z "$USR" ] && { echo "Uso: /user del <usuario>"; exit 1; }
    grep -iv "^${USR}|" "$USERS" > "${USERS}.tmp" 2>/dev/null || true
    mv "${USERS}.tmp" "$USERS"
    chmod 600 "$USERS"
    echo "OK: Usuario '${USR}' eliminado."
    ;;
  revoke)
    MAC="$(printf '%s' "$1" | tr 'a-f-' 'A-F:')"
    [ -z "$MAC" ] && { echo "Uso: /user revoke <MAC>"; exit 1; }
    grep -iv "^${MAC}|" "$SESS" > "${SESS}.tmp" 2>/dev/null || true
    mv "${SESS}.tmp" "$SESS"
    [ -x /jffs/scripts/mac_acl.sh ] && /jffs/scripts/mac_acl.sh apply >/dev/null 2>&1 || true
    echo "OK: Sesion revocada para ${MAC}."
    ;;
  expire)
    [ ! -s "$SESS" ] && exit 0
    NOW="$(date +%s)"
    CHANGED=0
    : > "${SESS}.tmp"
    while IFS='|' read -r mac usr ip exp; do
      [ -z "$mac" ] && continue
      if [ "$exp" -gt "$NOW" ]; then
        echo "${mac}|${usr}|${ip}|${exp}" >> "${SESS}.tmp"
      else
        CHANGED=1
        logger -t portal_users "Sesion expirada: ${usr} (${mac})"
      fi
    done < "$SESS"
    mv "${SESS}.tmp" "$SESS"
    if [ "$CHANGED" -eq 1 ] && [ -x /jffs/scripts/mac_acl.sh ]; then
      /jffs/scripts/mac_acl.sh apply >/dev/null 2>&1 || true
    fi
    ;;
  *)
    echo "Comandos /user:
/user list
/user sessions
/user add usuario|clave|horas|comentario
/user del <usuario>
/user revoke <MAC>"
    ;;
esac
