<?php
// Segéd a tests/db/probe-pcf.mjs-hez: egy mentett PDC-válaszból a PHP-s csomag (rangsor nélkül), JSON-ban a kimenetre.
// Használat: php tests/db/php-payload.php <fixtures.json> <verseny-slug>
require __DIR__ . '/../../tools/lib/pdc.php';
$fx = json_decode(file_get_contents($argv[1]), true);
$list = json_decode(file_get_contents(__DIR__ . '/../../data/versenyek.json'), true)['tournaments'];
$t = array_column($list, null, 'slug')[$argv[2]];
echo json_encode(pdc_build_payload($fx, $t, []), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
