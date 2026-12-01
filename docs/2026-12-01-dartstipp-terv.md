# DartsTipp — terv (2026-12-01, a felhasználó diktálása alapján)

**Mi ez:** a UfcTipp párja darts-ra: tippjáték a PDC televíziós versenyeinek meccseire. Pont, nem pénz. Először a **PDC
világbajnokság** (a felhasználó szerint dec. 11-én indul; a session ellenőrzi a pontos dátumot és a sorsolást), utána az összes
nagy TV-s verseny. A felhasználó szerint **kereskedelmi kiadás lesz: nyilvános, és pénzt kell belőle csinálni.**

## A felhasználó szavai (szó szerint)
- „kellene egy ugyanolyan, mint a UFC tip, csak dartsosba. Kimondottan a PDC darts világbajnokság meccseire … csak most fog indulni 11-én. Utána viszont az összes major tornánál lehessen fogadni mindig minden gálára. Csak a nagy eseményeket akarjuk, a European tourokat, csak a televíziós versenyekre, a floorosok nem érdekelnek."
- „ezt ki kellene adnunk, mert kereskedelmi forgalomból darts világbajnokságra, hogy használják az emberek, és valahogy pénzt kellene csinálnunk ebből. Azt is találjuk ki."

## Hatókör (a pult javaslata — a felhasználó igenjére vár, a session előbb listát ír)
- **Benne:** világbajnokság, Premier League, Masters, UK Open, World Matchplay, World Grand Prix, Grand Slam, Players Championship
  Finals, European Championship, World Series Finals, **European Tour** versenyek (a felhasználó külön kérte), + javaslatként
  World Cup of Darts, Champions League of Darts.
- **Kint:** Players Championship floor versenyek, Challenge Tour, Development Tour, minden nem TV-s „floor" esemény.
- Mikor mi van TV-n: a PDC naptára; a lista a projektben adat (nem kódba égetve), hogy a felhasználó szerkeszthesse.

## Alap (a UfcTipp mintájára — a UfcTippet nem módosítjuk, a kódot ott olvassuk)
- Mobil-első web-app, becenév + PIN, tipp a meccs kezdetéig, mások tippje a meccs végén, pontverseny barátok közt és nyilvános ranglista.
- Hol: GitHub Pages + Supabase (új projekt / új repó `dartstipp`; a session ellenőrzi a Supabase ingyenes keret korlátját, ill. hogy a kereskedelmi forgalomhoz mi kell).
- Pontozás (javaslat): győztes 1 pont; pontos eredmény (pl. 4–1 szett/leg) +1 bónusz — a UfcTipp módtippjének mása. A VB-n szettek, máshol legek.
- Zárás: darts-nál nincs „bevonulás → harc" jel; a session felméri: az óraszerinti kezdés, a „live" állapot az adatforrásban, admin „Zárás most" gomb. Az admin felülbírálás kötelező.
- Versenyzői adat: világranglista, 3-dart átlag, kiszálló %, 180-ak, nemzetiség (zászló), utolsó eredmények, egymás elleni mérleg.

## Adatforrás (ELSŐ feladat: megvalósíthatósági felmérés, 1–2 óra)
A PDC-nek nincs nyilvános API-ja. Jelöltek: pdc.tv menetrend, Sofascore / Flashscore (nem hivatalos), ESPN (darts-ra gyenge), dartsdatabase.co.uk,
DartConnect élő. Mérni kell: sorsolás/menetrend, élő állapot, végeredmény; megbízhatóság; **és hogy kereskedelmi célra szabad-e használni
(ToS)**. Tartalék, ami mindig megy: admin kézzel viszi be a sorsolást és az eredményt (a VB-n ~2 hét, napi néhány meccs: belefér).

