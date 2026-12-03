<?php
// A PDC hivatalos oldalának (pdc.tv) háttér-API-ja → DartsTipp-csomag (admin_sync formátum, lásd README).
// FIGYELEM (2026-12-01): az API nem nyilvános termék; a pdc.tv feltételei üzleti célra írásos engedélyt kérnek.
// Ezért ez az illesztő a zárt próbához és fejlesztéshez való; a nyilvános kiadás automatikájához engedély vagy
// licencelt forrás kell (docs/2026-12-01-adatforras-felmeres.md). A csomag formátuma forrásfüggetlen.

const PDC_FIXTURES = 'https://fixtures.darts.web.gc.pdcservices.co.uk/v2';
const PDC_CALENDAR = 'https://tournaments.darts.web.gc.pdcservices.co.uk/v2/calendar';
const PDC_RANKINGS = 'https://rankings.darts.web.gc.pdcservices.co.uk/v2/2YEAR?page.size=250';

// Kör magyar neve a PDC „stage” nevéből
function pdc_round_name(string $stage): string {
    static $map = [
        'Last 128' => '1. kör', 'Last 64' => '2. kör', 'Last 32' => '3. kör', 'Last 16' => 'Nyolcaddöntő',
        'Quarter-Final' => 'Negyeddöntő', 'Semi-Final' => 'Elődöntő', 'Final' => 'Döntő',
    ];
    return $map[$stage] ?? $stage;
}

// A PDC időpontja brit helyi idő (télen = UTC) → ISO 8601 UTC. Hiányzó időnél null.
function pdc_time_utc(?string $date, ?string $time, string $tz = 'Europe/London'): ?string {
    if (!$date || !$time) return null;
    $dt = new DateTimeImmutable("$date $time", new DateTimeZone($tz));
    return $dt->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d\TH:i:s\Z');
}

function pdc_darter(array $p, array $ranks): ?array {
    if (empty($p['participantID'])) return null;
    $id = 'pdc:' . $p['participantID'];
    return [
        'id' => $id,
        'name' => trim(($p['firstName'] ?? '') . ' ' . ($p['lastName'] ?? '')),
        'nickname' => $p['nickname'] ?? null,
        'country' => $p['countryCode'] ?? null,
        'ranking' => $ranks[$p['participantID']] ?? null,
    ];
}

/**
 * A fixtures-válaszból (JSON tömb) a csomag. $t: a verseny adatai a data/versenyek.json-ból
 * (slug, name, kind, unit, starts_on, ends_on, source_ref, opcionálisan best_of: {kör neve: N}).
 * $ranks: participantID => világranglista-helyezés.
 */
function pdc_build_payload(array $fixtures, array $t, array $ranks = []): array {
    $rows = $fixtures['data'] ?? [];
    // a körök sorrendje: a legkorábbi kezdésük szerint
    $first = [];
    foreach ($rows as $r) {
        $a = $r['attributes'];
        $stage = $a['stage']['name'] ?? '?';
        $k = ($a['startDate'] ?? '9999') . ' ' . ($a['startTime'] ?? '');
        if (!isset($first[$stage]) || $k < $first[$stage]) $first[$stage] = $k;
    }
    asort($first);
    $ord = array_flip(array_keys($first));

    $darters = [];
    $matches = [];
    foreach ($rows as $r) {
        $a = $r['attributes'];
        $p1 = pdc_darter($a['participant1'] ?? [], $ranks);
        $p2 = pdc_darter($a['participant2'] ?? [], $ranks);
        foreach ([$p1, $p2] as $p) if ($p) $darters[$p['id']] = $p;
        $round = pdc_round_name($a['stage']['name'] ?? '?');
        $m = [
            'id' => 'pdc:' . $r['id'],
            'round' => $round,
            'round_ord' => ($ord[$a['stage']['name'] ?? '?'] ?? 0) + 1,
            'starts_at' => pdc_time_utc($a['startDate'] ?? null, $a['startTime'] ?? null, $t['tz'] ?? 'Europe/London'),
            'a' => $p1['id'] ?? null,
            'b' => $p2['id'] ?? null,
            'best_of' => $t['best_of'][$round] ?? null,
            'status' => 'open',
        ];
        // eredmény: csak egyértelmű adatból (Result + győztes, aki az egyik fél)
        if (($a['status'] ?? '') === 'Result' && $p1 && $p2) {
            $w = $a['winnerParticipantID'] ?? null;
            $winner = $w === null ? null : ('pdc:' . $w === $p1['id'] ? 'A' : ('pdc:' . $w === $p2['id'] ? 'B' : null));
            if ($winner) {
                $m['status'] = 'done';
                $m['winner'] = $winner;
                $m['score_a'] = $a['participant1Score'] ?? null;
                $m['score_b'] = $a['participant2Score'] ?? null;
            }
        }
        $matches[] = $m;
    }
    usort($matches, fn($x, $y) => [$x['round_ord'], $x['starts_at'] ?? 'z', $x['id']] <=> [$y['round_ord'], $y['starts_at'] ?? 'z', $y['id']]);
    pdc_session_locks($matches);

    $tour = array_intersect_key($t, array_flip(['slug', 'name', 'kind', 'unit', 'starts_on', 'ends_on', 'source_ref']));
    // a felhős húzás (supabase/felho-import.sql) ugyanezekkel számol: időzóna, körönkénti meccshossz
    $tour['conf'] = ['tz' => $t['tz'] ?? 'Europe/London'] + (empty($t['best_of']) ? [] : ['best_of' => $t['best_of']]);
    return ['tournament' => $tour, 'darters' => array_values($darters), 'matches' => $matches];
}

