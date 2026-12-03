# DartsTipp

Ingyenes tippjáték a PDC televíziós darts-versenyeinek meccseire (először a 2026/27-es világbajnokság, dec. 11. – jan. 3.):
mindenki megtippeli, ki nyer, az ülés kezdetéig; minden jó tipp 1 pont; ranglista versenyenként és összesítve. Pont, nem pénz.
Mobil-első statikus webapp (GitHub Pages) + Supabase (adatok, szabályok). A UfcTipp mintájára, saját kóddal.

## Helyben
`http://localhost/2026/DartsTipp/` — amíg a `js/config.js` üres, **demó módban** fut (az adat a böngészőben él).
- `?demo` — élesben is demót kér; `?now=2026-12-11T19:05:00Z` — demóban eltolja az „időt" (zárás kipróbálása).
- Admin: a cím végére `#admin` (demóban a PIN `0000`).
- A CSS/JS hivatkozások `?v=N` verziót kapnak (`index.html`); módosítás után emeld.

## Szabályok (a felhasználó döntései, 2026-12-01 — `docs/2026-12-01-dontesek.md`)
- Csak a győztes számít, **1 pont**. Elmaradt meccs / visszalépés (`void`): senki nem kap pontot.
- **Zárás: az ülés kezdetekor** (`matches.lock_at`). A PDC meccsenkénti időpontja csak becslés, egy gyors meccs után a következő
  korábban kezdődhet — ezért az ülés minden meccse az ülés első meccse előtt 15 perccel zár (a VB-n ez a hivatalos ülés-kezdés,
  pl. 19:00 GMT). Az admin bármikor zárhat / újranyithat.
- Mások tippje csak a meccs végén látszik. Párosítás-változásnál a nyitott meccs tippjei törlődnek.
- **Bónuszkérdések** (2026-12-03): versenyenként, az első ülés előtt zárnak; az adminban egy gombbal: „180-asok összesen” (legközelebbi 5/3/1 pont)
  és „9 nyilasok száma” (0–4+, pontos 3, eggyel mellé 1). Az eredményt az admin írja be a verseny végén (a PDC-adatban nincs 180 / 9 nyilas).
  A bónusz a fő ranglistába számít, külön oszlopban látszik. A meccsenkénti „lesz-e 9 nyilas” tipp: a felhasználó még átgondolja.
- Hatókör: TV-s PDC-versenyek + European Tour (`data/versenyek.json`, adat — `active: false`-szal kivehető).

## Felépítés
| Hely | Mi |
|---|---|
| `index.html`, `css/app.css`, `js/app.js` | felület (meccsek napokra bontva, ranglista, szabályok, admin) |
| `js/api.js` | háttér: Supabase RPC vagy demó (localStorage) — ugyanaz a felület |
| `js/config.js` | Supabase URL + **publishable** kulcs (a secret soha), alapverseny |
| `supabase/schema.sql` | táblák + függvények; minden a függvényeken át (RLS, policy nélkül) |
| `supabase/test-001.sql` | adatbázis-teszt (visszagörget; Supabase SQL-szerkesztőben is futtatható) |
| `data/versenyek.json` | a verseny-lista (`tools/naptar.php` készíti a PDC-naptárból) |
| `data/t/<slug>.json` | egy verseny importcsomagja (a demó is ebből olvas) |
| `tools/import.php`, `tools/lib/pdc.php` | PDC → importcsomag → `admin_sync` |

## Importcsomag (`admin_sync` bemenete — forrásfüggetlen, kézzel is írható)
```json
{ "tournament": { "slug": "vb-2026-27", "name": "Világbajnokság 2026/27", "kind": "wc", "unit": "sets",
                  "starts_on": "2026-12-11", "ends_on": "2027-01-03", "source_ref": "pdc:10873" },
  "darters": [ { "id": "pdc:40676", "name": "Luke Littler", "nickname": "The Nuke", "country": "GB-ENG", "ranking": 1 } ],
  "matches": [ { "id": "pdc:518...", "round": "1. kör", "round_ord": 1, "starts_at": "2026-12-11T21:15:00Z",
                 "lock_at": "2026-12-11T19:00:00Z", "a": "pdc:40676", "b": "pdc:...", "best_of": 5,
                 "status": "open | done", "winner": "A | B | void", "score_a": 3, "score_b": 1 } ],
  "force": false }
```
Szabályok: a kézi (admin) döntésű meccshez nem nyúl; lejátszott meccs párosítását nem írja át; eredményt csak `done` + egyértelmű
győztes esetén ír; ha egyszerre több mint 2 tippelt, nyitott meccs párosítása változna, elutasít (`force: true` átengedi).

