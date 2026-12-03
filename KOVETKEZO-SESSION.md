# DartsTipp — következő session

## 🧭 BELÉPÉSI PONT (2026-12-01 este)
**Hol tartunk:** az MVP helyben kész és tesztelt (demó: `http://localhost/2026/DartsTipp/?demo`, admin `#admin`, PIN `0000`).
A VB (2026-12-11 – 2027-01-03) 1. körének 64 meccse importálva, ülés szerinti zárással. Élesben még **nem fut** (nincs repó / Supabase).

**Kész:** adatforrás-felmérés (`docs/2026-12-01-adatforras-felmeres.md`), döntések (`docs/2026-12-01-dontesek.md`),
jog és üzlet (`docs/jog-es-uzlet.md`), séma + DB-teszt (PGlite), import (PDC), verseny-lista 2026–2027 (93 verseny), felület.

**Következő (sorrendben):**
1. Élesítés a felhasználóval: GitHub-repó `dartstipp` + Pages, Supabase-projekt (EU), séma, admin-PIN, `config.js`, első import — **jóváhagyás + a felhasználó fiókjai kellenek**.
2. Ütemezett import a VB idejére: a szkript kész (`tools\import-hidden.vbs`, kipróbálva); a Feladatütemező-feladatot az élesítés után kell felvenni.

**Döntés (2026-12-03):** most **baráti kör** — nincs DataSportsAPI / Statorium / PDC-levél; a nyilvános kiadás a VB utánra marad.
3. Dec. 11-én mérni: ad-e a PDC API játék közben `Live`-szerű állapotot, és milyen gyorsan jön az eredmény.
4. A 2. kör párosításai (dec. 20-tól) az importtal jönnek — ellenőrizni.

**Félretéve:** statisztika / történet / profil (UfcTipp-szerű), magánligák (prémium), megosztás képként, emlékeztető (.ics).

**A felhasználó döntésére vár:** DataSportsAPI-próbafiók, Statorium-ajánlat, PDC-levél; ki a szolgáltató (könyvelő); domain; bevételi sorrend.
