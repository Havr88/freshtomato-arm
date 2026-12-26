#!/usr/bin/env bash
# Parchea freshtomato-arm para integrar de fabrica las configuraciones del D-Link DIR-868L Rev. A1:
# 1) defaults.c: metadata (DIR868L-2x2), lan_ipaddr=10.0.0.1, CTF, VET4, JFFS2, rstats, Wi-Fi seguro (apagado, 20 MHz, sin txbf)
# 2) router/rc/init.c (case MODEL_DIR868L): mascara 2x2 obligatoria (wl0/wl1 txchain=5 rxchain=5)
# 3) router/dropbear/src/default_options.h: cifrado postcuantico (ML-KEM-768, sntrup761) + SHA2-512 HMAC
# 4) router/nocat/htdocs/splash.html: portal cautivo mobile-first en espanol latinoamericano con bloqueo de MAC aleatoria
#
# Uso: ./apply_dir868l_defaults.sh /ruta/a/freshtomato-arm

set -euo pipefail

REPO_DIR="${1:-.}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

DEFAULTS_FILE="$(find "$REPO_DIR/release" -path '*/router/shared/defaults.c' | head -n 1)"
INIT_FILE="$(find "$REPO_DIR/release" -path '*/router/rc/init.c' | head -n 1)"
DROPBEAR_OPTS="$(find "$REPO_DIR/release" -path '*/router/dropbear/src/default_options.h' | head -n 1)"
NOCAT_SPLASH_DST="$(find "$REPO_DIR/release" -path '*/router/nocat/htdocs/splash.html' | head -n 1)"

if [ -z "$DEFAULTS_FILE" ] || [ ! -f "$DEFAULTS_FILE" ]; then
  echo "[ERROR] No se encontro router/shared/defaults.c en $REPO_DIR/release" >&2
  exit 1
fi

echo "[1/4] Parcheando defaults.c: $DEFAULTS_FILE"
python3 - "$DEFAULTS_FILE" << 'PYEOF'
import re, sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    text = f.read()

replacements = {
    "router_name": "DIR868L-2x2",
    "wan_hostname": "DIR868L-2x2",
    "lan_ipaddr": "10.0.0.1",
    "dhcp_lease": "1440",
    "sshd_eas": "1",
    "https_enable": "1",
    "web_css": "at-dark",
    "sesx_script": "[ -x /jffs/scripts/button_action.sh ] && /jffs/scripts/button_action.sh $1",
    "ctf_disable": "0",
    "tm_tz": "VET4",
    "ntp_server": "0.pool.ntp.org 1.pool.ntp.org",
    "jffs2_on": "1",
    "rstats_path": "/jffs/rstats/",
    "usb_enable": "0",
    "nf_pptp": "0",
    "nf_h323": "0",
    "nf_l7in": "0",
    "ct_hashsize": "4096",
    "nf_loopback": "1",
    "ne_shlimit": "1,5,60",
    "dnssec_enable": "1",
    "stubby_proxy": "1",
    "dns_intcpt": "1",
    "dnsmasq_q": "1",
    "ne_syncookies": "1",
    "ipv6_service": "native-pd",
    "wl_radio": "0",
    "wl_nbw": "20",
    "wl_dtim": "3",
    "wl_plcphdr": "short",
    "wl_obss_coex": "1",
    "wl_frameburst": "on",
    "wl_wme": "on",
    "wl_txpwr": "0",
    "wl_txbf": "0",
    "wl_itxbf": "0",
}

for key, new_val in replacements.items():
    pattern = re.compile(r'(\{\s*"' + re.escape(key) + r'"\s*,\s*")([^"]*)(")')
    if pattern.search(text):
        text, _ = pattern.subn(rf'\g<1>{new_val}\g<3>', text, count=1)
        print(f"  [OK] {key} = {new_val}")
    else:
        print(f"  [AVISO] Clave no encontrada en defaults.c: {key}")

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

if [ -n "$INIT_FILE" ] && [ -f "$INIT_FILE" ]; then
  echo "[2/4] Inyectando mascara 2x2 (txchain=5, rxchain=5) en case MODEL_DIR868L de init.c..."
  python3 - "$INIT_FILE" << 'PYEOF'