## Eszközök
- `php tools/naptar.php 2027 --merge` — a verseny-lista frissítése a PDC-naptárból (a kézi `active`/`tz`/`best_of` megmarad).
- `php tools/import.php vb-2026-27 [--push]` — csomag a `data/t/`-be; `--push`: feltöltés (`tools/import.local.json`:
  `supabaseUrl`, `supabaseKey`, `adminPin` — **nincs verziókövetve**). `--active`: a ma zajló aktív versenyek (ütemezett futáshoz).
- **Adatforrás:** a PDC háttér-API-ja a zárt próbához való; nyilvános, bevételes működéshez engedély vagy licencelt forrás kell
  (`docs/2026-12-01-adatforras-felmeres.md`). Az időzóna a PDC-adatban brit idő; UK-n kívüli helyszínnél (European Tour) **ellenőrizendő**.

## Tesztek
- `php tests/test-import.php` — PDC-válasz → csomag (mentett válaszokon, hálózat nélkül), benne az ülés szerinti zárás.
- `node tests/db/run.mjs .` — a séma, a `supabase/test-001.sql` (alap) és a `test-002.sql` (bónuszkérdések) valódi Postgresen (PGlite, szerver és port nélkül; egyszer `cd tests/db && npm install`).
- `node tests/db/probe-pcf.mjs .` — főpróba a lejátszott Players Championship Finals 2026-on: eredménylánc és pontok, idempotencia,
  zárásvédelem, az SQL-átalakító = PHP (mindkét mentett válaszon), a felhős húzás pg_net-utánzattal (PHP kell hozzá; `PHP` környezeti változó).

## Élesben (2026-12-03)
- **Játék:** https://endy07.github.io/dartstipp/ · repó: https://github.com/Endy07/dartstipp (publikus, Pages: `main`, `/`)
- **Supabase:** projekt `dartstipp` (`iohraipyqgmlrjnktdbx`, eu-central-1 / Frankfurt, ingyenes). Séma + `test-001` OK.
- **Admin-PIN:** véletlen 8 jegyű, csak a gépen: `tools/import.local.json` → `adminPin` (verziókövetésen kívül); az adatbázisban bcrypt-lenyomat.
  Új PIN: a `…` helyére a lenyomatot vagy a lenti `crypt(...)` sort.
- **Felhős import (2026-12-03, fő út):** `supabase/felho-import.sql` — pg_cron 2 percenként `pdc_tick()`: pg_net-tel lekéri a PDC-t,
  `pdc_payload()` (a PHP-átalakító SQL-párja) → `sync_apply()`. Aktív: a verseny előtt 3 nappal – utána 1 nappal (a VB-n dec. 8-tól).
  Állapot: `settings` `pdc_last` / `pdc_last_error` / `last_sync`; a hiba az admin-oldalon is látszik. Leállítás: `select cron.unschedule('dartstipp-pdc');`
  Új versenynél egyszer a gépről kell feltölteni (`import.php <slug> --push`): ez viszi fel a versenyt és a `sync_conf`-ot (tz, best_of).
- **Gépes import (tartalék):** Feladatütemező „DartsTipp import”, 5 percenként `wscript tools\import-hidden.vbs` (csak bejelentkezett
  felhasználóval fut). Ugyanazt írja, mint a felhős; párhuzamosan futhatnak. Napló: `tools\logs\`.
- **Zárásvédelem:** a PDC a kezdés után a tényleges időt írja be; az import egy már elmúlt zárást nem tol későbbre (nem nyit újra meccset).
- **Meghívó a baráti körnek:** `docs/meghivo.md`.

## Telepítés lépései (egyszer megtörtént; újrahúzáshoz)
1. Supabase: új projekt (EU / Frankfurt régió) → SQL Editor: `supabase/schema.sql`, majd `test-001.sql` („OK").
2. Admin-PIN (a `…` helyére a saját PIN — a repóba nem kerül):
   `insert into settings (key, value) values ('admin_pin_hash', extensions.crypt('…', extensions.gen_salt('bf'))) on conflict (key) do update set value = excluded.value;`
3. Project Settings → API keys: URL + publishable kulcs a `js/config.js`-be.
4. GitHub: új repó `dartstipp` → push → Settings → Pages → `main`, `/ (root)`.
5. `tools/import.local.json` kitöltése (minta: `import.local.example.json`), `php tools/import.php vb-2026-27 --push`.
6. Ütemezés (Feladatütemező) a VB idejére: „DartsTipp import”, 5 percenként `wscript tools\import-hidden.vbs` (ablak nélkül,
   napló: `tools\logs\import-ÉÉÉÉ-HH.log`; verseny előtt 3 nappal kezd, utána 1 nappal áll le). Kézi futtatás: `tools\import.cmd`.

## Jog és üzlet
`docs/jog-es-uzlet.md` — szerencsejáték-jog (pont, nem pénz), márka (nincs PDC-logó, nincs fogadóiroda-szponzornév), GDPR, bevételi terv.
Betűk: Barlow / Barlow Condensed (SIL OFL 1.1, `css/fonts/OFL-*.txt`), helyben kiszolgálva.
