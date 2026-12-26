# FreshTomato-ARM — D-Link DIR-868L Rev. A1 (`DIR868L_2x2_PQC_v2`)

[![Build DIR-868L](https://github.com/Havr88/freshtomato-arm/actions/workflows/build-dir868l.yml/badge.svg)](https://github.com/Havr88/freshtomato-arm/actions/workflows/build-dir868l.yml)
[![Target](https://img.shields.io/badge/Target-D--Link%20DIR--868L%20Rev.%20A1-00c7e2)](#hardware-y-limites)
[![NVRAM](https://img.shields.io/badge/NVRAM%20CFE-32%20KB%20Safe-10b981)](#hardware-y-limites)
[![License](https://img.shields.io/badge/License-GPLv2-blue)](LICENSE.md)

*Fork* podado y especializado de [`FreshTomato-Project/freshtomato-arm`](https://github.com/FreshTomato-Project/freshtomato-arm) (`arm-master`), dedicado exclusivamente al **D-Link DIR-868L Rev. A1** (Broadcom BCM4708 ARMv7, 256 MB RAM, 128 MB NAND) con 2 antenas centrales desconectadas (operación segura **2x2**), cifrado postcuántico (**PQC**) en SSH/TLS y automatización en `/jffs`.

> **Nota:** Este *fork* mantiene solo el árbol `release/src-rt-6.x.4708`, `tools/`, `docker/` y `custom-build/`. Ningún cambio se envía al repositorio original.

---

## Hardware y límites

| Recurso | Especificación | Regla en este *fork* |
| :--- | :--- | :--- |
| SoC / RAM | BCM4708 dual-core 800 MHz / 256 MB | `BCMSMP=y`, `IRQBALANCE=y`, `CTF=y` (sin `EBTABLES=y`) |
| NVRAM (`mtd1`) | 64 KB físico / **32 KB límite CFE** | `NVRAM_SIZE=32`, `MWAN_MAX=1`, `BRIDGE_COUNT=2`, `NO_UPNP/DMZ/BONDING/ADBLOCK/CIFS/L7/XXTP/ZEBRA` |
| Firmware (`mtd2`) | 32 MB (`0x02000000`) | Objetivo `dir868l_custom` con validación CI `< 32 MB` y cabecera `HDR0` |
| JFFS2 (`mtd4`) | 96 MB NAND (`/jffs`) | Scripts, respaldos `md5sum`, `rstats` (48 h) y Entware `/jffs/opt`; logs siempre en `/tmp` |
| Antenas Wi-Fi | 4 de 6 operativas (cadena 1 central desconectada) | `router/rc/init.c` fija `txchain=5`/`rxchain=5` (`0b101`), `2.4G ch 6 / 20 MHz`, `5G ch 149/80` |

---

## Arquitectura del repositorio

```text
.
├── .github/workflows/build-dir868l.yml   # CI: parchea, compila en Docker, valida Dropbear PQC y TRX HDR0
├── custom-build/
│   ├── README.md                         # Documentación detallada de módulos y scripts
│   ├── CHANGELOG_DIR868L.md              # Historial de versiones del fork (v1 -> v2)
│   ├── apply_dir868l_defaults.sh         # Parches: defaults.c, init.c (2x2), Dropbear PQC, NoCatSplash ES-419
│   ├── nocat-splash-es.html              # Portal cautivo mobile-first ES-419 (bloquea MAC aleatoria IEEE 802)
│   ├── jffs-scripts/                     # Suite cero-NVRAM para /jffs/scripts/ y /jffs/etc/
│   └── web-dashboard/                    # Proyecto opcional: Dashboard moderno en /jffs/www/ (Nginx + PHP-FPM)
├── docker/                               # Entorno Debian 13 oficial para compilación ARMv7
├── release/src-rt-6.x.4708/              # Árbol SDK Broadcom ARM para DIR-868L (targets.mak podado)
└── tools/                                # Toolchain ARM K26
```

---

## Compilación en GitHub Actions

1. Lance el flujo manualmente desde *Actions -> Build Custom FreshTomato DIR-868L (2x2 PQC)* o con `gh`:
   ```bash
   gh workflow run build-dir868l.yml -R Havr88/freshtomato-arm --ref arm-master
   ```
2. Descargue y verifique el artefacto (`.trx`, `SHA512SUMS.txt` y `SHA256SUMS.txt`):
   ```bash
   gh run download <RUN_ID> -R Havr88/freshtomato-arm -n freshtomato-dir868l-2x2-pqc -D ./dist
   (cd ./dist && sha512sum -c SHA512SUMS.txt)
   ```

---

## Seguridad y buenas prácticas

- **Sin secretos en Git ni en NVRAM:** Las credenciales de Telegram, IA y HTTP Basic Auth viven únicamente en `/jffs/etc/` con permisos `chmod 600`.
- **Cifrado moderno:** `OpenSSL 3.5.10` (`TLS 1.3 X25519MLKEM768`, `SHA-384/512`) y `Dropbear 2026.95` parcheado con `ML-KEM-768`, `sntrup761` y `HMAC-SHA2-512`.
- **Recuperación CFE:** Al flashear `.trx`, `mtd0` permanece intacto; en caso de emergencia mantenga *Reset* al encender y acceda al servidor de rescate CFE en `192.168.0.1`.

Consulte [custom-build/README.md](custom-build/README.md) para el detalle de scripts `/jffs`, bot de Telegram (FastPath Cero-LLM), control MAC, Anti-Hotspot (`TTL=1`) y el Dashboard Web opcional.
