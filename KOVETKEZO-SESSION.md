# DartsTipp — következő session

## 🧭 BELÉPÉSI PONT (2026-12-03)
**Hol tartunk:** **élesben fut** baráti körnek: https://endy07.github.io/dartstipp/ (admin: a cím végére `#admin`;
a PIN a gépen, `tools/import.local.json` → `adminPin`). Supabase `dartstipp` (Frankfurt). A VB (2026-12-11 – 2027-01-03)
127 meccse fent, az 1. kör 64 párosítása kész, ülés szerinti zárással. Élő próba (belépés, tipp, rossz PIN, admin, törlés) OK.

**Döntés (2026-12-03):** most **baráti kör** — nincs DataSportsAPI / Statorium / PDC-levél; a nyilvános kiadás a VB utánra marad.

**Automatika:** Feladatütemező „DartsTipp import” 5 percenként (`tools\import-hidden.vbs`, napló `tools\logs\`); dec. 8-tól
kezdi a VB-t húzni. Csak bekapcsolt, bejelentkezett gépen fut — egyébként admin-bevitel.

**Következő (sorrendben):**
1. Dec. 11. este: figyelni az első ülést — jön-e az eredmény a PDC API-ból (és milyen késéssel), van-e `Live`-szerű állapot; napló.
2. A 2. kör párosításai (dec. 20-tól) az importtal jönnek — ellenőrizni.
3. Ha a gép nem lehet mindig bekapcsolva: az import átköltöztetése Supabase `pg_cron` + `http`-re (a UfcTipp mintája) — javaslat.

**Félretéve:** statisztika / történet / profil (UfcTipp-szerű), magánligák (prémium), megosztás képként, emlékeztető (.ics);
nyilvános kiadás (adatlicenc, szolgáltató, domain, bevétel) — a VB után.
