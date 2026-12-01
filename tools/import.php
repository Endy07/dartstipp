<?php
// Verseny importálása a PDC-ből → data/t/<slug>.json (a demó módhoz is) és — --push-sal — a Supabase admin_sync függvényébe.
// Használat:
//   php tools/import.php vb-2026-27            csak a csomag elkészítése (data/t/vb-2026-27.json)
//   php tools/import.php vb-2026-27 --push     + feltöltés (tools/import.local.json: supabaseUrl, supabaseKey, adminPin)
//   php tools/import.php --active --push       minden aktív verseny, ami ma ±1 napon belül zajlik (ütemezett futáshoz)
// FIGYELEM: a PDC-forrás a zárt próbához való (lásd tools/lib/pdc.php fejléce).

require __DIR__ . '/lib/pdc.php';

$args = array_slice($argv, 1);
$push = in_array('--push', $args, true);
$force = in_array('--force', $args, true);
$activeMode = in_array('--active', $args, true);
$slugs = array_values(array_filter($args, fn($a) => $a[0] !== '-'));

$list = json_decode(file_get_contents(__DIR__ . '/../data/versenyek.json'), true)['tournaments'];
$bySlug = array_column($list, null, 'slug');

if ($activeMode) {
    $today = new DateTimeImmutable('today');
    foreach ($list as $t) {
        if (empty($t['active'])) continue;
        $from = (new DateTimeImmutable($t['starts_on']))->modify('-3 days');   // a sorsolás előre felkerül
        $to = (new DateTimeImmutable($t['ends_on']))->modify('+1 day');
        if ($today >= $from && $today <= $to) $slugs[] = $t['slug'];
    }
    if (!$slugs) { echo date('c') . " nincs aktív verseny\n"; exit(0); }
}
if (!$slugs) { fwrite(STDERR, "Adj meg egy verseny-slugot (data/versenyek.json) vagy --active.\n"); exit(2); }

$cache = __DIR__ . '/cache';
$ranks = pdc_rank_map(pdc_get(PDC_RANKINGS, $cache, 6 * 3600));
$cfg = null;
if ($push) {
    $cfgFile = __DIR__ . '/import.local.json';
    if (!is_file($cfgFile)) { fwrite(STDERR, "Hiányzik: tools/import.local.json (minta: import.local.example.json)\n"); exit(2); }
    $cfg = json_decode(file_get_contents($cfgFile), true);
}

$exit = 0;
foreach (array_unique($slugs) as $slug) {
    $t = $bySlug[$slug] ?? null;
    if (!$t) { fwrite(STDERR, "Ismeretlen verseny: $slug\n"); $exit = 1; continue; }
    $id = preg_replace('/^pdc:/', '', $t['source_ref'] ?? '');
    if ($id === '') { fwrite(STDERR, "$slug: nincs PDC-azonosító\n"); $exit = 1; continue; }
    try {
        $fx = pdc_get(PDC_FIXTURES . '?filter=' . rawurlencode("tournamentID:eq:$id") . '&page.size=500', $cache, 60);
    } catch (Throwable $e) { fwrite(STDERR, "$slug: " . $e->getMessage() . "\n"); $exit = 1; continue; }
    $payload = pdc_build_payload($fx, $t, $ranks);
    if ($force) $payload['force'] = true;
    if (!is_dir(__DIR__ . '/../data/t')) mkdir(__DIR__ . '/../data/t', 0777, true);
    file_put_contents(__DIR__ . "/../data/t/$slug.json", json_encode($payload, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) . "\n");
    // tartalomjegyzék a demó módnak (melyik versenynek van helyi adata)
    $idx = array_values(array_filter(array_map(fn($f) => basename($f, '.json'), glob(__DIR__ . '/../data/t/*.json')), fn($s) => $s !== '_index'));
    file_put_contents(__DIR__ . '/../data/t/_index.json', json_encode($idx, JSON_UNESCAPED_SLASHES) . "\n");
    $done = count(array_filter($payload['matches'], fn($m) => $m['status'] === 'done'));
    $known = count(array_filter($payload['matches'], fn($m) => $m['a'] && $m['b']));
    echo date('c') . " $slug: " . count($payload['matches']) . " meccs, $known párosítva, $done eredmény";
    if ($push) {
        $res = supabase_rpc($cfg, 'admin_sync', ['p_pin' => $cfg['adminPin'], 'p_payload' => $payload]);
        echo ' → ' . json_encode($res, JSON_UNESCAPED_UNICODE);
        if (isset($res['error'])) $exit = 1;
    }
    echo "\n";
}
exit($exit);

function supabase_rpc(array $cfg, string $fn, array $args): array {
    $url = rtrim($cfg['supabaseUrl'], '/') . "/rest/v1/rpc/$fn";
    $headers = "Content-Type: application/json\r\napikey: {$cfg['supabaseKey']}\r\n";
    if (!str_starts_with($cfg['supabaseKey'], 'sb_')) $headers .= "Authorization: Bearer {$cfg['supabaseKey']}\r\n";
    $ctx = stream_context_create(['http' => ['method' => 'POST', 'header' => $headers, 'content' => json_encode($args),
                                             'timeout' => 30, 'ignore_errors' => true]]);
    $body = @file_get_contents($url, false, $ctx);
    if ($body === false) return ['error' => 'Nincs kapcsolat a Supabase-zel.'];
    $j = json_decode($body, true);
    return is_array($j) ? $j : ['error' => 'Nem JSON válasz: ' . substr($body, 0, 200)];
}
