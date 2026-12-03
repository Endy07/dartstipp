// Főpróba egy már lejátszott tornán (Players Championship Finals 2026, data/t/players-championship-finals-2026.json):
// a teljes eredménylánc a valódi PDC-adattal, PGlite-ban (az éles adatbázishoz nem nyúl).
//   1. a torna „lejátszás előtti” állapota (eredmények nélkül) → admin_sync
//   2. két tippelő: Anna mindig A-ra, Béla mindig B-re tippel (mind a 63 meccsre)
//   3. a valódi, eredményes csomag → admin_sync: 63 eredmény, a pontok = a győztesek megoszlása
//   4. ugyanaz a csomag újra: nem ír semmit (idempotens), a pontok nem változnak
//   5. zárásvédelem: ha a forrás a már elmúlt zárást KÉSŐBBRE tolná (a PDC a kezdés után a tényleges időt írja be),
//      a meccs nem nyílhat újra
// Futtatás: node tests/db/probe-pcf.mjs .
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';

const dir = process.argv[2] || '.';
const db = new PGlite({ extensions: { pgcrypto } });
let fails = 0;
const ok = (c, msg) => { console.log(`${c ? 'OK  ' : 'HIBA'}  ${msg}`); if (!c) fails++; };
const q1 = async (sql, params = []) => (await db.query(sql, params)).rows[0];
const rpc = async (fn, ...args) => {
  const ph = args.map((_, i) => `$${i + 1}`).join(', ');
  return Object.values(await q1(`select ${fn}(${ph}) r`, args))[0];
};

await db.exec(readFileSync(join(dir, 'tests/pg-prep.sql'), 'utf8'));
await db.exec(readFileSync(join(dir, 'supabase/schema.sql'), 'utf8'));
const PIN = 'proba-pin';
await db.query(`insert into settings (key, value) values ('admin_pin_hash', extensions.crypt($1, extensions.gen_salt('bf')))`, [PIN]);

const real = JSON.parse(readFileSync(join(dir, 'data/t/players-championship-finals-2026.json'), 'utf8'));
const slug = real.tournament.slug;
const wins = { A: 0, B: 0 };
for (const m of real.matches) if (m.status === 'done') wins[m.winner]++;
ok(real.matches.length === 63 && wins.A + wins.B === 63, `a valódi csomag: 63 meccs, mind eredményes (A ${wins.A}, B ${wins.B})`);

// 1. lejátszás előtti állapot
const before = structuredClone(real);
for (const m of before.matches) { m.status = 'open'; delete m.winner; delete m.score_a; delete m.score_b; }
let r = await rpc('admin_sync', PIN, JSON.stringify(before));
ok(r.new === 63 && r.results === 0, `előtte: 63 új meccs, 0 eredmény (${JSON.stringify(r)})`);

// 2. tippelők (közvetlenül — a zárás itt már elmúlt, a tippelés szabályait a test-001 nézi)
for (const [nick, side] of [['Anna', 'A'], ['Béla', 'B']]) {
  const t = await q1(`insert into tipsters (nick, pin_hash) values ($1, 'x') returning id`, [nick]);
  await db.query(`insert into picks (tipster_id, match_id, side) select $1, id, $2 from matches where tournament = $3`, [t.id, side, slug]);
}

// 3. eredmények
r = await rpc('admin_sync', PIN, JSON.stringify(real));
ok(r.results === 63 && r.repaired === 0, `eredményes csomag: 63 eredmény, egy tipp sem törlődött (${JSON.stringify(r)})`);
let board = await rpc('get_board', slug);
const pts = Object.fromEntries(board.leaderboard.map((x) => [x.nick, x.points]));
ok(pts.Anna === wins.A && pts.Béla === wins.B, `ranglista: Anna ${pts.Anna} (várt ${wins.A}), Béla ${pts.Béla} (várt ${wins.B})`);
const fin = board.matches.find((m) => m.round === 'Döntő');
ok(fin && fin.status === 'done' && fin.score_a === 11 && fin.score_b === 8, 'a döntő: lezárva, 11–8');

