# CLAUDE.md — DartsTipp (PDC darts tippjáték, kereskedelmi kiadásra)

Magyarul beszélünk. A projektet a pult (`C:\xampp\htdocs\Claude`) indította 2026-12-01-én a felhasználó diktálásából.
**A teljes terv: `docs\2026-12-01-dartstipp-terv.md`** (hatókör, alap, adatforrás, pénzkeresés, ütemezés) — ezt olvasd el először,
utána `C:\Claude-memoria\README.md`, és a mintaprojektet: `C:\xampp\htdocs\2026\UfcTipp\` (`CLAUDE.md`, `README.md`, `KEPESSEGEK.md`).

## A felhasználó szavai (szó szerint)
„kellene egy ugyanolyan, mint a UFC tip, csak dartsosba. Kimondottan a PDC darts világbajnokság meccseire … csak most fog indulni 11-én.
Utána viszont az összes major tornánál lehessen fogadni mindig minden gálára. Csak a nagy eseményeket akarjuk, a European tourokat,
csak a televíziós versenyekre, a floorosok nem érdekelnek."
„ezt ki kellene adnunk, mert kereskedelmi forgalomból darts világbajnokságra, hogy használják az emberek, és valahogy pénzt kellene
csinálnunk ebből. Azt is találjuk ki."

## Feladatok sorrendje
1. **Felmérés (1–2 óra):** adatforrás (sorsolás/menetrend, élő állapot, eredmény; kereskedelmi használat feltételei) — rövid jelentés a felhasználónak.
2. **Jog és üzlet:** `docs\jog-es-uzlet.md` (szerencsejáték-jog HU: pont igen, belépődíj/pénznyeremény nem; márka/fotó; adat-ToS; GDPR) + a bevételi terv finomítása. A felhasználó dönt.
3. **MVP a VB-re** (az első meccs előtt, dec. 11): mobil-első web-app, tipp a kezdésig, ranglista, admin eredmény-bevitel + automata, ha az adatforrás engedi.
4. Utána a többi major (verseny-lista adatként), szponzor/affiliate/prémium a terv szerint.

## Szabályok
- Pont, **nem pénz**: nincs belépődíj, nincs pénznyeremény, a nyeremény nem a tipp szerencséjétől függő pénzösszeg. Kétség esetén előbb a felhasználó.
- Ne használj PDC-logót és versenyzői fotót engedély nélkül; „nem hivatalos, nem áll kapcsolatban a PDC-vel" nyilatkozat kell.
- Autonómia 1: helyben commitolhatsz; push / GitHub / Supabase-projekt / Pages / domain / fizetős szolgáltatás / szerződés **jóváhagyás nélkül nincs**.
- A UfcTipp éles részéhez nem nyúlsz (csak olvasod); a kódját ne másold át „élőben" — a saját repódba vedd át, és dokumentáld.
- Szervert csak foglalt porton: `node C:\Claude-memoria\kozos\portok.js foglal dartstipp "<mire>"`.
- Fájlt Write / Edit eszközzel írj, ne heredoc-kal; többsoros commit: `git commit -F`.
- A jóváhagyott tervet azonnal fájlba (`docs\<dátum>-terv.md`); kevés kérdés, mindig javaslattal.
- Memória: lap `C:\Claude-memoria\projektek\dartstipp.md`, napló `naplo\<dátum>\dartstipp.md`.
