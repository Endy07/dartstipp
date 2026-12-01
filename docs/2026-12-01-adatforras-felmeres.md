# Adatforrás-felmérés (2026-12-01)

## Röviden
- **A VB dátuma megerősítve:** 2026. dec. 11. – 2027. jan. 3., Alexandra Palace (Great Hall), 128 játékos, szett-formátum.
  A sorsolás kint van, és **ma (dec. 1.) megjelent az 1. kör menetrendje**: 64 meccs, dec. 11–19. (dec. 11-én 4 meccs, Littler – Kist a nyitóesten).
- **A legjobb forrás a PDC saját oldalának háttér-API-ja** (a pdc.tv innen tölt; kulcs nélkül, JSON): versenynaptár, meccsek
  (időpont, állás, győztes), versenyzők, világranglista. Mért, működik.
- **Kereskedelmi használatra nincs engedély**: az API nem dokumentált, nem nyilvánosan kínált; a pdc.tv feltételei a tartalom
  üzleti célú használatát írásos hozzájárulás nélkül tiltják. → A zárt próbára jó segédeszköz; a nyilvános, pénzt hozó
  kiadáshoz írásban kérni kell a PDC-től, vagy licencelt adat (Sportradar), vagy az eredményt az admin viszi be (a tény nem védett).

## Mért források
| Forrás | Mit ad | Mérés (2026-12-01) | Kereskedelmi használat |
|---|---|---|---|
| **PDC háttér-API** (`*.darts.web.gc.pdcservices.co.uk/v2`) | `tournaments…/calendar`: szezon versenyei (név, dátum, kategória, `isTelevised`, Sportradar-/DartConnect-azonosító); `fixtures…?filter=tournamentID:eq:<id>`: meccsek (kör, kezdés dátum+idő, játékosok, állás, győztes, `status` = `Fixture`/`Result`); `participants…`: versenyző (becenév, nemzet, ranglista, születés, nyíl, bevonulózene); `rankings…`: Order of Merit | ✅ kulcs nélkül, gyors. VB: 127 meccs, ebből az 1. kör 64 meccse játékosokkal és időponttal. Players Championship Finals: 63/63 eredmény (pl. Schindler 11–8 Doets), a lejátszott meccsnél a `startTime` a **tényleges** kezdés (pl. 20:17:44) | ❌ nem nyilvános API; a pdc.tv feltételei: üzleti célra csak írásos hozzájárulással. Tényadat (név, párosítás, eredmény) önmagában nem szerzői mű; a szervező által *létrehozott* menetrend az EU-s adatbázis-jog alá jellemzően nem esik (BHB v William Hill, Football DataCo v Yahoo) — de ez jogászi kérdés |
| Élő állapot a PDC API-ban | `status` mező | csak `Fixture` és `Result` látszott (múlt és jövő); hogy játék közben van-e `Live`-szerű érték, **dec. 11-én mérjük** | — |
| ESPN | — | ❌ darts-ra nincs adatfolyam (`sports/darts` → 400) | — |
| Sofascore | élő, részletes | ❌ Cloudflare-kihívás (403), csak böngészővel; a feltételei tiltják az automatikus gyűjtést | ❌ |
| Flashscore | élő | oldal betölt, az adat titkosított belső formátumban; feltételek tiltják | ❌ |
| Wikipedia | sorsolás, eredmény (szerkesztők frissítik) | nem mértem részletesen | ✅ CC BY-SA, hivatkozással — de késik és nem megbízható zárásra |
| Sportradar (a PDC hivatalos adatpartnere; az API-ban ott a `sportRadarID`) | élő pont-pontra | nem mértem (fizetős, szerződéses) | ✅ licenccel — drága, a bevétel előtt nem éri meg |
| Kisebb fizetős darts-API-k (Goalserve, SportDevs stb.) | menetrend, eredmény | nem mértem | ✅ licenccel, olcsóbb; ha a PDC nem ad engedélyt, ez a B-terv |

