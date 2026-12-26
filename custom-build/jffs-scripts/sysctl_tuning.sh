#!/bin/sh
# Ajuste seguro de parametros del kernel (/proc/sys) para D-Link DIR-868L (256 MB RAM, kernel 2.6.36)
# - Sin consumo de NVRAM (se ejecuta desde /jffs/scripts/hook_script_init.sh)
# - Seguro para MultiWAN (no fuerza rp_filter estricto) y NAT (no activa tcp_tw_recycle)

set_sys() {
  p="/proc/sys/$1"
  v="$2"
  [ -w "$p" ] && printf '%s\n' "$v" > "$p" 2>/dev/null || true
}

# 1. Buffers de red Gigabit (de 120 KB a 1 MB / ventanas TCP hasta 2 MB)
set_sys net/core/rmem_max 1048576
set_sys net/core/wmem_max 1048576
set_sys net/ipv4/tcp_rmem "4096 87380 2097152"
set_sys net/ipv4/tcp_wmem "4096 65536 2097152"
set_sys net/core/netdev_max_backlog 2500

# 2. Endurecimiento de red seguro (SYN flood, sin redirecciones ICMP)
set_sys net/ipv4/tcp_syncookies 1
set_sys net/ipv4/conf/all/accept_redirects 0
set_sys net/ipv4/conf/default/accept_redirects 0
set_sys net/ipv4/conf/all/send_redirects 0
set_sys net/ipv4/conf/default/send_redirects 0
set_sys net/ipv4/conf/all/accept_source_route 0
set_sys net/ipv4/conf/default/accept_source_route 0
set_sys net/ipv4/icmp_echo_ignore_broadcasts 1
set_sys net/ipv4/icmp_ignore_bogus_error_responses 1

# 3. Limpieza agil de conexiones TCP inactivas
set_sys net/ipv4/tcp_fin_timeout 25
set_sys net/ipv4/tcp_keepalive_time 600
set_sys net/ipv4/tcp_keepalive_intvl 30
set_sys net/ipv4/tcp_keepalive_probes 5

# 4. Estabilidad de memoria y recuperacion ante kernel panic (256 MB RAM)
set_sys vm/min_free_kbytes 8192
set_sys vm/vfs_cache_pressure 100
set_sys kernel/panic 10

logger -t sysctl_tuning "Parametros seguros de kernel aplicados en /proc/sys."
echo "[OK] Tuning seguro de kernel aplicado."
