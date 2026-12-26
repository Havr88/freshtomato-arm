#!/bin/sh
# Control de acceso a Internet por MAC (cable + Wi-Fi) + IP estatica/dinamica + directorio en JFFS2
# 0 bytes en NVRAM para la lista de dispositivos (almacenada en /jffs/etc/mac_registry.tsv)
#
# Formato de /jffs/etc/mac_registry.tsv (delimitado por '|'):
#   MAC|STATUS|IP_MODE|STATIC_IP|PERSON|COMMENT
#
# Uso (CLI o desde telegram_bot_poll.sh):
#   mac_acl.sh list
#   mac_acl.sh scan
#   mac_acl.sh get <MAC>
#   mac_acl.sh add <MAC>|<persona>|<comentario>|[dhcp|10.0.0.X]
#   mac_acl.sh edit <MAC>|<persona>|<comentario>|[dhcp|10.0.0.X]
#   mac_acl.sh allow <MAC>
#   mac_acl.sh block <MAC>
#   mac_acl.sh del <MAC>
#   mac_acl.sh mode [strict|monitor]
#   mac_acl.sh apply

REG="/jffs/etc/mac_registry.tsv"
CONF="/jffs/etc/mac_acl.conf"
DNSMASQ_STATIC="/jffs/etc/dnsmasq.static.conf"
CHAIN="MAC_ACCESS_CTRL"

mkdir -p /jffs/etc
[ -f "$REG" ] || : > "$REG"
[ -f "$CONF" ] || echo 'MODE="monitor"' > "$CONF"
# shellcheck disable=SC1090
. "$CONF"
[ -z "$MODE" ] && MODE="monitor"

norm_mac() {
  printf '%s' "$1" | tr 'a-f-' 'A-F:' | tr -d ' \r\n'
}

valid_mac() {
  echo "$1" | grep -Eq '^([0-9A-F]{2}:){5}[0-9A-F]{2}$'
}

valid_ip() {
  echo "$1" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$'
}

is_rand_mac() {
  echo "$1" | grep -Eq '^[0-9A-F][26AE]:'
}

clean_field() {
  printf '%s' "$1" | tr '|\r\n' '   ' | sed 's/^ *//;s/ *$//'
}

apply_rules() {
  # 1) Generar /jffs/etc/dnsmasq.static.conf para IPs estaticas opcionales
  : > "$DNSMASQ_STATIC"
  while IFS='|' read -r mac st ipm sip person comment; do
    [ -z "$mac" ] && continue
    safe_name="$(printf '%s' "$person" | tr ' ' '-' | tr -cd 'A-Za-z0-9_-' | cut -c1-24)"
    if [ "$ipm" = "static" ] && valid_ip "$sip"; then
      if [ -n "$safe_name" ]; then
        echo "dhcp-host=${mac},${sip},${safe_name}" >> "$DNSMASQ_STATIC"
      else
        echo "dhcp-host=${mac},${sip}" >> "$DNSMASQ_STATIC"
      fi
    fi
  done < "$REG"

  # 2) Aplicar cadena iptables FORWARD para trafico LAN (br0) -> WAN (cable y Wi-Fi)
  iptables -N "$CHAIN" 2>/dev/null || true
  iptables -F "$CHAIN"
  iptables -D FORWARD -i br0 ! -o br0 -j "$CHAIN" 2>/dev/null || true
  iptables -I FORWARD 1 -i br0 ! -o br0 -j "$CHAIN"

  # Limpiar redireccion HTTP previa del portal cautivo
  iptables -t nat -D PREROUTING -i br0 -p tcp --dport 80 -j PORTAL_REDIRECT 2>/dev/null || true
  iptables -t nat -F PORTAL_REDIRECT 2>/dev/null || true
  iptables -t nat -X PORTAL_REDIRECT 2>/dev/null || true

  iptables -A "$CHAIN" -m state --state ESTABLISHED,RELATED -j RETURN
  while IFS='|' read -r mac st ipm sip person comment; do
    [ -z "$mac" ] && continue
    if [ "$st" = "allow" ]; then
      iptables -A "$CHAIN" -m mac --mac-source "$mac" -j RETURN
    elif [ "$st" = "block" ]; then
      iptables -A "$CHAIN" -m mac --mac-source "$mac" -j DROP
    fi
  done < "$REG"

  # Permitir sesiones activas autenticadas por usuario/contrasena en /tmp/portal_sessions.tsv
  SESS="/tmp/portal_sessions.tsv"
  if [ -s "$SESS" ]; then
    NOW="$(date +%s)"
    while IFS='|' read -r smac _usr _ip sexp; do
      [ -z "$smac" ] && continue
      if [ "${sexp:-0}" -gt "$NOW" ]; then
        iptables -A "$CHAIN" -m mac --mac-source "$smac" -j RETURN
      fi
    done < "$SESS"
  fi

  if [ "$MODE" = "strict" ]; then
    iptables -A "$CHAIN" -j DROP
    # Redirigir HTTP (puerto 80) de clientes no autorizados al portal 10.0.0.1:8088
    if [ -f /jffs/www/portal/index.html ]; then
      LAN_IP="$(nvram get lan_ipaddr 2>/dev/null || echo 10.0.0.1)"
      iptables -t nat -N PORTAL_REDIRECT 2>/dev/null || true
      iptables -t nat -A PORTAL_REDIRECT -d "$LAN_IP" -j RETURN
      while IFS='|' read -r mac st _rest; do
        [ "$st" = "allow" ] && iptables -t nat -A PORTAL_REDIRECT -m mac --mac-source "$mac" -j RETURN
      done < "$REG"
      if [ -s "$SESS" ]; then
        NOW="$(date +%s)"
        while IFS='|' read -r smac _usr _ip sexp; do
          [ "${sexp:-0}" -gt "$NOW" ] && iptables -t nat -A PORTAL_REDIRECT -m mac --mac-source "$smac" -j RETURN
        done < "$SESS"
      fi
      iptables -t nat -A PORTAL_REDIRECT -p tcp --dport 80 -j DNAT --to-destination "${LAN_IP}:8088"
      iptables -t nat -I PREROUTING 1 -i br0 -p tcp --dport 80 -j PORTAL_REDIRECT
    fi
  else
    iptables -A "$CHAIN" -j RETURN
  fi

  killall -HUP dnsmasq 2>/dev/null || true
  logger -t mac_acl "Reglas aplicadas (modo=${MODE})."
}

