# Documentación técnica de `custom-build/` — D-Link DIR-868L Rev. A1

## 1. Parches de compilación
- [`apply_dir868l_defaults.sh`](apply_dir868l_defaults.sh): Aplica valores de fábrica en `defaults.c`, fuerza máscara 2x2 (`txchain=5`/`rxchain=5`) y canales óptimos en `router/rc/init.c`, habilita PQC + SHA2-512 en `router/patches/dropbear/101-tomato-specific.patch` y sustituye `router/nocat/htdocs/splash.html`.
- [`nocat-splash-es.html`](nocat-splash-es.html): Portal cautivo *mobile-first* en español latinoamericano con iconos SVG de SO/navegador, telemetría en vivo y bloqueo automático de direcciones MAC aleatorias (regla IEEE 802 `x2`/`x6`/`xA`/`xE`).

## 2. Suite `/jffs` (`jffs-scripts/`) — 0 bytes extra en NVRAM
| Archivo | Propósito |
| :--- | :--- |
| `post_reset_dir868l.sh` | Aprovisionamiento reproducible tras reinicio de fábrica |
| `sysctl_tuning.sh` | Tuning seguro de `/proc/sys` para kernel `2.6.36` y 256 MB RAM |
| `mac_acl.sh` | Lista blanca MAC (cable + Wi-Fi) vía `iptables`, sesiones del portal, redirección HTTP `:8088` e IP estática en `/jffs/etc/dnsmasq.static.conf` |
| `portal_users.sh` | Cuentas usuario/contraseña con hash `bcrypt` (`/jffs/etc/portal_users.tsv`, `chmod 600`) y sesiones temporales con expiración automática |
| `anti_hotspot.sh` | Bloqueo de hotspots/tethering mediante `TTL=1` (IPv4) y `HL=1` (IPv6) en `mangle POSTROUTING` |
| `led_watchdog.sh` | Semáforo LED (ámbar/blanco), *housecall* único al encender y reporte de duración de caídas WAN |
| `button_action.sh` | Botón físico WPS seguro (alterna LEDs / respaldo NVRAM; elimina Telnet puerto 233) |
| `hotplug_notify.sh` | Avisos reactivos a Telegram en `wanup`, `usbmount` y `usbumount` |
| `router_kb.json` | Base de conocimiento JSON estructurada para respuestas en 0 tokens |
| `telegram_notify.sh` / `telegram_bot_poll.sh` / `telegram_ai_agent.sh` | Bot Telegram + Motor Híbrido FastPath Cero-LLM (`php-cli`/`jq`) + escalación Gemini/OpenAI |
| `entware_jffs_setup.sh` / `entware_install_bundle.sh` | Entware `armv7sf-k2.6` sin USB en `/jffs/opt` (omite duplicados `php8-cli` y `openssl-util`) |

## 3. Proyecto opcional: Dashboard Web moderno (`web-dashboard/`)
- **Instalación opcional:** Copiar `web-dashboard/` al router y ejecutar `sh install_dashboard.sh admin <contraseña>`.
- **Desinstalación limpia:** `sh uninstall_dashboard.sh`.
- **Seguridad:** Solo LAN (`10.0.0.1:8443`), TLS 1.3 PQC (`X25519MLKEM768`), HTTP Basic Auth (SHA-512 en `/jffs/etc/nginx/htpasswd`), protección CSRF en `POST`, logs en `/tmp`.
- **Portal Cautivo con Usuario y Contraseña:** Servidor HTTP en puerto `8088` (`www/portal/`), compatible con lista blanca MAC y cuentas `bcrypt`, con detección de MAC aleatoria IEEE 802, expiración automática de sesiones y administración desde Telegram (`/user`) o desde el Dashboard.
- **Módulos:** Resumen en vivo (doble gráfico uPlot), Clientes y Control MAC, Wi-Fi 2x2 y 6 antenas, Red/Switch Gigabit/Matriz VLANs/Port Forwarding, Herramientas de Red (Ping/Traceroute/NSLookup/WoL), Sistema/Kernel/LEDs/Anti-Hotspot/Samba/FTP/SSH Keys/Respaldos, Telegram + Copiloto FastPath, Entware/Portal Cautivo (usuarios y sesiones) y Logs + JSON KB.
