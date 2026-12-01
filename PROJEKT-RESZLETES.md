# DartsTipp — hogyan dolgozunk

## A lánc lépésről lépésre (terv, 2026-12-01)
1. **Verseny felvétele:** a verseny-lista adat (nem kód): név, kategória (VB, major, Premier League, European Tour), dátumok, formátum (szett vagy leg, körönként a „first to" érték).
2. **Sorsolás és menetrend:** sportadat-forrásból automatikusan, vagy az admin viszi be (a VB-n napi néhány ülés, kézzel is belefér).
3. **Tippelés:** meghívó link vagy nyilvános oldal → becenév + PIN; meccsenként győztes, opcionálisan pontos szett-/legeredmény; módosítható a kezdésig.
4. **Zárás:** óra szerinti kezdés + élő „zajlik" jel az adatforrásból, ha van; admin „Zárás most" gomb mindig.
5. **Eredmény:** automata az adatforrásból, ha megbízható; az admin felülbírál, a kézi döntést az automata nem írja felül.
6. **Ranglista:** versenyenként, szezononként, összesítve; magánligák (barátok, munkahely, kocsma).

## Miért így (döntések)
- A UfcTipp mintája bevált (statikus oldal + adatbázis-függvények, ingyenes csomagok), ezért ugyanaz az alap.
- Pont, nem pénz: belépődíj + pénznyeremény a magyar szerencsejáték-szabályozás alá esne.
- A darts-ban nincs „bevonulás → harc" jel, mint az MMA-ban; a zárás az óra szerinti kezdésre és az élő állapotra épül.

## Ahol most fáj (ide keresünk jobb megoldást)
- A PDC-nek nincs nyilvános API-ja; a sorsolás, élő állapot és eredmény forrása és annak kereskedelmi felhasználhatósága nyitott.
- Kereskedelmi kiadás: GDPR, ÁSZF, nyilvános terhelés, visszaélés (álnevek, több fiók) kezelése.
- Bevételi modell: szponzor és affiliate a darts-közönséghez; prémium úgy, hogy a tippelés ingyenes maradjon.

## Kizárt utak (ne ajánld)
- Fogadóirodai partner / lead-gen és pénzes belépő — szerencsejáték-jogi és reklámkorlátozási kockázat.
- PDC-logó, versenyzői fotó licenc nélkül.
- A forrásoldal tartalmának tükrözése (csak tényadat: név, párosítás, eredmény).

## Vaskorlátok
- Ingyenes vagy olcsó tárhely az indulásnál (GitHub Pages + Supabase); statikus oldal, build-lépés nélkül.
- Mobil-első, böngészős; a felhasználó Windows-gépén PHP 8 (XAMPP) a segédeszközökhöz.
- Határidő: a VB első meccse 2026. dec. 11.
