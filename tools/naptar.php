<?php
// A verseny-lista (data/versenyek.json) előállítása a PDC naptárából, a felhasználó hatókörével (2026-12-01):
// TV-s versenyek (kategória 2 és 3, isTelevised) + a European Tour (típus 14), floor-versenyek nélkül.
// A kimenet ADAT: kézzel szerkeszthető (kivehető / betehető verseny), az import ebből dolgozik.
// Használat: php tools/naptar.php 2027 [--merge]   (--merge: a meglévő kézi mezőket — pl. active — megtartja)

require __DIR__ . '/lib/pdc.php';

$season = (int) ($argv[1] ?? date('Y'));
$merge = in_array('--merge', $argv, true);
$out = __DIR__ . '/../data/versenyek.json';

$cal = pdc_get(PDC_CALENDAR . "?seasonID=$season&filter=" . rawurlencode('tournamentCategoryID:in:2,3,4') . '&page.size=1000',
               __DIR__ . '/cache', 3600);

$kinds = ['1' => 'wc', '3' => 'pl', '54' => 'pl', '14' => 'et', '18' => 'ws'];
$wcBestOf = ['1. kör' => 5, '2. kör' => 5, '3. kör' => 7, 'Nyolcaddöntő' => 7, 'Negyeddöntő' => 9, 'Elődöntő' => 11, 'Döntő' => 13];

$list = [];
foreach ($cal['data'] ?? [] as $t) {
    $a = $t['attributes'];
    $type = (string) $a['tournamentTypeID'];
    $isEt = $type === '14';
    $isTv = !empty($a['isTelevised']) && in_array((string) $a['tournamentCategoryID'], ['2', '3'], true);
    if (!$isEt && !$isTv) continue;                       // floor-verseny: kimarad
    $kind = $kinds[$type] ?? 'major';
    $name = preg_replace('/^\d{4}(\/\d{2})?\s+/', '', $a['name']);
    $name = preg_replace('/^ET(\d+)\s*-\s*/', 'European Tour $1 – ', $name);
    $name = preg_replace('/^Premier League Night (\d+)$/', 'Premier League, $1. este', $name);
    $name = preg_replace('/^Premier League Finals$/', 'Premier League döntő', $name);
    $slugBase = strtolower(trim(preg_replace('/[^a-z0-9]+/i', '-', $name), '-'));
    $slug = $slugBase . '-' . substr($a['startDate'], 0, 4);
    if ($kind === 'wc' && preg_match('/^(\d{4})\/(\d{2})/', $a['name'], $mm)) {   // a VB két évre nyúlik: 2026/27
        $name = "Világbajnokság {$mm[1]}/{$mm[2]}";
        $slug = "vb-{$mm[1]}-{$mm[2]}";
    }
    $e = [
        'slug' => $slug,
        'name' => $name,
        'kind' => $kind,
        'unit' => in_array($type, ['1', '6'], true) ? 'sets' : 'legs',   // VB és World Grand Prix: szett
        'starts_on' => $a['startDate'],
        'ends_on' => $a['endDate'],
        'source_ref' => 'pdc:' . $t['id'],
        'venue' => trim(($a['venue'] ?? '') . ', ' . ($a['city'] ?? ''), ', '),
        'tz' => 'Europe/London',     // a PDC időpontja brit idő — UK-n kívüli helyszínen ELLENŐRIZENDŐ (az első ilyen versenynél)
        'active' => true,
    ];
    if ($kind === 'wc') $e['best_of'] = $wcBestOf;
    $list[] = $e;
}

if ($merge && is_file($out)) {
    $old = [];
    foreach (json_decode(file_get_contents($out), true)['tournaments'] ?? [] as $o) $old[$o['source_ref']] = $o;
    foreach ($list as &$e) if (isset($old[$e['source_ref']])) $e = array_merge($e, array_intersect_key($old[$e['source_ref']], array_flip(['active', 'tz', 'best_of', 'name', 'slug'])));
    unset($e);
    // a régi lista más szezonjai megmaradnak
    foreach ($old as $ref => $o) if (!in_array($ref, array_column($list, 'source_ref'), true)) $list[] = $o;
}
usort($list, fn($x, $y) => [$x['starts_on'], $x['slug']] <=> [$y['starts_on'], $y['slug']]);

file_put_contents($out, json_encode(['updated' => date('Y-m-d'), 'note' => 'Hatókör: TV-s PDC-versenyek + European Tour (a felhasználó döntése, 2026-12-01). active=false: kimarad.',
    'tournaments' => $list], JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) . "\n");
echo count($list) . " verseny → data/versenyek.json\n";
