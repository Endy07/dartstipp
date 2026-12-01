<?php
// A PDC-válasz → DartsTipp-csomag átalakítás tesztje, hálózat nélkül (tests/fixtures/, 2026-12-01-i mentés).
// Futtatás: php tests/test-import.php
require __DIR__ . '/../tools/lib/pdc.php';

$fails = 0;
function ok($cond, $msg) { global $fails; if ($cond) { echo "OK    $msg\n"; } else { echo "HIBA  $msg\n"; $fails++; } }

// --- VB 2026/27: csak menetrend, az 1. kör párosítva
$wc = json_decode(file_get_contents(__DIR__ . '/fixtures/pdc-fixtures-wc.json'), true);
$t = ['slug' => 'vb-2026-27', 'name' => 'Világbajnokság 2026/27', 'kind' => 'wc', 'unit' => 'sets',
      'starts_on' => '2026-12-11', 'ends_on' => '2027-01-03', 'source_ref' => 'pdc:10873',
      'best_of' => ['1. kör' => 5, 'Döntő' => 13]];
$p = pdc_build_payload($wc, $t, ['40676' => 1]);
ok(count($p['matches']) === 127, '127 VB-meccs');
$r1 = array_values(array_filter($p['matches'], fn($m) => $m['round'] === '1. kör'));
ok(count($r1) === 64, '64 első körös meccs');
ok(count(array_filter($r1, fn($m) => $m['a'] && $m['b'])) === 64, 'az 1. kör mind párosítva');
ok($r1[0]['round_ord'] === 1, 'az 1. kör sorszáma 1');
$final = array_values(array_filter($p['matches'], fn($m) => $m['round'] === 'Döntő'))[0];
ok($final['round_ord'] === 7 && $final['a'] === null && $final['best_of'] === 13, 'döntő: 7. kör, még üres, best of 13');
ok($final['starts_at'] === '2027-01-03T20:00:00Z', 'a döntő kezdése UTC-ben (télen brit idő = UTC)');
ok($r1[0]['best_of'] === 5, '1. kör best of 5');
ok(count(array_filter($p['matches'], fn($m) => $m['status'] === 'done')) === 0, 'még nincs eredmény');
$littler = array_values(array_filter($p['darters'], fn($d) => $d['id'] === 'pdc:40676'))[0] ?? null;
ok($littler && $littler['name'] === 'Luke Littler' && $littler['ranking'] === 1 && $littler['country'] === 'GB-ENG', 'Littler: név, helyezés, ország');
ok(count($p['darters']) === 128, '128 dartsos');
ok(!isset($p['tournament']['best_of']), 'a csomag versenyadataiban csak a séma mezői');

// --- ülés szerinti zárás: dec. 11. esti ülés 19:00 GMT (első meccs 19:15) → mind a 4 meccs 19:00-kor zár
$d11 = array_values(array_filter($p['matches'], fn($m) => str_starts_with($m['starts_at'] ?? '', '2026-12-11')));
ok(count($d11) === 4 && count(array_unique(array_column($d11, 'lock_at'))) === 1 && $d11[0]['lock_at'] === '2026-12-11T19:00:00Z',
   'dec. 11.: 4 meccs, közös zárás 19:00 UTC');
$d12 = array_values(array_filter($p['matches'], fn($m) => str_starts_with($m['starts_at'] ?? '', '2026-12-12')));
$locks12 = array_values(array_unique(array_column($d12, 'lock_at')));
sort($locks12);
ok($locks12 === ['2026-12-12T12:30:00Z', '2026-12-12T19:00:00Z'], 'dec. 12.: délutáni (12:30) és esti (19:00) ülés külön zár');
ok(count(array_filter($p['matches'], fn($m) => $m['starts_at'] && $m['lock_at'] > $m['starts_at'])) === 0, 'egyik meccs sem zár a kezdése után');

// --- Players Championship Finals 2026: minden meccs lejátszva
$pcf = json_decode(file_get_contents(__DIR__ . '/fixtures/pdc-fixtures-pcf.json'), true);
$q = pdc_build_payload($pcf, ['slug' => 'pcf-2026', 'name' => 'PCF', 'kind' => 'major', 'unit' => 'legs',
                              'starts_on' => '2026-11-27', 'ends_on' => '2026-11-29', 'source_ref' => 'pdc:10872']);
ok(count($q['matches']) === 63 && count(array_filter($q['matches'], fn($m) => $m['status'] === 'done')) === 63, '63/63 eredmény');
$fin = array_values(array_filter($q['matches'], fn($m) => $m['round'] === 'Döntő'))[0];
ok($fin['winner'] === 'A' && $fin['score_a'] === 11 && $fin['score_b'] === 8, 'PCF döntő: Schindler 11–8 (A nyer)');
$bad = array_filter($q['matches'], fn($m) => $m['status'] === 'done' && (($m['winner'] === 'A') !== ($m['score_a'] > $m['score_b'])));
ok(count($bad) === 0, 'minden eredménynél az állás és a győztes egyezik');

// --- időzóna: nyári brit idő
ok(pdc_time_utc('2027-07-17', '19:00:00') === '2027-07-17T18:00:00Z', 'nyári brit idő → UTC −1 óra');

echo $fails ? "\n$fails HIBA\n" : "\nMinden teszt rendben.\n";
exit($fails ? 1 : 0);
