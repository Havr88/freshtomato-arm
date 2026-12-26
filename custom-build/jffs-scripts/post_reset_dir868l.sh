#!/bin/sh
# Aprovisionamiento post-reset para D-Link DIR-868L Rev. A1 (FreshTomato)
# - Respeta el limite seguro de NVRAM del CFE (32 KB = 32768 bytes)
# - Configura Wi-Fi 2x2 (mascara 5 = 0b101) para omitir las 2 antenas centrales desconectadas
# - Mantiene los radios Wi-Fi apagados hasta que el usuario defina SSID y WPA2-AES
#
# Prerrequisitos tras un factory reset:
# 1. Activar JFFS en Administration -> JFFS (Enable + Format/Erase) y reiniciar.
# 2. Copiar este script a /jffs/scripts/post_reset_dir868l.sh y ejecutar:
#    sh /jffs/scripts/post_reset_dir868l.sh

set -e

if [ ! -d /jffs ]; then
  echo "[ERROR] /jffs no esta montado. Active JFFS primero."
  exit 1
fi

mkdir -p /jffs/scripts /jffs/backups /jffs/etc /jffs/rstats

TS="$(date +%Y%m%d_%H%M%S)"
nvram show 2>/dev/null | sort > "/jffs/backups/nvram_pre_provision_${TS}.txt"

# 1. Crear monitor de NVRAM (limite seguro 32 KB)
cat << 'EOF' > /jffs/scripts/nvram_guard.sh
#!/bin/sh
LIMIT=32768
WARN_PCT=90
USED="$(nvram show 2>/dev/null | awk '{s += length($0) + 1} END {print s + 0}')"
PCT=$((USED * 100 / LIMIT))
if [ "$PCT" -ge "$WARN_PCT" ]; then
  logger -t nvram_guard -p user.warn "ALERTA NVRAM alta: ${USED}/${LIMIT} bytes (${PCT}%)."
else
  logger -t nvram_guard -p user.info "NVRAM saludable: ${USED}/${LIMIT} bytes (${PCT}%)."
fi
EOF
chmod +x /jffs/scripts/nvram_guard.sh

# 2. Crear respaldo incremental JFFS2 (max 5 archivos, solo escribe si NVRAM cambia)
cat << 'EOF' > /jffs/scripts/jffs_backup_rotate.sh
#!/bin/sh
BACKUP_DIR="/jffs/backups"
MAX_BACKUPS=5
TMP_DUMP="/tmp/nvram_current.tmp"
HASH_FILE="$BACKUP_DIR/.last_nvram.md5"
mkdir -p "$BACKUP_DIR"
nvram show 2>/dev/null | sort > "$TMP_DUMP"
CUR_MD5="$(md5sum "$TMP_DUMP" | awk '{print $1}')"
OLD_MD5="$(cat "$HASH_FILE" 2>/dev/null || true)"
if [ "$CUR_MD5" = "$OLD_MD5" ]; then
  rm -f "$TMP_DUMP"
  exit 0
fi
TS="$(date +%Y%m%d_%H%M%S)"
OUT="$BACKUP_DIR/nvram_auto_${TS}.txt"
mv "$TMP_DUMP" "$OUT"
echo "$CUR_MD5" > "$HASH_FILE"
CNT=0
for f in $(ls -1t "$BACKUP_DIR"/nvram_auto_*.txt 2>/dev/null); do
  CNT=$((CNT + 1))
  [ "$CNT" -gt "$MAX_BACKUPS" ] && rm -f "$f"
done
logger -t jffs_backup "Respaldo guardado en $OUT (MD5: $CUR_MD5)."
EOF
chmod +x /jffs/scripts/jffs_backup_rotate.sh

# 3. Crear panel rapido de salud JFFS2/NVRAM/Wi-Fi
cat << 'EOF' > /jffs/scripts/jffs_health.sh
#!/bin/sh
echo "=== SALUD D-LINK DIR-868L (FreshTomato) ==="
echo "Fecha    : $(date)"
echo "CPU Temp : $(cat /proc/dmu/temperature 2>/dev/null || echo N/A)"
df -h /jffs | tail -n 1
echo "NAND bad blocks: $(dmesg | grep -c 'Bad eraseblock')"
USED="$(nvram show 2>/dev/null | awk '{s += length($0) + 1} END {print s + 0}')"
echo "NVRAM: ${USED} / 32768 bytes ($((USED * 100 / 32768))%)"
for iface in eth1 eth2; do
  wl -i "$iface" revinfo >/dev/null 2>&1 && echo "$iface: txchain=$(wl -i $iface txchain) rxchain=$(wl -i $iface rxchain) radio=$(wl -i $iface radio)"