/**
 * Ülés szerinti zárás (2026-12-01): a PDC meccsenkénti időpontja csak becslés — egy gyors meccs után a következő
 * korábban kezdődhet. Ezért egy ülés minden meccse az ülés ELSŐ meccsének kezdésekor zár (lock_at).
 * Ülés = időrendben egymást követő meccsek, ahol két szomszéd között legfeljebb 3 óra telik el
 * (a VB délutáni ülése 12:30-kor, az esti 19:00-kor kezdődik: köztük több mint 3 óra a rés).
 */
function pdc_session_locks(array &$matches, int $gapSec = 3 * 3600): void {
    $idx = array_keys(array_filter($matches, fn($m) => !empty($m['starts_at'])));
    usort($idx, fn($i, $j) => strcmp($matches[$i]['starts_at'], $matches[$j]['starts_at']));
    $sessionStart = null;
    $prev = null;
    foreach ($idx as $i) {
        $t = strtotime($matches[$i]['starts_at']);
        // az első meccs becsült ideje előtt 15 perccel kezdődik az ülés (VB: 19:00 GMT ülés, első meccs 19:15)
        if ($prev === null || $t - $prev > $gapSec) $sessionStart = gmdate('Y-m-d\TH:i:s\Z', $t - 15 * 60);
        $matches[$i]['lock_at'] = $sessionStart;
        $prev = $t;
    }
}

// participantID => helyezés a 2YEAR (világranglista) válaszból
function pdc_rank_map(array $rankings): array {
    $out = [];
    foreach ($rankings['data']['attributes']['positions'] ?? [] as $p) {
        $id = $p['participant']['participantID'] ?? null;
        if ($id !== null) $out[$id] = (int) $p['position'];
    }
    return $out;
}

// Egyszerű, gyorsítótárazó letöltő (kíméletesen: $maxAge másodpercig a gyorsítótárból)
function pdc_get(string $url, string $cacheDir, int $maxAge = 300): array {
    if (!is_dir($cacheDir)) mkdir($cacheDir, 0777, true);
    $file = $cacheDir . '/' . md5($url) . '.json';
    if (is_file($file) && time() - filemtime($file) < $maxAge) {
        return json_decode(file_get_contents($file), true);
    }
    $ctx = stream_context_create(['http' => ['timeout' => 20, 'header' => "User-Agent: DartsTipp/0.1\r\nAccept: application/json\r\n"]]);
    $body = @file_get_contents($url, false, $ctx);
    if ($body === false) throw new RuntimeException("Letöltési hiba: $url");
    $j = json_decode($body, true);
    if (!is_array($j)) throw new RuntimeException("Nem JSON válasz: $url");
    file_put_contents($file, $body);
    return $j;
}