// 4. idempotens
r = await rpc('admin_sync', PIN, JSON.stringify(real));
ok(r.results === 0, `újrafuttatás: 0 új eredmény (${JSON.stringify(r)})`);
board = await rpc('get_board', slug);
ok(board.leaderboard.find((x) => x.nick === 'Anna').points === wins.A, 'a pontok nem változtak');

// 5. zárásvédelem: egy még nyitott, de már zárt (elmúlt zárású) meccs; a forrás 2 órával későbbre tolja a zárást
const iso = (ms) => new Date(Date.now() + ms).toISOString().replace(/\.\d+Z$/, 'Z');
const lockPast = iso(-10 * 60e3), later = iso(2 * 3600e3);
const one = structuredClone(before);
one.matches = [{ ...before.matches[0], id: 'proba:m1', starts_at: lockPast, lock_at: lockPast }];
await rpc('admin_sync', PIN, JSON.stringify(one));
one.matches[0].starts_at = later; one.matches[0].lock_at = later;
await rpc('admin_sync', PIN, JSON.stringify(one));
const m1 = await q1(`select lock_at, match_is_open(m) open from matches m where id = 'proba:m1'`);
ok(m1.open === false, `elmúlt zárás nem tolódhat későbbre (zárás most: ${m1.lock_at.toISOString()}, nyitott: ${m1.open})`);
// ellenpróba: a még el nem jött zárás szabadon mozoghat
const two = structuredClone(one);
two.matches = [{ ...one.matches[0], id: 'proba:m2', starts_at: later, lock_at: later }];
await rpc('admin_sync', PIN, JSON.stringify(two));
const later2 = iso(3 * 3600e3);
two.matches[0].starts_at = later2; two.matches[0].lock_at = later2;
await rpc('admin_sync', PIN, JSON.stringify(two));
const m2 = await q1(`select lock_at from matches where id = 'proba:m2'`);
ok(m2.lock_at.toISOString().slice(0, 19) === later2.slice(0, 19), 'jövőbeli zárás frissül a forrásból');

// 6. a felhős húzás átalakítója (SQL pdc_payload) ugyanazt adja, mint a PHP (tools/lib/pdc.php) — mindkét mentett válaszon
const php = process.env.PHP || 'C:/xampp/php/php.exe';
const norm = (list) => list.map((o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== null).sort(([x], [y]) => (x < y ? -1 : 1))))
  .sort((x, y) => (x.id < y.id ? -1 : 1));
for (const [fx, tslug] of [['pdc-fixtures-pcf.json', 'players-championship-finals-2026'], ['pdc-fixtures-wc.json', 'vb-2026-27']]) {
  const fxPath = join(dir, 'tests/fixtures', fx);
  const p = JSON.parse(execFileSync(php, ['-d', 'display_startup_errors=0', join(dir, 'tests/db/php-payload.php'), fxPath, tslug], { encoding: 'utf8' }));
  await db.query('delete from darters where not exists (select 1 from matches where a = darters.id or b = darters.id)');
  const s = (await q1('select pdc_payload($1::jsonb, $2::jsonb) p', [readFileSync(fxPath, 'utf8'), JSON.stringify(p.tournament)])).p;
  const [pm, sm] = [norm(p.matches), norm(s.matches)];
  const diff = pm.findIndex((m, i) => JSON.stringify(m) !== JSON.stringify(sm[i]));
  ok(pm.length === sm.length && diff === -1,
     `${tslug}: az SQL-átalakító ${sm.length} meccse egyezik a PHP-éval` + (diff >= 0 ? `\n  PHP: ${JSON.stringify(pm[diff])}\n  SQL: ${JSON.stringify(sm[diff])}` : ''));
  const strip = (l) => norm(l.map(({ ranking, ...d }) => d));
  ok(JSON.stringify(strip(p.darters)) === JSON.stringify(strip(s.darters)), `${tslug}: a ${s.darters.length} dartsos adatai egyeznek`);
}
// a meglévő dartsos helyezése megmarad, ha a felhő nem kap rangsort
await db.query(`insert into darters (id, name, ranking) values ('pdc:40676', 'Luke Littler', 1) on conflict (id) do update set ranking = 1`);
const wcT = JSON.parse(execFileSync(php, ['-d', 'display_startup_errors=0', join(dir, 'tests/db/php-payload.php'), join(dir, 'tests/fixtures/pdc-fixtures-wc.json'), 'vb-2026-27'], { encoding: 'utf8' })).tournament;
const sp = (await q1('select pdc_payload($1::jsonb, $2::jsonb) p', [readFileSync(join(dir, 'tests/fixtures/pdc-fixtures-wc.json'), 'utf8'), JSON.stringify(wcT)])).p;
ok(sp.darters.find((d) => d.id === 'pdc:40676').ranking === 1, 'felhős csomag: Littler helyezése (1) megmarad');
ok(sp.tournament.conf && sp.tournament.conf.best_of['Döntő'] === 13, 'felhős csomag: a verseny beállításai (best_of) benne');
r = await rpc('sync_apply', JSON.stringify(sp));
ok(r.new === 127 && !r.error, `a felhős csomag betölthető (${JSON.stringify(r)})`);