CMD="$1"
shift 2>/dev/null || true

case "$CMD" in
  apply)
    apply_rules
    echo "Reglas MAC aplicadas (modo: ${MODE})."
    ;;
  mode)
    NEW_MODE="$1"
    if [ -z "$NEW_MODE" ]; then
      echo "Modo actual: ${MODE} (use: /mac mode strict o /mac mode monitor)"
      exit 0
    fi
    if [ "$NEW_MODE" != "strict" ] && [ "$NEW_MODE" != "monitor" ]; then
      echo "Error: modo invalido. Use strict o monitor."
      exit 1
    fi
    echo "MODE=\"${NEW_MODE}\"" > "$CONF"
    MODE="$NEW_MODE"
    apply_rules
    echo "Modo actualizado a: ${MODE}."
    ;;
  list)
    if [ ! -s "$REG" ]; then
      echo "Registro vacio (modo: ${MODE}). Use /mac add MAC|Persona|Ubicacion|dhcp"
      exit 0
    fi
    echo "Registro MAC (modo: ${MODE}):"
    i=0
    while IFS='|' read -r mac st ipm sip person comment; do
      [ -z "$mac" ] && continue
      i=$((i + 1))
      tag="OUI"
      is_rand_mac "$mac" && tag="RAND"
      ipinfo="DHCP"
      [ "$ipm" = "static" ] && ipinfo="Fija:${sip}"
      echo "${i}. ${mac} [${st}|${tag}] ${ipinfo} | ${person} | ${comment}"
    done < "$REG"
    ;;
  get)
    MAC="$(norm_mac "$1")"
    if ! valid_mac "$MAC"; then
      echo "MAC invalida. Formato: AA:BB:CC:DD:EE:FF"
      exit 1
    fi
    ENTRY="$(grep -i "^${MAC}|" "$REG" | head -n 1)"
    MAC_LC="$(printf '%s' "$MAC" | tr 'A-F' 'a-f')"
    LEASE_IP="$(awk -v m="$MAC_LC" 'tolower($2)==m {print $3 " (host:" $4 ")"}' /var/lib/misc/dnsmasq.leases 2>/dev/null | head -n 1)"
    ARP_IP="$(awk -v m="$MAC_LC" 'tolower($4)==m {print $1 " (flags:" $3 ")"}' /proc/net/arp 2>/dev/null | head -n 1)"
    RTYPE="Fisica (OUI)"
    is_rand_mac "$MAC" && RTYPE="ALEATORIA (IEEE 802)"
    echo "Consulta MAC: ${MAC}"
    echo "Tipo MAC: ${RTYPE}"
    if [ -n "$ENTRY" ]; then
      IFS='|' read -r _m st ipm sip person comment << EOF