import sys

path = sys.argv[1]
with open(path, "r", encoding="utf-8", errors="replace") as f:
    text = f.read()

marker = 'case MODEL_DIR868L:'
injection = '''case MODEL_DIR868L:
		dirty |= check_nv("wl0_txchain", "5");
		dirty |= check_nv("wl0_rxchain", "5");
		dirty |= check_nv("wl1_txchain", "5");
		dirty |= check_nv("wl1_rxchain", "5");
		dirty |= check_nv("wl0_nbw", "20");
		dirty |= check_nv("wl0_chanspec", "6");
		dirty |= check_nv("wl0_nctrlsb", "none");
		dirty |= check_nv("wl1_channel", "149");
		dirty |= check_nv("wl1_chanspec", "149/80");'''

if 'check_nv("wl0_txchain", "5")' in text:
    print("  [OK] Mascara 2x2 ya presente en init.c")
elif marker in text:
    text = text.replace(marker, injection, 1)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    print("  [OK] Mascara 2x2 inyectada en case MODEL_DIR868L de init.c")
else:
    print("  [ERROR] No se encontro 'case MODEL_DIR868L:' en init.c", file=sys.stderr)
    sys.exit(1)
PYEOF
fi

if [ -n "$DROPBEAR_OPTS" ] && [ -f "$DROPBEAR_OPTS" ]; then
  echo "[3/4] Activando Dropbear PQC (ML-KEM-768, sntrup761) y SHA2-512..."
  sed -i 's/^#define DROPBEAR_SHA2_512_HMAC 0/#define DROPBEAR_SHA2_512_HMAC 1/' "$DROPBEAR_OPTS"
  sed -i 's/^#define DROPBEAR_MLKEM768 0/#define DROPBEAR_MLKEM768 1/' "$DROPBEAR_OPTS"
  sed -i 's/^#define DROPBEAR_SNTRUP761 0/#define DROPBEAR_SNTRUP761 1/' "$DROPBEAR_OPTS"
fi

DROPBEAR_PATCH="$(find "$REPO_DIR/release" -path '*/router/patches/dropbear/101-tomato-specific.patch' | head -n 1)"
if [ -n "$DROPBEAR_PATCH" ] && [ -f "$DROPBEAR_PATCH" ]; then
  echo "[3b/4] Parcheando localoptions.h en 101-tomato-specific.patch..."
  sed -i 's/^+#define DROPBEAR_SNTRUP761 0/+#define DROPBEAR_SNTRUP761 1/' "$DROPBEAR_PATCH"
  sed -i 's/^+#define DROPBEAR_MLKEM768 0/+#define DROPBEAR_MLKEM768 1/' "$DROPBEAR_PATCH"
  if ! grep -q 'DROPBEAR_SHA2_512_HMAC' "$DROPBEAR_PATCH"; then
    sed -i 's/^+#define DROPBEAR_MLKEM768 1/+#define DROPBEAR_MLKEM768 1\n+#define DROPBEAR_SHA2_512_HMAC 1/' "$DROPBEAR_PATCH"
    sed -i 's/^@@ -0,0 +1,20 @@/@@ -0,0 +1,21 @@/' "$DROPBEAR_PATCH"
  fi
  grep -E 'DROPBEAR_(SNTRUP761|MLKEM768|SHA2_512_HMAC)' "$DROPBEAR_PATCH" | head -n 5
fi

if [ -n "$NOCAT_SPLASH_DST" ] && [ -f "$SCRIPT_DIR/nocat-splash-es.html" ]; then
  echo "[4/4] Aplicando portal cautivo NoCatSplash ES-419 en: $NOCAT_SPLASH_DST"
  cp "$SCRIPT_DIR/nocat-splash-es.html" "$NOCAT_SPLASH_DST"
fi

echo ""
echo "[INFO] Resumen de parches aplicados (git diff --stat):"
git -C "$REPO_DIR" diff --stat | head -n 30
