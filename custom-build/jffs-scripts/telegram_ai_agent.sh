#!/bin/sh
# Motor Agentico Hibrido JSON para D-Link DIR-868L (FreshTomato)
# - Usa /opt/bin/jq (si Entware esta instalado) o /usr/sbin/php-cli (integrado en firmware) para leer /jffs/etc/router_kb.json y respuestas LLM.
# - Capa 1 (FastPath Cero-LLM): 0 ms, 0 tokens.
# - Capa 2 (LLM): Solo para consultas complejas o forzadas con "! <pregunta>".

CONF="/jffs/etc/ai_agent.conf"
KB_JSON="/jffs/etc/router_kb.json"
KB_TXT="/jffs/etc/router_kb.txt"
RAW_QUERY="$1"

[ -z "$RAW_QUERY" ] && { echo "[FastPath · 0 tokens] Uso: /ask <pregunta> (o /ask ! <pregunta> para forzar IA)"; exit 0; }

FORCE_LLM=0
case "$RAW_QUERY" in
  "!"*) FORCE_LLM=1; QUERY="$(printf '%s' "$RAW_QUERY" | sed 's/^! *//')" ;;
  *) QUERY="$RAW_QUERY" ;;
esac
Q_LC="$(printf '%s' "$QUERY" | tr 'A-Z' 'a-z')"

# Consulta una seccion del JSON usando jq (si existe) o php-cli (nativo en firmware)
kb_query() {
  KEY="$1"
  if [ -f "$KB_JSON" ]; then
    if [ -x /opt/bin/jq ]; then
      /opt/bin/jq -r --arg k "$KEY" '.[$k] | if type=="array" then .[] elif type=="object" then to_entries[] | "\(.key): \(if (.value|type)=="array" then (.value|join(", ")) elif (.value|type)=="object" then (.value|to_entries|map("\(.key)=\(.value)")|join(" | ")) else .value end)" else . end' "$KB_JSON" 2>/dev/null && return 0
    elif [ -x /usr/sbin/php-cli ]; then
      /usr/sbin/php-cli -r '
        $d = json_decode(file_get_contents($argv[1]), true);
        $v = $d[$argv[2]] ?? null;
        if (is_array($v)) {
          $isList = array_keys($v) === range(0, count($v) - 1);
          foreach ($v as $k => $val) {
            if (is_array($val)) {
              $sub = (array_keys($val) === range(0, count($val) - 1))
                ? implode(", ", $val)
                : implode(" | ", array_map(fn($sk,$sv)=>"$sk=$sv", array_keys($val), $val));
              echo ($isList ? "- " : "$k: ") . "$sub\n";
            } else {
              echo ($isList ? "- " : "$k: ") . "$val\n";
            }
          }
        } elseif ($v !== null) { echo "$v\n"; }
      ' "$KB_JSON" "$KEY" 2>/dev/null && return 0
    fi
  fi
  [ -f "$KB_TXT" ] && cat "$KB_TXT"
}

# ============================================================
# CAPA 1: FASTPATH CERO-LLM (0 ms, 0 tokens de IA)
# ============================================================
if [ "$FORCE_LLM" -eq 0 ]; then
  if echo "$Q_LC" | grep -Eq '^(hola|buenas|buen dia|buenos dias|buenas tardes|buenas noches|hey|hi|saludos|que tal)([!?. ]|$)'; then
    echo "[FastPath · 0 tokens] Hola. Soy el asistente JSON del DIR-868L-2x2.
Consultas en 0 tokens: temperatura, nvram, jffs, wifi/antenas, clientes, conntrack, heal, herramientas, seguridad, entware, scripts, rescate o comandos."
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(temp|calor|grados|cpu|carga|uptime)'; then
    TEMP="$(cat /proc/dmu/temperature 2>/dev/null || echo 'CPU: N/A')"
    UP="$(uptime | sed 's/^ *//')"
    T0="$(wl -i eth1 phy_tempsense 2>/dev/null || echo 'apagado')"
    T1="$(wl -i eth2 phy_tempsense 2>/dev/null || echo 'apagado')"
    echo "[FastPath · 0 tokens] Termica y CPU DIR-868L:
${TEMP} | Uptime: ${UP}
eth1 (2.4G): ${T0} | eth2 (5G): ${T1}"
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(nvram|jffs|nand|flash|espacio|memoria|almacenamiento|(^|[^a-z])ram([^a-z]|$))'; then
    USED="$(nvram show 2>/dev/null | awk '{s += length($0) + 1} END {print s + 0}')"
    JFFS="$(df -h /jffs 2>/dev/null | tail -n 1 | awk '{print $3 " usado / " $4 " libre (" $5 ")"}')"
    RAM="$(free | awk '/Mem:/ {printf "%d MB libre / %d MB total", $4/1024, $2/1024}')"
    echo "[FastPath · 0 tokens] Memoria y Flash:
