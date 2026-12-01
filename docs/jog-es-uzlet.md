# DartsTipp — jog és üzlet (2026-12-01)

> **Ez nem jogi tanácsadás.** Az alábbiak a kockázatok és a döntési pontok áttekintése, hogy tudjuk, mit kérdezzünk
> jogásztól / könyvelőtől. Ahol „szakember" áll, ott a nyilvános, pénzt hozó indulás előtt meg kell erősíttetni.

## 1. Szerencsejáték-jog (Magyarország)
- A szerencsejáték-törvény (1991. évi XXXIV. tv.) lényege: **pénzt vagy vagyoni értéket tesz fel** valaki, és a nyeremény
  a véletlentől vagy **előre nem ismert eseménytől** (pl. sporteredmény) függ. A sportfogadás állami / koncessziós tevékenység.
- **A DartsTipp így biztonságos:** a részvétel **ingyenes** (nincs nevezési díj, nincs vásárlási feltétel), a tét pont,
  a „nyeremény" a ranglista helye. Ez nem szerencsejáték.
- **Ami átbillentheti** (ezeket nem csináljuk): nevezési díj, fizetős „extra tipp" vagy „dupla pont", pénznyeremény,
  prémium-előfizetés, ami **nyerési esélyt vagy nyereményjogosultságot** ad.
- **Szponzori tárgynyeremény** (pl. nyíl-szett a szezon győztesének): ingyenes részvétel mellett jellemzően
  **nyereményjáték / díjkitűzés** — kell hozzá **játékszabályzat** (ki vehet részt, időszak, hogyan dől el, holtverseny,
  átadás, adózás). A tárgynyeremény adózása (ki fizeti az SZJA-t és járulékot): **könyvelő**. Ha a nyereményt vásárláshoz
  kötnénk (pl. „aki vesz a szponzortól"), az már promóciós játék — **szakember**.
- **Prémium (fizetős) funkció csak olyan lehet, ami a versenyt nem befolyásolja:** magánliga-kezelés, statisztika, hirdetésmentesség.
  A nyilvános ranglista és a nyeremények mindenkinek ugyanúgy, ingyen járnak.

## 2. Márka, név, kép
- **„PDC" és a versenynevek védjegyek.** Leíró használat (melyik verseny meccseire lehet tippelni) általában megengedett, ha
  nem kelt hivatalos kapcsolat látszatát. Ezért: **„nem hivatalos, nem áll kapcsolatban a PDC-vel"** nyilatkozat (már kint van
  a láblécben és a Szabályokban), **nincs PDC-logó, nincs versenylogó**, a domainben / az app nevében **nincs „PDC"**.
- **A versenyek szponzorneveit nem használjuk.** A hivatalos nevekben sokszor fogadóiroda szerepel (pl. „Paddy Power World Darts
  Championship", „Betfred World Matchplay") — ezt a naptár-eszköz már most kiveszi („Világbajnokság 2026/27", „World Matchplay").
  Fogadóiroda neve egy tippjátékban kifejezetten kerülendő (szerencsejáték-reklám látszata).
- **Versenyzői fotó nincs** (jogdíjas, ügynökségi). Név, becenév, ország, ranglista: sportbeli tényadat, megjeleníthető.
  A versenyző nevét **reklámban / szponzorációs anyagban** nem használjuk az engedélye nélkül.

## 3. Adatforrás
- Részletek: `docs/2026-12-01-adatforras-felmeres.md`. Röviden: a PDC háttér-API-ja működik, de a pdc.tv feltételei üzleti célra
  írásos engedélyt kérnek → **zárt próbára** használjuk; a nyilvános, bevételes működéshez: **licencelt olcsó forrás**
  (DataSportsAPI-próba, Statorium-ajánlat) **vagy kézi felvitel** (a felhasználó sorrendje).
- A tényadat (ki kivel játszik, ki nyert) önmagában nem szerzői mű; a forrás oldalát / adatbázisát nem tükrözzük, nem adjuk tovább.

