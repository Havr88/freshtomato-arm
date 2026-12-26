<?php
declare(strict_types=1);

header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');

const USERS_FILE = '/jffs/etc/portal_users.tsv';
const SESS_FILE  = '/tmp/portal_sessions.tsv';

function out(bool $ok, array $data = [], ?string $err = null, int $code = 200): never {
    http_response_code($code);
    echo json_encode(['success' => $ok, 'data' => $data, 'error' => $err], JSON_UNESCAPED_UNICODE);
    exit;
}

function get_client_mac(string $ip): string {
    foreach (@file('/proc/net/arp') ?: [] as $i => $line) {
        if ($i === 0) continue;
        $p = preg_split('/\s+/', trim($line));
        if (count($p) >= 4 && $p[0] === $ip && $p[3] !== '00:00:00:00:00:00') {
            return strtoupper($p[3]);
        }
    }
    return '';
}

function is_rand_mac(string $mac): bool {
    return (bool)preg_match('/^[0-9A-F][26AE]:/i', $mac);
}

$ip  = $_SERVER['REMOTE_ADDR'] ?? '';
$mac = get_client_mac($ip);
$rand = $mac !== '' ? is_rand_mac($mac) : false;

if (($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'GET') {
    $host = '-';
    foreach (@file('/var/lib/misc/dnsmasq.leases') ?: [] as $line) {
        $p = preg_split('/\s+/', trim($line));
        if (count($p) >= 4 && strtoupper($p[1]) === $mac) { $host = $p[3]; break; }
    }
    $auth = false;
    if ($mac !== '' && is_file('/jffs/etc/mac_registry.tsv')) {
        foreach (file('/jffs/etc/mac_registry.tsv', FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $line) {
            $p = explode('|', $line);
            if (count($p) >= 2 && strtoupper($p[0]) === $mac && $p[1] === 'allow') { $auth = true; break; }
        }
    }
    if (!$auth && $mac !== '' && is_file(SESS_FILE)) {
        $now = time();
        foreach (file(SESS_FILE, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $line) {
            $p = explode('|', $line);
            if (count($p) >= 4 && strtoupper($p[0]) === $mac && (int)$p[3] > $now) { $auth = true; break; }
        }
    }
    out(true, [
        'ip' => $ip,
        'mac' => $mac !== '' ? $mac : 'NO_DETECTADA',
        'hostname' => $host,
        'randomized' => $rand,
        'authorized' => $auth,
    ]);
}

$body = json_decode((string)file_get_contents('php://input'), true) ?: [];
$user = trim((string)($body['username'] ?? ''));
$pass = (string)($body['password'] ?? '');

if ($mac === '') out(false, [], 'No se pudo identificar la direccion MAC del dispositivo.', 400);
if ($rand) out(false, [], 'MAC aleatoria detectada. Desactive Direccion MAC aleatoria en los ajustes Wi-Fi y vuelva a conectarse.', 403);
if (!preg_match('/^[A-Za-z0-9._-]{3,32}$/', $user) || $pass === '') out(false, [], 'Usuario o contrasena invalidos.', 400);
if (!is_file(USERS_FILE)) out(false, [], 'No hay cuentas de acceso configuradas en el router.', 403);

$matched = null;
foreach (file(USERS_FILE, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $line) {
    $p = explode('|', $line);
    if (count($p) >= 3 && strcasecmp($p[0], $user) === 0 && password_verify($pass, $p[1])) {
        $matched = ['user' => $p[0], 'hours' => max(1, (int)$p[2])];
        break;
    }
}

if ($matched === null) {
    out(false, [], 'Credenciales incorrectas.', 401);
}

$exp = time() + ($matched['hours'] * 3600);
$lines = [];
if (is_file(SESS_FILE)) {
    foreach (file(SESS_FILE, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $l) {
        if (!str_starts_with(strtoupper($l), $mac . '|')) $lines[] = $l;
    }
}
$lines[] = "{$mac}|{$matched['user']}|{$ip}|{$exp}";
file_put_contents(SESS_FILE, implode("\n", $lines) . "\n");

@shell_exec('/jffs/scripts/mac_acl.sh apply >/dev/null 2>&1');
if (is_file('/jffs/scripts/telegram_notify.sh')) {
    $msg = "Portal Cautivo: Acceso concedido a '{$matched['user']}' ({$mac} / {$ip}) por {$matched['hours']}h.";
    @shell_exec('/jffs/scripts/telegram_notify.sh ' . escapeshellarg($msg) . ' >/dev/null 2>&1 &');
}

out(true, ['authorized' => true, 'user' => $matched['user'], 'hours' => $matched['hours']]);