NVRAM (CFE 32KB): ${USED}/32768 B ($((USED * 100 / 32768))%) | Libre: $((32768 - USED)) B
JFFS2: ${JFFS} | RAM: ${RAM}"
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(wifi|wi-fi|antena|cadena|txchain|rxchain|canal|5g|2\.4g|radio)'; then
    W0="eth1 (2.4G): tx=$(wl -i eth1 txchain 2>/dev/null) rx=$(wl -i eth1 rxchain 2>/dev/null) radio=$(wl -i eth1 radio 2>/dev/null) ch=$(wl -i eth1 chanspec 2>/dev/null)"
    W1="eth2 (5G): tx=$(wl -i eth2 txchain 2>/dev/null) rx=$(wl -i eth2 rxchain 2>/dev/null) radio=$(wl -i eth2 radio 2>/dev/null) ch=$(wl -i eth2 chanspec 2>/dev/null)"
    echo "[FastPath · 0 tokens] Wi-Fi 2x2 (en vivo):
${W0}
${W1}"
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(conntrack|guard|trafico|conexiones|top talker|torrent|p2p|flood|sesiones)'; then
    CUR="$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo 0)"
    MAX="$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null || echo 15960)"
    TOP="$(awk '{for(i=1;i<=NF;i++) if($i ~ /^src=10\./){sub(/^src=/,"",$i); c[$i]++; break}} END{for(ip in c) printf "%5d  %s\n", c[ip], ip}' /proc/net/nf_conntrack 2>/dev/null | sort -rn | head -n 5)"
    echo "[FastPath · 0 tokens] Conntrack Guard: ${CUR}/${MAX} ($((CUR * 100 / MAX))%)
${TOP:-Sin sesiones activas.}"
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(cliente|conectado|dispositivo|dhcp|(^|[^a-z])(wan|lan|ip)([^a-z]|$))'; then
    WAN="$(nvram get wan_ipaddr 2>/dev/null)"
    LIST="$(awk '{print "- " $3 " " $4 " (" $2 ")"}' /var/lib/misc/dnsmasq.leases 2>/dev/null | head -n 12)"
    echo "[FastPath · 0 tokens] Red (WAN: ${WAN:-N/A}):
${LIST:-Sin clientes DHCP activos.}"
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(log|error|fallo|aviso|syslog|dmesg)'; then
    echo "[FastPath · 0 tokens] Ultimas 8 lineas syslog:
$(tail -n 8 /var/log/messages 2>/dev/null)"
    exit 0
  fi

  # Consultas estructuradas al JSON KB (0 tokens)
  if echo "$Q_LC" | grep -Eq '(herramienta|binario|instalad|paquete|programa|nginx|php|spawn-fcgi|entware|opkg|firmware|fork)'; then
    echo "[FastPath · 0 tokens · JSON: installed_tools + entware]"
    kb_query installed_tools
    echo "--- Entware ---"
    kb_query entware
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(seguridad|pqc|cifrado|portal|nocat|firewall|ssl|https|ssh|mac aleatoria|secretos)'; then
    echo "[FastPath · 0 tokens · JSON: security]"
    kb_query security
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(script|cron|automatizacion|backup)'; then
    echo "[FastPath · 0 tokens · JSON: scripts]"
    kb_query scripts
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(rescate|cfe|brick|reset|recuperar|flashear|sysctl|kernel|tuning)'; then
    echo "[FastPath · 0 tokens · JSON: recovery]"
    kb_query recovery
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(hardware|modelo|especificacion|particion|mtd|caracteristica|ficha)'; then
    echo "[FastPath · 0 tokens · JSON: router + antennas]"
    kb_query router
    echo "--- Antenas ---"
    kb_query antennas
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(comando|ayuda|help|capacidad|que puedes|que tienes|conocimiento)'; then
    echo "[FastPath · 0 tokens · JSON: commands]"
    kb_query commands
    exit 0
  fi

  if echo "$Q_LC" | grep -Eq '(heal|sanar|reparar|conectividad|ping|dns|latencia|estado|salud|diagnostico|resumen|como esta|todo bien|status)'; then
    GW="$(nvram get wan_gateway 2>/dev/null)"
    GW_OK="FAIL"; [ -n "$GW" ] && ping -c 1 -W 2 "$GW" >/dev/null 2>&1 && GW_OK="OK"
    WAN_OK="FAIL"; ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 && WAN_OK="OK"
    DNS_OK="FAIL"; nslookup example.com 127.0.0.1 >/dev/null 2>&1 && DNS_OK="OK"
    W0_TX="$(wl -i eth1 txchain 2>/dev/null || echo '?')"
    W1_TX="$(wl -i eth2 txchain 2>/dev/null || echo '?')"
    HEALED=""
    if [ "$W0_TX" != "5" ] || [ "$W1_TX" != "5" ]; then
      /jffs/scripts/hook_script_init.sh >/dev/null 2>&1 || true
      HEALED=" | Auto-reparado 2x2"
    fi
    TEMP="$(cat /proc/dmu/temperature 2>/dev/null | tr '\n' ' ')"
    USED="$(nvram show 2>/dev/null | awk '{s += length($0) + 1} END {print s + 0}')"
    JFFS="$(df -h /jffs 2>/dev/null | tail -n 1 | awk '{print $4 " libre (" $5 ")"}')"
    echo "[FastPath · 0 tokens] Diagnostico Cascada:
Gateway (${GW:-N/A}): ${GW_OK} | WAN (1.1.1.1): ${WAN_OK} | DNS local: ${DNS_OK}${HEALED}
${TEMP} | NVRAM: ${USED}/32768 B ($((USED * 100 / 32768))%) | JFFS2: ${JFFS}
Wi-Fi 2x2: eth1 tx=${W0_TX}, eth2 tx=${W1_TX}"
    exit 0
  fi
fi

# ============================================================
# CAPA 2: ESCALACION A LLM (JSON parseado con jq o php-cli)
# ============================================================
if [ ! -f "$CONF" ]; then
  echo "[FastPath · 0 tokens] Consulta fuera de FastPath y LLM no configurado (/jffs/etc/ai_agent.conf)."
  exit 0
fi
# shellcheck disable=SC1090
. "$CONF"
[ -z "$AI_API_KEY" ] && { echo "Falta AI_API_KEY en /jffs/etc/ai_agent.conf."; exit 0; }
[ -z "$AI_PROVIDER" ] && AI_PROVIDER="gemini"
[ -z "$AI_MODEL" ] && AI_MODEL="gemini-2.5-flash"

CURL_BIN="/usr/sbin/curl"
[ -x "$CURL_BIN" ] || CURL_BIN="$(command -v curl 2>/dev/null || true)"
[ -z "$CURL_BIN" ] && { echo "curl no disponible."; exit 1; }

TEMP="$(cat /proc/dmu/temperature 2>/dev/null | tr '\n' ' ')"
USED_NVRAM="$(nvram show 2>/dev/null | awk '{s += length($0) + 1} END {print s + 0}')"
JFFS_FREE="$(df -h /jffs 2>/dev/null | tail -n 1 | awk '{print $4}')"
SYS_CTX="Especialista DIR-868L RevA1 FreshTomato ARM (CFE NVRAM max 32KB, 2x2 txchain=5, JFFS2 96MB). Responde breve en ES-419. Estado: ${TEMP} NVRAM=${USED_NVRAM}/32768 JFFS=${JFFS_FREE}."

if [ -x /usr/sbin/php-cli ]; then
  if [ "$AI_PROVIDER" = "gemini" ]; then
    PAYLOAD="$(/usr/sbin/php-cli -r 'echo json_encode(["contents"=>[["parts"=>[["text"=>$argv[1]."\n\nPregunta: ".$argv[2]]]]],"generationConfig"=>["maxOutputTokens"=>300,"temperature"=>0.2]]);' "$SYS_CTX" "$QUERY")"
    URL="https://generativelanguage.googleapis.com/v1beta/models/${AI_MODEL}:generateContent?key=${AI_API_KEY}"
    RESP="$("$CURL_BIN" -fsS --max-time 25 --cacert /etc/ssl/certs/ca-certificates.crt -H "Content-Type: application/json" -d "$PAYLOAD" "$URL" 2>/dev/null)" || { echo "Error Gemini API."; exit 1; }
    ANS="$(printf '%s' "$RESP" | /usr/sbin/php-cli -r '$j=json_decode(stream_get_contents(STDIN),true); echo $j["candidates"][0]["content"]["parts"][0]["text"] ?? "";')"
  else
    [ -z "$AI_BASE_URL" ] && AI_BASE_URL="https://api.openai.com/v1/chat/completions"
    PAYLOAD="$(/usr/sbin/php-cli -r 'echo json_encode(["model"=>$argv[1],"max_tokens"=>300,"temperature"=>0.2,"messages"=>[["role"=>"system","content"=>$argv[2]],["role"=>"user","content"=>$argv[3]]]]);' "$AI_MODEL" "$SYS_CTX" "$QUERY")"
    RESP="$("$CURL_BIN" -fsS --max-time 25 --cacert /etc/ssl/certs/ca-certificates.crt -H "Content-Type: application/json" -H "Authorization: Bearer ${AI_API_KEY}" -d "$PAYLOAD" "$AI_BASE_URL" 2>/dev/null)" || { echo "Error API IA."; exit 1; }
    ANS="$(printf '%s' "$RESP" | /usr/sbin/php-cli -r '$j=json_decode(stream_get_contents(STDIN),true); echo $j["choices"][0]["message"]["content"] ?? "";')"
  fi
else
  ANS="Se requiere php-cli o jq para consultas LLM."
fi

[ -z "$ANS" ] && ANS="No se pudo interpretar la respuesta de la IA."
printf '[LLM · %s]\n%s\n' "$AI_MODEL" "$ANS" | head -c 3500