## 4. GDPR, ÁSZF
- **Kevés adat:** becenév + 4 jegyű PIN (titkosítva). Nincs e-mail, nincs valódi név. Ettől a kockázat kicsi, de **nem nulla**:
  a becenév + tippek + a szerver IP-naplója személyes adat lehet.
- **Kell a nyilvános induláshoz:** rövid **adatkezelési tájékoztató** (ki az adatkezelő, mit tárolunk, meddig, törlés kérése),
  **felhasználási feltételek** (ÁSZF: ingyenes, pont, nem pénz, nem hivatalos, a szervező kizárhat visszaélőt), és a **Supabase**
  adatfeldolgozói feltételeinek elfogadása; a Supabase-projekt **EU-régióban** (Frankfurt) legyen.
- **Süti-banner most nem kell:** a belépés a böngésző tárolójában (localStorage) van, ez a működéshez szükséges; nincs
  analitika, nincs hirdetés, nincs külső betűkészlet (a betűk helyben vannak). **Ha hirdetés vagy analitika jön → hozzájárulás-kezelő kell.**
- **Életkor:** javaslat: 16+ a feltételekben (szponzori nyereménynél 18+).
- **Ki az adatkezelő / ki a „szolgáltató"?** A nyilvános, bevételes oldalhoz kell egy név (magánszemély vagy vállalkozás),
  impresszum, kapcsolati e-mail. Bevételhez vállalkozási forma: **könyvelő**.

## 5. Bevételi terv (finomítva)
Sorrend a kockázat és a ráfordítás szerint. Egyik sem érinti a tippelés ingyenességét.

| # | Mi | Mikor | Megjegyzés |
|---|---|---|---|
| A | **Szponzor / helyi partner** (darts-bár, kocsma, dartsbolt) — „a verseny támogatója" sáv + tárgynyeremény a ranglista elejének | a VB alatt keresni, a Premier League-től (febr.) élesíteni | játékszabályzat kell; fogadóirodát nem |
| D | **Magánligák (prémium)** — saját liga meghívó-linkkel (munkahely, baráti kör, kocsma), saját ranglista, liga-admin | a VB után, ha van közösség | ingyenes: 1 kis liga; fizetős: nagyobb / több liga, márkázott liga a kocsmáknak (B2B) |
| B | **Affiliate** — dartsfelszerelés-webshop partnerprogram, link a „Szabályok / Felszerelés" oldalon | bármikor, kis hozam | magyar webshopok partnerprogramjait fel kell mérni |
| C | **Hirdetés** | csak nagy forgalomnál | hozzájárulás-kezelő kell, mobilon zavaró |
| E | Fogadóirodai lead-gen | **nem** | jogi és hírnévkockázat |

**A legígéretesebb: a kocsmai / darts-bári B2B liga.** Egy darts-bár saját ligát kap a vendégeinek (a bár nevével, QR-kóddal az asztalon),
a bár ad tárgynyereményt (ital, nyíl-szett). Ez a bárnak közösségépítés, nekünk havidíj vagy szezonbérlet, és jogilag tiszta
(ingyenes részvétel, a bár nyereménye, játékszabályzat-sablon tőlünk).

**Mérföldkövek:** VB = zárt próba (barátok) → jan.: a tanulságok, adatforrás-döntés, feltételek, adatkezelés → febr. (Premier League): nyilvános
indulás → márc.–okt.: magánligák és 1–2 szponzor; **ET14 – Hungarian Darts Trophy (2027. okt. 8–10.)** a magyar közönséghez kampánycsúcs.

## 6. Döntések, amik a felhasználóra várnak
1. A nyilvános induláshoz: kinek a nevén fut (magánszemély / vállalkozás) — könyvelővel.
2. Adatforrás: DataSportsAPI ingyenes próbafiók regisztrálása (igen/nem), Statorium-árajánlat kérése (igen/nem), PDC-levél (igen/nem).
3. A bevételi sorrend jóváhagyása (A → D → B), és hogy a magánligát építsük-e a VB után elsőként.
4. Domain (fizetős, a felhasználó dönt) — „pdc" nélkül.