done
cru l
EOF
chmod +x /jffs/scripts/jffs_health.sh

# 4. Crear hook de inicio en JFFS (cron + refuerzo 2x2 en eth1 y eth2)
cat << 'EOF' > /jffs/scripts/hook_script_init.sh
#!/bin/sh
cru a nvram_guard "0 */6 * * * /jffs/scripts/nvram_guard.sh"
cru a jffs_backup "0 4 * * 0 /jffs/scripts/jffs_backup_rotate.sh"

for iface in eth1 eth2; do
  if wl -i "$iface" revinfo >/dev/null 2>&1; then
    cur_tx="$(wl -i "$iface" txchain 2>/dev/null)"
    cur_rx="$(wl -i "$iface" rxchain 2>/dev/null)"
    if [ "$cur_tx" != "5" ] || [ "$cur_rx" != "5" ]; then
      was_up=0
      wl -i "$iface" isup 2>/dev/null | grep -q '^1$' && was_up=1
      wl -i "$iface" down 2>/dev/null || true
      wl -i "$iface" txchain 5 2>/dev/null || true
      wl -i "$iface" rxchain 5 2>/dev/null || true
      [ "$was_up" -eq 1 ] && wl -i "$iface" up 2>/dev/null || true
      logger -t wifi_2x2 "Aplicada mascara 5 (0b101) en $iface"
    fi
  fi
done
EOF
chmod +x /jffs/scripts/hook_script_init.sh

# 3. Limpiar variables vacias de subsistemas opcionales (nunca toca hardware/CFE)
OPTIONAL_PREFIXES="^(vpn_|pptp_|tor_|adblock_|snmp_|cifs|nfs_|bt_|mysql_|nginx_|nocat_|tinc_|wg_|ddnsx|upnp_|rstats_|cstats_|mwan_|qos_|bwlimit_|sch_|ftp_|smbd_|media_|usb_)"
PROTECTED_PREFIXES="^(board|clkfreq|sdram|et[0-9]|il[0-9]|pci/|0:|1:|2:|wl|lan_|wan_|http_|sshd_|vlan|port|boot_|os_|model|t_model|nvram_|cfe)"

for var in $(nvram show 2>/dev/null | grep '=$' | awk -F= '{print $1}' | grep -E "$OPTIONAL_PREFIXES" | grep -Ev "$PROTECTED_PREFIXES"); do
  nvram unset "$var"
done

# 4. Ajustes Wi-Fi 2x2 (antena central cadena 1 deshabilitada; radios apagados)
nvram set wl0_txchain=5
nvram set wl0_rxchain=5
nvram set wl1_txchain=5
nvram set wl1_rxchain=5
nvram set wl0_radio=0
nvram set wl1_radio=0
nvram set wl0_nbw=20
nvram set wl0_chanspec=6
nvram set wl0_nctrlsb=none
nvram set wl0_txbf=0
nvram set wl0_itxbf=0
nvram set wl1_txbf=0
nvram set wl1_itxbf=0

# 5. Ajustes de sistema, rendimiento y ahorro de NVRAM
nvram set ctf_disable=0
nvram set tm_tz="VET4"
nvram set ntp_server="0.pool.ntp.org 1.pool.ntp.org"
nvram set rstats_path="/jffs/rstats/"
nvram set usb_enable=0
nvram set usb_usb2=0
nvram set usb_usb3=0
nvram set usb_storage=0
nvram set script_init="[ -x /jffs/scripts/hook_script_init.sh ] && /jffs/scripts/hook_script_init.sh"

nvram commit
/jffs/scripts/hook_script_init.sh
/jffs/scripts/nvram_guard.sh

USED="$(nvram show 2>/dev/null | awk '{s += length($0) + 1} END {print s + 0}')"
echo "[OK] Aprovisionamiento completado. NVRAM usada: ${USED} / 32768 bytes."
echo "[INFO] Reinicie el router para activar CTF y cambios de USB."
echo "[INFO] Configure SSID y WPA2-Personal (AES) antes de encender los radios Wi-Fi."