$ENTRY
EOF
      echo "Estado: ${st} | IP config: ${ipm} (${sip})"
      echo "Persona: ${person}"
      echo "Comentario: ${comment}"
    else
      echo "Estado: NO REGISTRADA (bloqueada en modo strict)"
    fi
    echo "DHCP activo: ${LEASE_IP:-ninguno}"
    echo "ARP en red: ${ARP_IP:-inactivo}"
    ;;
  scan)
    echo "Clientes detectados (DHCP/ARP) | Modo: ${MODE}"
    awk 'NR>1 && $4 != "00:00:00:00:00:00" {print toupper($4) " " $1}' /proc/net/arp 2>/dev/null | sort -u | while read -r mac ip; do
      [ -z "$mac" ] && continue
      ENTRY="$(grep -i "^${mac}|" "$REG" | head -n 1)"
      tag="OUI"
      is_rand_mac "$mac" && tag="RAND"
      if [ -n "$ENTRY" ]; then
        st="$(printf '%s' "$ENTRY" | cut -d'|' -f2)"
        per="$(printf '%s' "$ENTRY" | cut -d'|' -f5)"
        echo "${mac} (${ip}) [${st}|${tag}] - ${per}"
      else
        echo "${mac} (${ip}) [NO_REG|${tag}]"
      fi
    done
    ;;
  add|edit)
    ARGS="$*"
    MAC="$(norm_mac "$(printf '%s' "$ARGS" | cut -d'|' -f1)")"
    PERSON="$(clean_field "$(printf '%s' "$ARGS" | cut -d'|' -f2)")"
    COMMENT="$(clean_field "$(printf '%s' "$ARGS" | cut -d'|' -f3)")"
    IPARG="$(clean_field "$(printf '%s' "$ARGS" | cut -d'|' -f4)")"

    if ! valid_mac "$MAC" || [ -z "$PERSON" ]; then
      echo "Uso: /mac ${CMD} AA:BB:CC:DD:EE:FF|Persona|Ubicacion|[dhcp|10.0.0.X]"
      exit 1
    fi
    [ -z "$COMMENT" ] && COMMENT="-"
    if [ -z "$IPARG" ] || [ "$IPARG" = "dhcp" ] || [ "$IPARG" = "-" ]; then
      IP_MODE="dhcp"
      STATIC_IP="-"
    elif valid_ip "$IPARG"; then
      IP_MODE="static"
      STATIC_IP="$IPARG"
    else
      echo "Error: IP invalida (${IPARG}). Use dhcp o una IPv4 como 10.0.0.20."
      exit 1
    fi

    CUR_ST="allow"
    if grep -iq "^${MAC}|" "$REG"; then
      CUR_ST="$(grep -i "^${MAC}|" "$REG" | head -n 1 | cut -d'|' -f2)"
      grep -iv "^${MAC}|" "$REG" > "${REG}.tmp" || true
      mv "${REG}.tmp" "$REG"
    fi

    echo "${MAC}|${CUR_ST}|${IP_MODE}|${STATIC_IP}|${PERSON}|${COMMENT}" >> "$REG"
    apply_rules
    WARN=""
    is_rand_mac "$MAC" && WARN=" [AVISO: MAC aleatoria]"
    echo "OK (${CMD}): ${MAC} | ${CUR_ST} | ${IP_MODE}:${STATIC_IP} | ${PERSON} | ${COMMENT}${WARN}"
    ;;
  allow|block)
    MAC="$(norm_mac "$1")"
    if ! valid_mac "$MAC"; then
      echo "MAC invalida."
      exit 1
    fi
    if ! grep -iq "^${MAC}|" "$REG"; then
      echo "MAC ${MAC} no registrada. Agreguela primero con /mac add."
      exit 1
    fi
    ENTRY="$(grep -i "^${MAC}|" "$REG" | head -n 1)"
    IFS='|' read -r _m _st ipm sip person comment << EOF
$ENTRY
EOF
    grep -iv "^${MAC}|" "$REG" > "${REG}.tmp" || true
    mv "${REG}.tmp" "$REG"
    echo "${MAC}|${CMD}|${ipm}|${sip}|${person}|${comment}" >> "$REG"
    apply_rules
    echo "OK: ${MAC} (${person}) -> ${CMD}."
    ;;
  del)
    MAC="$(norm_mac "$1")"
    if ! valid_mac "$MAC"; then
      echo "MAC invalida."
      exit 1
    fi
    grep -iv "^${MAC}|" "$REG" > "${REG}.tmp" || true
    mv "${REG}.tmp" "$REG"
    apply_rules
    echo "OK: ${MAC} eliminada del registro."
    ;;
  *)
    echo "Comandos /mac:
/mac list
/mac scan
/mac get <MAC>
/mac add MAC|Persona|Ubicacion|dhcp|10.0.0.X
/mac edit MAC|Persona|Ubicacion|dhcp|10.0.0.X
/mac allow <MAC>
/mac block <MAC>
/mac del <MAC>
/mac mode <strict|monitor>"
    ;;
esac
