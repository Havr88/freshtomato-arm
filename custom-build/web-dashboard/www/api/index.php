<?php
declare(strict_types=1);

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store, no-cache, must-revalidate');

const CSRF_FILE = '/tmp/dir868l_dash_csrf';

function get_csrf_token(): string {
    if (is_file(CSRF_FILE)) {
        $t = trim((string)@file_get_contents(CSRF_FILE));
        if (strlen($t) >= 32) return $t;
    }
    $t = bin2hex(random_bytes(24));
    @file_put_contents(CSRF_FILE, $t);
    @chmod(CSRF_FILE, 0600);
    return $t;
}

function respond(bool $ok, mixed $data = null, ?string $error = null, int $code = 200): never {
    http_response_code($code);
    echo json_encode([
        'success' => $ok,
        'data'    => $data,
        'error'   => $error,
        'meta'    => ['ts' => time(), 'csrf' => get_csrf_token()],
    ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

function sh(string $cmd): string {
    return trim((string)@shell_exec($cmd . ' 2>/dev/null'));
}

function nvram_get(string $k): string {
    if (!preg_match('/^[a-zA-Z0-9_\/:-]+$/', $k)) return '';
    return sh('nvram get ' . escapeshellarg($k));
}

function nvram_set(string $k, string $v): void {
    if (!preg_match('/^[a-zA-Z0-9_\/:-]+$/', $k)) return;
    sh('nvram set ' . escapeshellarg($k . '=' . $v));
}

function is_rand_mac(string $mac): bool {
    return (bool)preg_match('/^[0-9A-Fa-f][26AEae]:/', $mac);
}

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';
$route  = $_GET['r'] ?? 'telemetry';

if ($method === 'POST') {
    $hdr = $_SERVER['HTTP_X_CSRF_TOKEN'] ?? '';
    if (!hash_equals(get_csrf_token(), $hdr)) {
        respond(false, null, 'Token CSRF invalido o ausente.', 403);
    }
    $raw  = (string)file_get_contents('php://input');
    $body = json_decode($raw, true);
    if (!is_array($body)) $body = [];
} else {
    $body = [];
}

switch ($route) {
    case 'telemetry': {
        $tempRaw = @file_get_contents('/proc/dmu/temperature') ?: '';
        preg_match('/(\d+)/', $tempRaw, $tm);
        $cpuTemp = isset($tm[1]) ? (int)$tm[1] : 0;

        $memRaw = @file_get_contents('/proc/meminfo') ?: '';
        preg_match('/MemTotal:\s+(\d+)/', $memRaw, $mt);
        preg_match('/MemFree:\s+(\d+)/', $memRaw, $mf);
        preg_match('/Buffers:\s+(\d+)/', $memRaw, $mb);
        preg_match('/Cached:\s+(\d+)/', $memRaw, $mc);
        $ramTotal = (int)($mt[1] ?? 0);
        $ramAvail = (int)($mf[1] ?? 0) + (int)($mb[1] ?? 0) + (int)($mc[1] ?? 0);

        $nvramUsed = (int)sh("nvram show | awk '{s += length(\$0) + 1} END {print s + 0}'");
        $jffsLine  = preg_split('/\s+/', sh('df -k /jffs | tail -n 1'));
        $jffsTotal = (int)($jffsLine[1] ?? 0);
        $jffsUsed  = (int)($jffsLine[2] ?? 0);
        $jffsFree  = (int)($jffsLine[3] ?? 0);

        $wanIf = nvram_get('wan_ifname') ?: 'vlan2';
        $net = ['wan_rx' => 0, 'wan_tx' => 0, 'lan_rx' => 0, 'lan_tx' => 0];
        foreach (@file('/proc/net/dev') ?: [] as $line) {
            if (preg_match('/^\s*([a-z0-9.]+):\s*(\d+)\s+\d+\s+\d+\s+\d+\s+\d+\s+\d+\s+\d+\s+\d+\s+(\d+)/', $line, $m)) {
                if ($m[1] === $wanIf) { $net['wan_rx'] = (int)$m[2]; $net['wan_tx'] = (int)$m[3]; }
                if ($m[1] === 'br0')  { $net['lan_rx'] = (int)$m[2]; $net['lan_tx'] = (int)$m[3]; }
            }
        }

        $ctCur = (int)@file_get_contents('/proc/sys/net/netfilter/nf_conntrack_count');
        $ctMax = (int)@file_get_contents('/proc/sys/net/netfilter/nf_conntrack_max') ?: 15960;
        $load  = explode(' ', trim((string)@file_get_contents('/proc/loadavg')));
        $upSec = (int)explode('.', trim((string)@file_get_contents('/proc/uptime')))[0];

        respond(true, [
            'hostname'   => nvram_get('router_name') ?: 'DIR868L-2x2',
            'firmware'   => nvram_get('os_version'),
            'wan_ip'     => nvram_get('wan_ipaddr'),
            'wan_gw'     => nvram_get('wan_gateway'),
            'lan_ip'     => nvram_get('lan_ipaddr') ?: '10.0.0.1',
            'uptime_sec' => $upSec,
            'load'       => array_slice($load, 0, 3),
            'cpu_temp'   => $cpuTemp,
            'ram_kb'     => ['total' => $ramTotal, 'avail' => $ramAvail, 'used' => max(0, $ramTotal - $ramAvail)],
            'nvram'      => ['used' => $nvramUsed, 'limit' => 32768, 'pct' => round($nvramUsed * 100 / 32768, 1)],
            'jffs_kb'    => ['total' => $jffsTotal, 'used' => $jffsUsed, 'free' => $jffsFree],
            'conntrack'  => ['active' => $ctCur, 'max' => $ctMax],
            'net_bytes'  => $net,
            'wan_down'   => is_file('/tmp/dir868l_wan_down_since'),
            'led_manual' => is_file('/tmp/dir868l_led_manual_off'),
            'ctf_loaded' => str_contains(sh('lsmod'), 'ctf '),
            'wifi'       => [
                'eth1' => [
                    'txchain' => sh('wl -i eth1 txchain'),
                    'rxchain' => sh('wl -i eth1 rxchain'),
                    'radio'   => sh('wl -i eth1 radio'),
                    'isup'    => sh('wl -i eth1 isup') === '1',
                ],
                'eth2' => [
                    'txchain' => sh('wl -i eth2 txchain'),
                    'rxchain' => sh('wl -i eth2 rxchain'),
                    'radio'   => sh('wl -i eth2 radio'),
                    'isup'    => sh('wl -i eth2 isup') === '1',
                ],
            ],
        ]);
    }

    case 'clients': {
        $reg = [];
        if (is_file('/jffs/etc/mac_registry.tsv')) {
            foreach (file('/jffs/etc/mac_registry.tsv', FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $line) {
                $p = explode('|', $line);
                if (count($p) >= 6) {
                    $m = strtoupper(trim($p[0]));
                    $reg[$m] = [
                        'mac' => $m, 'status' => $p[1], 'ip_mode' => $p[2],
                        'static_ip' => $p[3], 'person' => $p[4], 'comment' => $p[5],
                    ];
                }
            }
        }

        $leases = [];
        if (is_file('/var/lib/misc/dnsmasq.leases')) {
            foreach (file('/var/lib/misc/dnsmasq.leases', FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $line) {
                $p = preg_split('/\s+/', trim($line));
                if (count($p) >= 4) {
                    $leases[strtoupper($p[1])] = ['ip' => $p[2], 'hostname' => $p[3]];
                }
            }
        }

        $conns = [];
        foreach (@file('/proc/net/nf_conntrack') ?: [] as $line) {
            if (preg_match('/src=(10\.\d+\.\d+\.\d+)/', $line, $m)) {
                $conns[$m[1]] = ($conns[$m[1]] ?? 0) + 1;
            }
        }

        $clients = [];
        $seen = [];
        foreach (@file('/proc/net/arp') ?: [] as $idx => $line) {
            if ($idx === 0) continue;
            $p = preg_split('/\s+/', trim($line));
            if (count($p) < 6 || $p[3] === '00:00:00:00:00:00') continue;
            $ip  = $p[0];
            $mac = strtoupper($p[3]);
            if (!str_starts_with($ip, '10.')) continue;
            $seen[$mac] = true;
            $r = $reg[$mac] ?? null;
            $clients[] = [
                'mac'        => $mac,
                'ip'         => $ip,
                'hostname'   => $leases[$mac]['hostname'] ?? '-',
                'online'     => $p[2] !== '0x0',
                'randomized' => is_rand_mac($mac),
                'sockets'    => $conns[$ip] ?? 0,
                'registered' => $r !== null,
                'status'     => $r['status'] ?? 'unregistered',
                'ip_mode'    => $r['ip_mode'] ?? 'dhcp',
                'static_ip'  => $r['static_ip'] ?? '-',
                'person'     => $r['person'] ?? '',
                'comment'    => $r['comment'] ?? '',
            ];
        }

        foreach ($reg as $mac => $r) {
            if (isset($seen[$mac])) continue;
            $ip = $leases[$mac]['ip'] ?? ($r['ip_mode'] === 'static' ? $r['static_ip'] : '-');
            $clients[] = [
                'mac'        => $mac,
                'ip'         => $ip,
                'hostname'   => $leases[$mac]['hostname'] ?? '-',
                'online'     => false,
                'randomized' => is_rand_mac($mac),
                'sockets'    => $conns[$ip] ?? 0,
                'registered' => true,
                'status'     => $r['status'],
                'ip_mode'    => $r['ip_mode'],
                'static_ip'  => $r['static_ip'],
                'person'     => $r['person'],
                'comment'    => $r['comment'],
            ];
        }

        $mode = 'monitor';
        if (is_file('/jffs/etc/mac_acl.conf') && preg_match('/MODE="(strict|monitor)"/', (string)file_get_contents('/jffs/etc/mac_acl.conf'), $mm)) {
            $mode = $mm[1];
        }
        respond(true, ['mode' => $mode, 'clients' => $clients]);
    }

    case 'mac': {
        if ($method !== 'POST') respond(false, null, 'Use POST.', 405);
        $act = (string)($body['action'] ?? '');
        if (!in_array($act, ['add', 'edit', 'allow', 'block', 'del', 'mode'], true)) {
            respond(false, null, 'Accion MAC invalida.', 400);
        }
        if ($act === 'mode') {
            $m = (string)($body['mode'] ?? '');
            if (!in_array($m, ['strict', 'monitor'], true)) respond(false, null, 'Modo invalido.', 400);
            $out = sh('/jffs/scripts/mac_acl.sh mode ' . escapeshellarg($m));
            respond(true, ['output' => $out, 'mode' => $m]);
        }
        $mac = strtoupper(trim((string)($body['mac'] ?? '')));
        if (!preg_match('/^([0-9A-F]{2}:){5}[0-9A-F]{2}$/', $mac)) {
            respond(false, null, 'Formato MAC invalido.', 400);
        }
        if (in_array($act, ['allow', 'block', 'del'], true)) {
            $out = sh('/jffs/scripts/mac_acl.sh ' . $act . ' ' . escapeshellarg($mac));
            respond(true, ['output' => $out]);
        }
        $person  = trim(str_replace('|', ' ', (string)($body['person'] ?? '')));
        $comment = trim(str_replace('|', ' ', (string)($body['comment'] ?? '-')));
        $ip      = trim((string)($body['static_ip'] ?? 'dhcp'));
        if ($person === '') respond(false, null, 'Nombre de persona obligatorio.', 400);
        if ($ip !== '' && $ip !== 'dhcp' && $ip !== '-' && !filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_IPV4)) {
            respond(false, null, 'IP estatica invalida.', 400);
        }
        $payload = "{$mac}|{$person}|{$comment}|" . ($ip === '' ? 'dhcp' : $ip);
        $out = sh('/jffs/scripts/mac_acl.sh ' . $act . ' ' . escapeshellarg($payload));
        respond(true, ['output' => $out]);
    }

    case 'wifi': {
        if ($method === 'GET') {
            $getBand = static function (string $prefix, string $iface): array {
                return [
                    'iface'      => $iface,
                    'radio'      => nvram_get("{$prefix}_radio") === '1',
                    'ssid'       => nvram_get("{$prefix}_ssid"),
                    'security'   => nvram_get("{$prefix}_security_mode"),
                    'chanspec'   => nvram_get("{$prefix}_chanspec"),
                    'nbw'        => nvram_get("{$prefix}_nbw"),
                    'dtim'       => nvram_get("{$prefix}_dtim"),
                    'frameburst' => nvram_get("{$prefix}_frameburst"),
                    'wme'        => nvram_get("{$prefix}_wme"),
                    'txpwr'      => nvram_get("{$prefix}_txpwr"),
                    'txbf'       => nvram_get("{$prefix}_txbf"),
                    'txchain'    => sh("wl -i {$iface} txchain"),
                    'rxchain'    => sh("wl -i {$iface} rxchain"),
                    'phy_temp'   => sh("wl -i {$iface} phy_tempsense"),
                ];
            };
            respond(true, ['wl0' => $getBand('wl0', 'eth1'), 'wl1' => $getBand('wl1', 'eth2')]);
        }

        $band = (string)($body['band'] ?? '');
        if (!in_array($band, ['wl0', 'wl1'], true)) respond(false, null, 'Banda invalida.', 400);

        // Proteccion hardware 2x2 obligatoria (nunca permitir txchain/rxchain distinto de 5)
        nvram_set("{$band}_txchain", '5');
        nvram_set("{$band}_rxchain", '5');
        nvram_set("{$band}_txbf", '0');
        nvram_set("{$band}_itxbf", '0');

        if (isset($body['radio'])) {
            $wantOn = (bool)$body['radio'];
            if ($wantOn && nvram_get("{$band}_security_mode") === 'disabled') {
                respond(false, null, 'Configure seguridad WPA2-Personal antes de encender el radio.', 400);
            }
            nvram_set("{$band}_radio", $wantOn ? '1' : '0');
        }
        if (isset($body['ssid']) && preg_match('/^[\w .-]{1,32}$/', (string)$body['ssid'])) {
            nvram_set("{$band}_ssid", (string)$body['ssid']);
        }
        if (isset($body['dtim']) && in_array((string)$body['dtim'], ['1', '2', '3', '5'], true)) {
            nvram_set("{$band}_dtim", (string)$body['dtim']);
        }
        if (isset($body['frameburst']) && in_array((string)$body['frameburst'], ['on', 'off'], true)) {
            nvram_set("{$band}_frameburst", (string)$body['frameburst']);
        }
        if (isset($body['chanspec']) && preg_match('/^[0-9]{1,3}(\/80|\/40|u|l)?$/', (string)$body['chanspec'])) {
            nvram_set("{$band}_chanspec", (string)$body['chanspec']);
        }
        sh('nvram commit');
        if (!empty($body['restart'])) {
            sh('service wireless restart');
            sh('/jffs/scripts/hook_script_init.sh');
        }
        respond(true, ['saved' => true, 'band' => $band]);
    }

    case 'system': {
        if ($method === 'GET') {
            $backups = [];
            foreach (glob('/jffs/backups/*.txt') ?: [] as $f) {
                $backups[] = ['name' => basename($f), 'size' => filesize($f), 'mtime' => filemtime($f)];
            }
            usort($backups, static fn($a, $b) => $b['mtime'] <=> $a['mtime']);
            $rstats = [];
            foreach (glob('/jffs/rstats/*.gz') ?: [] as $f) {
                $rstats[] = ['name' => basename($f), 'size' => filesize($f), 'mtime' => filemtime($f)];
            }
            $ahOn = is_file('/jffs/etc/anti_hotspot.conf') && str_contains((string)file_get_contents('/jffs/etc/anti_hotspot.conf'), 'ENABLED="1"');
            respond(true, [
                'ctf_disable'   => nvram_get('ctf_disable'),
                'nf_pptp'       => nvram_get('nf_pptp'),
                'nf_h323'       => nvram_get('nf_h323'),
                'usb_enable'    => nvram_get('usb_enable'),
                'smbd_enable'   => nvram_get('smbd_enable'),
                'ftp_enable'    => nvram_get('ftp_enable'),
                'sshd_pass'     => nvram_get('sshd_pass'),
                'sshd_authkeys' => nvram_get('sshd_authkeys'),
                'ne_syncookies' => nvram_get('ne_syncookies'),
                'dnssec_enable' => nvram_get('dnssec_enable'),
                'stubby_proxy'  => nvram_get('stubby_proxy'),
                'https_enable'  => nvram_get('https_enable'),
                'anti_hotspot'  => $ahOn,
                'rmem_max'      => trim((string)@file_get_contents('/proc/sys/net/core/rmem_max')),
                'min_free_kb'   => trim((string)@file_get_contents('/proc/sys/vm/min_free_kbytes')),
                'backups'       => array_slice($backups, 0, 10),
                'rstats'        => $rstats,
            ]);
        }

        $act = (string)($body['action'] ?? '');
        if ($act === 'anti_hotspot') {
            $mode = !empty($body['enable']) ? 'on' : 'off';
            $out = sh('/jffs/scripts/anti_hotspot.sh ' . $mode);
            respond(true, ['anti_hotspot' => $mode === 'on', 'output' => $out]);
        }
        if ($act === 'save_ssh_keys') {
            $keys = trim((string)($body['authkeys'] ?? ''));
            if (strlen($keys) > 2048) respond(false, null, 'Llaves SSH demasiado largas para NVRAM (max 2048 B).', 400);
            nvram_set('sshd_authkeys', $keys);
            if (isset($body['sshd_pass']) && in_array((string)$body['sshd_pass'], ['0', '1'], true)) {
                nvram_set('sshd_pass', (string)$body['sshd_pass']);
            }
            sh('nvram commit && service sshd restart');
            respond(true, ['saved' => true]);
        }
        if ($act === 'led') {
            $mode = (string)($body['mode'] ?? '');
            if ($mode === 'on') {
                @unlink('/tmp/dir868l_led_manual_off');
                sh('led diag off; led white on');
            } elseif ($mode === 'off') {
                @touch('/tmp/dir868l_led_manual_off');
                sh('led white off; led diag off');
            } elseif ($mode === 'alert') {
                @unlink('/tmp/dir868l_led_manual_off');
                sh('led white off; led diag on');
            } elseif ($mode === 'blink') {
                sh('for i in 1 2 3; do led white off; led diag on; sleep 1; led diag off; led white on; sleep 1; done');
            } else {
                respond(false, null, 'Modo LED invalido.', 400);
            }
            respond(true, ['led' => $mode]);
        }
        if ($act === 'sysctl') {
            respond(true, ['output' => sh('/jffs/scripts/sysctl_tuning.sh')]);
        }
        if ($act === 'backup') {
            respond(true, ['output' => sh('/jffs/scripts/jffs_backup_rotate.sh')]);
        }
        if ($act === 'heal') {
            respond(true, ['output' => sh('/jffs/scripts/telegram_ai_agent.sh heal')]);
        }
        if ($act === 'service') {
            $svc = (string)($body['service'] ?? '');
            if (!in_array($svc, ['dnsmasq', 'wireless', 'nginx'], true)) {
                respond(false, null, 'Servicio no permitido.', 400);
            }
            sh('service ' . $svc . ' restart');
            if ($svc === 'wireless') sh('/jffs/scripts/hook_script_init.sh');
            respond(true, ['restarted' => $svc]);
        }
        if ($act === 'reboot') {
            if (empty($body['confirm'])) respond(false, null, 'Confirmacion requerida.', 400);
            sh('(sleep 2 && reboot) >/dev/null 2>&1 &');
            respond(true, ['rebooting' => true]);
        }
        if ($act === 'backup_view') {
            $name = basename((string)($body['name'] ?? ''));
            $path = '/jffs/backups/' . $name;
            if (!preg_match('/^[A-Za-z0-9._-]+\.txt$/', $name) || !is_file($path)) {
                respond(false, null, 'Respaldo no encontrado.', 404);
            }
            respond(true, ['name' => $name, 'content' => (string)file_get_contents($path)]);
        }
        if ($act === 'toggle') {
            $allowed = ['ctf_disable', 'nf_pptp', 'nf_h323', 'usb_enable', 'smbd_enable', 'ftp_enable', 'ne_syncookies', 'dnssec_enable', 'stubby_proxy', 'https_enable'];
            $k = (string)($body['key'] ?? '');
            $v = (string)($body['value'] ?? '');
            if (!in_array($k, $allowed, true) || !in_array($v, ['0', '1'], true)) {
                respond(false, null, 'Parametro o valor no permitido.', 400);
            }
            nvram_set($k, $v);
            sh('nvram commit');
            respond(true, ['key' => $k, 'value' => $v]);
        }
        respond(false, null, 'Accion de sistema desconocida.', 400);
    }

    case 'telegram': {
        if ($method === 'GET') {
            $tgOk = is_file('/jffs/etc/telegram.conf') && filesize('/jffs/etc/telegram.conf') > 15;
            $aiOk = is_file('/jffs/etc/ai_agent.conf') && filesize('/jffs/etc/ai_agent.conf') > 15;
            $prov = 'gemini';
            $mod  = 'gemini-2.5-flash';
            if ($aiOk) {
                $txt = (string)file_get_contents('/jffs/etc/ai_agent.conf');
                if (preg_match('/AI_PROVIDER="([^"]+)"/', $txt, $m)) $prov = $m[1];
                if (preg_match('/AI_MODEL="([^"]+)"/', $txt, $m)) $mod = $m[1];
            }
            respond(true, [
                'telegram_configured' => $tgOk,
                'ai_configured'       => $aiOk,
                'ai_provider'         => $prov,
                'ai_model'            => $mod,
                'housecall_sent'      => is_file('/tmp/dir868l_boot_notified'),
            ]);
        }

        $act = (string)($body['action'] ?? '');
        if ($act === 'chat') {
            $q = trim((string)($body['query'] ?? ''));
            if ($q === '' || strlen($q) > 400) respond(false, null, 'Consulta invalida.', 400);
            $ans = sh('/jffs/scripts/telegram_ai_agent.sh ' . escapeshellarg($q));
            respond(true, ['reply' => $ans]);
        }
        if ($act === 'save_telegram') {
            $tok = trim((string)($body['bot_token'] ?? ''));
            $cid = trim((string)($body['chat_id'] ?? ''));
            if (!preg_match('/^[0-9]{6,15}:[A-Za-z0-9_-]{20,60}$/', $tok) || !preg_match('/^-?[0-9]{5,20}$/', $cid)) {
                respond(false, null, 'Formato de BOT_TOKEN o CHAT_ID invalido.', 400);
            }
            @mkdir('/jffs/etc', 0755, true);
            file_put_contents('/jffs/etc/telegram.conf', "BOT_TOKEN=\"{$tok}\"\nCHAT_ID=\"{$cid}\"\n");
            @chmod('/jffs/etc/telegram.conf', 0600);
            respond(true, ['saved' => true]);
        }
        if ($act === 'save_ai') {
            $prov = (string)($body['provider'] ?? 'gemini');
            $key  = trim((string)($body['api_key'] ?? ''));
            $mod  = trim((string)($body['model'] ?? 'gemini-2.5-flash'));
            $url  = trim((string)($body['base_url'] ?? ''));
            if (!in_array($prov, ['gemini', 'openai'], true) || strlen($key) < 10 || !preg_match('/^[A-Za-z0-9._:-]{2,64}$/', $mod)) {
                respond(false, null, 'Datos de configuracion IA invalidos.', 400);
            }
            $keySafe = str_replace(['"', '$', '`', "\n", "\r"], '', $key);
            $urlSafe = str_replace(['"', '$', '`', "\n", "\r"], '', $url);
            @mkdir('/jffs/etc', 0755, true);
            file_put_contents('/jffs/etc/ai_agent.conf', "AI_PROVIDER=\"{$prov}\"\nAI_API_KEY=\"{$keySafe}\"\nAI_MODEL=\"{$mod}\"\nAI_BASE_URL=\"{$urlSafe}\"\n");
            @chmod('/jffs/etc/ai_agent.conf', 0600);
            respond(true, ['saved' => true]);
        }
        if ($act === 'test') {
            sh('/jffs/scripts/telegram_notify.sh ' . escapeshellarg('Prueba desde Dashboard Web DIR-868L-2x2'));
            respond(true, ['sent' => true]);
        }
        respond(false, null, 'Accion Telegram desconocida.', 400);
    }

    case 'portal': {
        $splash = '/jffs/nocat/splash.html';
        if ($method === 'GET') {
            $users = [];
            if (is_file('/jffs/etc/portal_users.tsv')) {
                foreach (file('/jffs/etc/portal_users.tsv', FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $l) {
                    $p = explode('|', $l);
                    if (count($p) >= 4) $users[] = ['user' => $p[0], 'hours' => (int)$p[2], 'comment' => $p[3]];
                }
            }
            $sessions = [];
            if (is_file('/tmp/portal_sessions.tsv')) {
                $now = time();
                foreach (file('/tmp/portal_sessions.tsv', FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $l) {
                    $p = explode('|', $l);
                    if (count($p) >= 4 && (int)$p[3] > $now) {
                        $sessions[] = ['mac' => $p[0], 'user' => $p[1], 'ip' => $p[2], 'rem_min' => (int)(($p[3] - $now) / 60)];
                    }
                }
            }
            respond(true, [
                'nocat_enable' => nvram_get('nocat_enable') === '1',
                'splash_exists' => is_file($splash),
                'splash_path' => nvram_get('nocat_splash') ?: $splash,
                'splash_size' => is_file($splash) ? filesize($splash) : 0,
                'users' => $users,
                'sessions' => $sessions,
            ]);
        }
        $act = (string)($body['action'] ?? '');
        if ($act === 'toggle') {
            $en = !empty($body['enable']) ? '1' : '0';
            nvram_set('nocat_enable', $en);
            nvram_set('nocat_splash', $splash);
            sh('nvram commit');
            respond(true, ['nocat_enable' => $en === '1']);
        }
        if ($act === 'add_user') {
            $u = trim((string)($body['user'] ?? ''));
            $p = (string)($body['password'] ?? '');
            $h = (string)($body['hours'] ?? '8');
            $c = trim(str_replace('|', ' ', (string)($body['comment'] ?? 'Invitado')));
            if (!preg_match('/^[A-Za-z0-9._-]{3,32}$/', $u) || strlen($p) < 4 || !preg_match('/^[0-9]{1,4}$/', $h)) {
                respond(false, null, 'Datos de usuario invalidos (clave min 4 caracteres).', 400);
            }
            $out = sh('/jffs/scripts/portal_users.sh add ' . escapeshellarg("{$u}|{$p}|{$h}|{$c}"));
            respond(true, ['output' => $out]);
        }
        if ($act === 'del_user') {
            $u = trim((string)($body['user'] ?? ''));
            if (!preg_match('/^[A-Za-z0-9._-]{3,32}$/', $u)) respond(false, null, 'Usuario invalido.', 400);
            respond(true, ['output' => sh('/jffs/scripts/portal_users.sh del ' . escapeshellarg($u))]);
        }
        if ($act === 'revoke_session') {
            $m = strtoupper(trim((string)($body['mac'] ?? '')));
            if (!preg_match('/^([0-9A-F]{2}:){5}[0-9A-F]{2}$/', $m)) respond(false, null, 'MAC invalida.', 400);
            respond(true, ['output' => sh('/jffs/scripts/portal_users.sh revoke ' . escapeshellarg($m))]);
        }
        respond(false, null, 'Accion de portal desconocida.', 400);
    }

    case 'entware': {
        if ($method === 'GET') {
            $installed = is_file('/opt/bin/opkg');
            $pkgs = $installed ? array_filter(explode("\n", sh('/opt/bin/opkg list-installed | head -n 80'))) : [];
            respond(true, ['installed' => $installed, 'packages' => array_values($pkgs)]);
        }
        $act = (string)($body['action'] ?? '');
        if ($act === 'setup') {
            respond(true, ['output' => sh('/jffs/scripts/entware_jffs_setup.sh')]);
        }
        if ($act === 'bundle') {
            respond(true, ['output' => sh('/jffs/scripts/entware_install_bundle.sh')]);
        }
        if (in_array($act, ['install', 'remove'], true)) {
            $pkg = trim((string)($body['pkg'] ?? ''));
            if (!preg_match('/^[a-z0-9._-]{2,48}$/', $pkg)) {
                respond(false, null, 'Nombre de paquete invalido.', 400);
            }
            if (in_array($pkg, ['php8-cli', 'openssl-util'], true) && $act === 'install') {
                respond(false, null, 'Omitido: php-cli y OpenSSL 3.5.10 ya estan integrados en el firmware.', 400);
            }
            $out = sh('/opt/bin/opkg ' . $act . ' ' . escapeshellarg($pkg));
            respond(true, ['output' => $out]);
        }
        respond(false, null, 'Accion Entware invalida.', 400);
    }

    case 'network': {
        if ($method === 'GET') {
            $ports = [];
            foreach (explode("\n", sh('robocfg show')) as $line) {
                if (preg_match('/^Port\s+(\d+):\s+(\S+)\s+.*vlan:\s*(\d+)/', trim($line), $m)) {
                    $ports[] = ['port' => (int)$m[1], 'link' => $m[2], 'vlan' => (int)$m[3]];
                }
            }
            $pfRaw = nvram_get('portforward');
            $pf = [];
            foreach (array_filter(explode('>', $pfRaw)) as $row) {
                $c = explode('<', $row);
                if (count($c) >= 7) {
                    $pf[] = ['on' => $c[0] === '1', 'proto' => $c[1], 'src' => $c[2], 'ext' => $c[3], 'int' => $c[4], 'ip' => $c[5], 'desc' => $c[6]];
                }
            }
            respond(true, [
                'ports'       => array_slice($ports, 0, 5),
                'vlans'       => [
                    ['id' => 1, 'name' => 'VLAN 1 (LAN br0)', 'ports' => nvram_get('vlan1ports')],
                    ['id' => 2, 'name' => 'VLAN 2 (WAN)',     'ports' => nvram_get('vlan2ports')],
                    ['id' => 3, 'name' => 'VLAN 3 (Invitados br1)', 'ports' => nvram_get('vlan3ports')],
                ],
                'wan_proto'   => nvram_get('wan_proto'),
                'lan_ipaddr'  => nvram_get('lan_ipaddr'),
                'dhcp_start'  => nvram_get('dhcpd_startip'),
                'dhcp_end'    => nvram_get('dhcpd_endip'),
                'dhcp_lease'  => nvram_get('dhcp_lease'),
                'ipv6_service'=> nvram_get('ipv6_service'),
                'tm_tz'       => nvram_get('tm_tz'),
                'ntp_server'  => nvram_get('ntp_server'),
                'portforward' => $pf,
            ]);
        }
        $act = (string)($body['action'] ?? '');
        if ($act === 'save_basic') {
            $ds = trim((string)($body['dhcp_start'] ?? ''));
            $de = trim((string)($body['dhcp_end'] ?? ''));
            $dl = trim((string)($body['dhcp_lease'] ?? '1440'));
            $v6 = trim((string)($body['ipv6_service'] ?? ''));
            if ($ds !== '' && filter_var($ds, FILTER_VALIDATE_IP, FILTER_FLAG_IPV4)) nvram_set('dhcpd_startip', $ds);
            if ($de !== '' && filter_var($de, FILTER_VALIDATE_IP, FILTER_FLAG_IPV4)) nvram_set('dhcpd_endip', $de);
            if (preg_match('/^[0-9]{2,5}$/', $dl)) nvram_set('dhcp_lease', $dl);
            if (in_array($v6, ['', 'native', 'native-pd', '6to4', 'sit', 'other'], true)) nvram_set('ipv6_service', $v6);
            sh('nvram commit');
            respond(true, ['saved' => true]);
        }
        if ($act === 'add_pf') {
            $proto = (string)($body['proto'] ?? '1');
            $ext   = trim((string)($body['ext'] ?? ''));
            $int   = trim((string)($body['int'] ?? $ext));
            $ip    = trim((string)($body['ip'] ?? ''));
            $desc  = trim(str_replace(['<', '>'], '', (string)($body['desc'] ?? 'Rule')));
            if (!in_array($proto, ['1', '2', '3'], true) || !preg_match('/^[0-9:-]{1,15}$/', $ext) || !filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_IPV4)) {
                respond(false, null, 'Regla de reenvio de puertos invalida.', 400);
            }
            $cur = nvram_get('portforward');
            $entry = "1<{$proto}<<{$ext}<{$int}<{$ip}<{$desc}";
            nvram_set('portforward', $cur !== '' ? "{$cur}>{$entry}" : $entry);
            sh('nvram commit && service firewall restart');
            respond(true, ['added' => true]);
        }
        respond(false, null, 'Accion de red invalida.', 400);
    }

    case 'tools': {
        if ($method !== 'POST') respond(false, null, 'Use POST.', 405);
        $tool   = (string)($body['tool'] ?? '');
        $target = trim((string)($body['target'] ?? ''));
        if ($tool === 'wol') {
            $mac = strtoupper($target);
            if (!preg_match('/^([0-9A-F]{2}:){5}[0-9A-F]{2}$/', $mac)) respond(false, null, 'MAC invalida para Wake-on-LAN.', 400);
            $out = sh('ether-wake -i br0 ' . escapeshellarg($mac));
            respond(true, ['output' => $out !== '' ? $out : "Paquete Wake-on-LAN enviado a {$mac}."]);
        }
        if (!preg_match('/^[A-Za-z0-9._:-]{1,128}$/', $target)) {
            respond(false, null, 'Destino invalido (use IP o dominio valido).', 400);
        }
        $tArg = escapeshellarg($target);
        if ($tool === 'ping')       respond(true, ['output' => sh("ping -c 4 -W 2 {$tArg}")]);
        if ($tool === 'traceroute') respond(true, ['output' => sh("traceroute -n -m 12 -w 2 {$tArg}")]);
        if ($tool === 'nslookup')   respond(true, ['output' => sh("nslookup {$tArg} 127.0.0.1")]);
        respond(false, null, 'Herramienta no soportada.', 400);
    }

    case 'logs': {
        $src = ($_GET['src'] ?? 'syslog') === 'dmesg' ? 'dmesg | tail -n 80' : 'tail -n 80 /var/log/messages';
        respond(true, ['lines' => explode("\n", sh($src))]);
    }

    case 'kb': {
        $kb = is_file('/jffs/etc/router_kb.json')
            ? json_decode((string)file_get_contents('/jffs/etc/router_kb.json'), true)
            : null;
        respond(true, $kb);
    }

    default:
        respond(false, null, 'Ruta API no encontrada.', 404);
}