## PÉNZKERESÉS — a kereskedelmi kiadás feltételei és javaslatok
**Kapuk (a pénzkeresés előtt, a session a 2. lépésben megírja őket `docs\jog-es-uzlet.md`-be, a felhasználó dönt):**
1. **Szerencsejáték-jog (Magyarország):** a pontokért játszott tipp nem szerencsejáték, de ha belépődíj fejében pénz- vagy értéknyeremény jár, az a szerencsejáték-szabályozás (Gjt.) alá eshet — engedély nélkül tilos. **Ezért: nincs belépődíj a versenybe, nincs pénznyeremény, a nyeremény nem a tipp eredményétől függő pénzösszeg.** Jogász/NAV-szintű megerősítést a felhasználó kér, ha nyereményjátékot akar.
2. **Márka és tartalom:** a „PDC", a versenyek nevei és logói védettek — a nevet leíró módon szabad használni („nem hivatalos"), logót, versenyzői fotót **nem** (a fotók jogdíjasak; zászló + monogram vagy saját illusztráció). Kell: „nem áll kapcsolatban a PDC-vel" nyilatkozat.
3. **Adat:** kereskedelmi használat az adatforrás szabályai szerint (lásd fent); saját adatbázis a tényadatokból (név, párosítás, eredmény) általában szabad, de a forrás oldalát nem tükrözzük.
4. **GDPR / ÁSZF / adatkezelés:** nyilvános, regisztrált felhasználók (becenév, PIN; email nem kell → kevesebb adat). Cookie-banner, ha hirdetés lesz.

**Bevételi javaslatok (a pult véleménye, sorrendben):**
- **A. Szponzor és helyi partner** — a legtisztább: egy sportbár, dartsbolt (tű, tábla), sörmárka mint „a verseny fő támogatója", banner + ranglista-nyeremény (a **szponzor ad ajándékot**, pl. nyíl-szett, nem pénz, és nem a tipp-szerencsén múlik — rangsor-alapú jutalom). Ez jogilag a legbiztonságosabb.
- **B. Affiliate** — dartsfelszerelés-webshopok partnerprogramja (nyilak, táblák): link a versenyzők „felszerelése" kártyáján; jutalék minden eladás után. Alacsony költség, rövid távon kevés.
- **C. Hirdetés (AdSense)** — a forgalommal arányos; mobil-első oldalon zavaró, és a GDPR-bannert kéri; csak ha nagy a forgalom.
- **D. Prémium (nem a tippért!)** — pl. saját magánliga/csoport testreszabása, részletes statisztika, hirdetésmentes mód; havi/szezon-bérlet. Ez nem játék-belépő, mert a tippelés ingyenes marad.
- **E. Fogadóirodai partner** (lead-gen): jutalék a regisztrációkért — **magas jogi és erkölcsi kockázat** (szerencsejáték-reklám korlátozás Magyarországon), alapból **nem** javaslom.
- **Növekedés (hogy legyen mit eladni):** meghívó-link, megosztható ranglista-kép, ismétlődő „szezon" a nagy versenyek közt, push/e-mail emlékeztető a zárás előtt.

**Javaslat:** indulás ingyen és hirdetés nélkül a VB-n (felhasználószám + tanulság), közben szponzor keresése (A) és affiliate (B); a prémiumot (D) a Premier League-ig / a UK Opentől vezessük be, ha van aktív közösség.

## Ütemezés
- **Dec. 1–10:** felmérés (adat + jog), terv jóváhagyása, MVP: a VB sorsolása, tipp, ranglista, admin eredmény-bevitel (vagy automata, ha az adatforrás megvan). Cél: az első meccs előtt élesen, **titkos/zárt (barátok) próbával**; nyilvános indulás, ha a jogi kapuk rendben.
- **Dec. 11 – jan. 3:** a VB (élő üzem, javítások).
- **Jan. után:** a többi major a naptár szerint; verseny-lista adatként.

## Szabályok
- Új projekt: Opus medium; csatorna: közvetlen (a felhasználó követi, kevés kérdés, javaslattal).
- Autonómia 1: helyben commitolhat; push / GitHub / Supabase-projekt létrehozás / Pages / domain / fizetés / szerződés **a felhasználó igenje nélkül nincs**. Domain, fizetős szolgáltatás, ÁSZF-publikálás: felhasználói döntés.
- A UfcTipp éles részéhez nem nyúl (csak olvas); tanulságait másolja át a saját dokumentációjába.
