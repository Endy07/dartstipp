# DartsTipp — következő session

## 🧭 BELÉPÉSI PONT (2026-12-03, este)
**Hol tartunk:** **élesben fut** baráti körnek: https://endy07.github.io/dartstipp/ (admin: a cím végére `#admin`;
a PIN a gépen, `tools/import.local.json` → `adminPin`). Supabase `dartstipp` (Frankfurt). A VB (2026-12-11 – 2027-01-03)
127 meccse fent, az 1. kör 64 párosítása kész, ülés szerinti zárással. Élő próba (belépés, tipp, rossz PIN, admin, törlés) OK.

**Bónusztippek (2026-12-03, élesben):** a VB-n „180-asok összesen” (legközelebbi 5/3/1) és „9 nyilasok száma” (0–4+, pontos 3,
eggyel mellé 1); dec. 11. 20:00-kor (magyar idő) zárnak; a fő ranglistába számít. **Az eredményt a VB végén az admin írja be**
(Admin → Bónuszkérdések) — a PDC-adatban nincs 180 / 9 nyilas. A **meccsenkénti „lesz-e 9 nyilas”** tippet a felhasználó még
átgondolja (a pontozás a kérdés: ha a „nem” is pontot ér, mindenki „nem”-et mond; javaslat volt: versenyenként 5 „igen”-zseton, +5 pont).

**Döntés (2026-12-03):** most **baráti kör** — nincs DataSportsAPI / Statorium / PDC-levél; a nyilvános kiadás a VB utánra marad.

**Automatika (2026-12-03):** **felhős import** a Supabase-ben (`supabase/felho-import.sql`, pg_cron 2 percenként, gép nélkül; élesítve,
a PDC a Supabase-ből is válaszol, az átalakítás 127/127 egyezett). Dec. 8-tól húzza a VB-t. Tartalék: a gépes Feladatütemező (5 perc).
**Zárásvédelem** javítva (a PDC a kezdés után a tényleges időt írja be → az elmúlt zárás nem tolódhat, nem nyílik újra meccs).
**Főpróba** a lejátszott PCF 2026-on: `node tests/db/probe-pcf.mjs .` (eredmény → pont OK). **Meghívó:** `docs/meghivo.md`.

**Következő (sorrendben):**
1. Dec. 8. után: Admin-oldal — „utolsó import” friss-e (2 percenként), nincs-e piros hibasor; `settings.pdc_last`.
2. Dec. 11. este: az első ülés — jön-e az eredmény (és milyen késéssel); a zárás 20:00-kor (magyar idő) tart-e.
3. A 2. kör párosításai (dec. 20-tól) az importtal jönnek — ellenőrizni.

**Félretéve:** statisztika / történet / profil (UfcTipp-szerű), magánligák (prémium), megosztás képként, emlékeztető (.ics);
nyilvános kiadás (adatlicenc, szolgáltató, domain, bevétel) — a VB után.