## A versenynaptár — mit jelent a „TV-s"
A PDC 2026-os naptára (82 verseny a 2–4. kategóriában) az API-ban `isTelevised` jelzővel jön. **TV-s (`true`):** VB, Premier League (16 este + döntő),
UK Open, World Matchplay, World Grand Prix, European Championship, Grand Slam, Players Championship Finals, World Cup, World Series
(Bahrain, Saudi, Nordic, US, NZ, Australian Masters + a döntő).
**Figyelem:** a **European Tour (ET1–ET15) a PDC adatában `isTelevised: false`** (a PDCTV streameli), és a Winmau World Masters (jan.) is.
A Players Championship 1–34 (floor) szintén `false` — ezek kimaradnak.
A felhasználó kifejezetten kérte a European Tourt → a verseny-listát **mi tartjuk adatként**, nem a PDC jelzőjére bízzuk.
Jó hír a magyar közönséghez: **ET11 – Hungarian Darts Trophy** (2026-ban aug. 28–30.).

## Zárás és eredmény — javaslat
- **Zárás:** a meccs menetrend szerinti kezdésekor (a PDC API időpontja, brit idő = UTC télen) **ÉS** az admin „Zárás most / ülés zárása" gombja.
  A darts-ban egy ülés meccsei egymás után jönnek; a menetrendi idő a legkorábbi lehetséges kezdés, ezért ennél korábban nem kezdődhet → a zárás tisztességes.
  Ha a PDC API játék közben `Live`-ot ad, dec. 11-től arra is zárunk (mérés után).
- **Eredmény:** a zárt próbán automatikusan a PDC API-ból (percenkénti lekérés az ülések alatt), az admin felülbírál.
  A nyilvános, kereskedelmi kiadáson: engedély esetén ugyanez; engedély nélkül admin-bevitel (napi 4–8 meccs, kb. 1 perc/meccs) vagy licencelt forrás.

## 2. kör: ingyenes / olcsó, kereskedelmileg engedett forrás (2026-12-01, kutató alügynök, webes források)
A felhasználó döntése: ingyenes + kereskedelmi → nagyon olcsó → kézi felvitel.
- **Ingyenes és kereskedelmileg engedett, használható forrás nincs.** (Wikipedia: CC BY-SA, de késik, zárásra nem jó; TheSportsDB / api-sports / SportDevs nem ellenőrizhető vagy nincs darts.)
- **1. jelölt — DataSportsAPI** (https://sportsapis.dev/apis/datasportsapi, harmadik fél összefoglalója): a darts minden csomagban; ingyenes csomag
  (kártya nélkül, béta alatt 1000 kérés/nap, utána 100/nap), Starter $49/hó. Licenc: saját termékben kereskedelmi használat engedett,
  a nyers adat továbbadása tilos. **Nem ellenőrzött:** a PDC VB lefedettsége, élő állapot, szett-eredmény → ingyenes fiókkal tesztelni (regisztráció = jóváhagyás kell).
- **2. jelölt — Statorium Darts API** (https://statorium.com/darts-api): kifejezetten VB, Premier League, UK Open, Matchplay, Grand Prix, Grand Slam,
  World Series; `fixture / live / played` állapot. Ár nem nyilvános (5 napos próba) → árajánlat kell.
- **3. — Statscore** (~90 darts-verseny, European Tour is): valószínűleg 1000 €/hó körül — tartalék.
- Nem javasolt: Flashscore-scraper (Apify), odds-API-k, Sportradar (drága), dartsdatabase (nincs engedély).

## Ami a felhasználóra vár
1. Írjunk-e a PDC-nek (média/partnerség) engedélykérést az adat használatára? (Javaslat: igen, most — a válasz hetekig tarthat; addig zárt próba + admin.)
2. A verseny-lista jóváhagyása (lásd a terv „Hatókör" részét + a European Tour).