// 7. a felhős ütemezett húzás (supabase/felho-import.sql) egy pg_net-utánzattal: a „válasz” a VB mentett menetrendje,
//    benne Littler 1. körös meccse eredménnyel (3–0)
await db.exec(`
  create schema net;
  create table net._http_response (id bigint primary key, status_code int, content text, error_msg text);
  create table net.stub (status int, body text);
  create sequence net.seq;
  create function net.http_get(url text, params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds int default 5000)
  returns bigint language plpgsql as $$ declare i bigint := nextval('net.seq'); begin
    insert into net._http_response select i, status, body, null from net.stub; return i; end $$;`);
const felho = readFileSync(join(dir, 'supabase/felho-import.sql'), 'utf8')
  .replace(/^create extension.*$/gm, '').replace(/^select cron\..*$/gm, '');
await db.exec(felho);
const wcFx = JSON.parse(readFileSync(join(dir, 'tests/fixtures/pdc-fixtures-wc.json'), 'utf8'));
const lit = wcFx.data.find((x) => x.id === '518512').attributes;
Object.assign(lit, { status: 'Result', winnerParticipantID: lit.participant1.participantID, participant1Score: 3, participant2Score: 0 });
await db.query('insert into net.stub values (200, $1)', [JSON.stringify(wcFx)]);
await db.query(`update tournaments set starts_on = current_date where slug = 'vb-2026-27'`);
await db.query('select pdc_tick()');
ok((await q1(`select count(*)::int n from settings where key = 'pdc_req'`)).n === 1, 'húzás 1: kérés elindult');
await db.query('select pdc_tick()');
let mm = await q1(`select status, winner, score_a from matches where id = 'pdc:518512'`);
ok(mm.status === 'done' && mm.winner === 'A' && mm.score_a === 3, `húzás 2: a válaszból eredmény lett (${JSON.stringify(mm)})`);
const last = JSON.parse((await q1(`select value from settings where key = 'pdc_last'`)).value);
ok(last.slug === 'vb-2026-27' && last.result.results === 1, `pdc_last: ${JSON.stringify(last.result)}`);
await db.query('update net.stub set status = 503, body = $1', ['<html>Service Unavailable</html>']);
await db.query('select pdc_tick()');   // a 2. húzás kérése (még 200) feldolgozva, új kérés 503-mal
await db.query('select pdc_tick()');
const err = await q1(`select value from settings where key = 'pdc_last_error'`);
ok(err && /HTTP 503/.test(err.value), `hibás válasz naplózva, a húzás nem áll le (${err && err.value})`);
ok((await q1(`select count(*)::int n from settings where key = 'pdc_req'`)).n === 1, 'hiba után is új kérés indult');
await db.query(`update tournaments set starts_on = '2026-12-11', ends_on = current_date - 2 where slug = 'vb-2026-27'`);
await db.query(`update tournaments set ends_on = current_date - 2`);
await db.query(`delete from settings where key = 'pdc_req'`);
await db.query('select pdc_tick()');
ok((await q1(`select count(*)::int n from settings where key = 'pdc_req'`)).n === 0, 'aktív verseny nélkül nincs kérés');

console.log(fails ? `\n${fails} HIBA` : '\nA főpróba rendben.');
process.exit(fails ? 1 : 0);
