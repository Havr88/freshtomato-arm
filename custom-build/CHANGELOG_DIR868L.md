# Changelog — `Havr88/freshtomato-arm` (D-Link DIR-868L Rev. A1)

## v2 (`DIR868L_2x2_PQC_v2`) — 2026-12-25
- **Optimización NVRAM y CTF:** `MWAN_MAX=1`, `BRIDGE_COUNT=2`, `CONNTRACK_TOOL=y`, `NO_UPNP=y`, `NO_BONDING=y`, `NO_DMZ=y`; retirados `EBTABLES=y`, `CTRLD=y`, `MEDIASRV=y` y `USBEXTRAS=y`.
- **Dropbear PQC real:** Parcheado `router/patches/dropbear/101-tomato-specific.patch` (`DROPBEAR_MLKEM768=1`, `DROPBEAR_SNTRUP761=1`, `DROPBEAR_SHA2_512_HMAC=1`) con validación automática en GitHub Actions.
- **Defaults de fábrica (`defaults.c` + `init.c`):** `wl0_nbw=20`, `wl0_chanspec=6`, `wl1_chanspec=149/80`, `wl_dtim=3`, `wl_plcphdr=short`, `wl_obss_coex=1`, `wl_frameburst=on`, `wl_wme=on`, `dnssec_enable=1`, `stubby_proxy=1`, `dns_intcpt=1`, `ne_syncookies=1`, `nf_pptp=0`, `nf_h323=0`, `nf_l7in=0`, `ct_hashsize=4096`, `nf_loopback=1`, `ne_shlimit=1,5,60`, `ipv6_service=native-pd`, `https_enable=1`, `web_css=at-dark`, `usb_enable=0`, `sesx_script` seguro (`button_action.sh`).
- **Limpieza del repositorio:** Podado a `release/src-rt-6.x.4708`, `targets.mak` (solo `dir868l`/`dir868l_custom`) y `.github/workflows/build-dir868l.yml`; retirado Go `1.27.5` de `docker/Dockerfile`.
- **Suite `/jffs` y Dashboard opcional:** Motor Híbrido FastPath JSON (`router_kb.json` + `php-cli`/`jq`), control MAC cable+Wi-Fi (`mac_acl.sh`), Anti-Hotspot `TTL=1` (`anti_hotspot.sh`), semáforo LED + *housecall* + detector de caídas (`led_watchdog.sh`), eventos *hotplug* (`hotplug_notify.sh`), Entware sin USB (`/jffs/opt`) y Dashboard Web offline-first (`web-dashboard/`).

## v1 (`DIR868L_2x2_PQC`) — 2026-12-25
- Creación del *fork* `Havr88/freshtomato-arm`, objetivo inicial `dir868l_custom`, inyección 2x2 (`txchain=5`/`rxchain=5`) en `router/rc/init.c`, portal cautivo ES-419 (`nocat-splash-es.html`) y primera compilación `.trx` flasheada y validada en hardware real.
