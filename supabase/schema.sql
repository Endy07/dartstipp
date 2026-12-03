-- DartsTipp — Supabase séma. A Supabase SQL Editorában egyszer kell lefuttatni (újrafuttatható).
-- Utána: az admin-PIN beállítása (README; a PIN a repóba NEM kerül), majd az első verseny feltöltése (tools/import.php vagy admin_sync).
-- Ellenőrzés: test-001.sql (egy „OK” sort ad, saját tesztadattal, utána takarít).
--
-- Elv (a UfcTipp mintájára): a böngésző (publishable/anon kulcs) a táblákat közvetlenül nem írhatja és nem olvashatja.
-- Minden művelet az alábbi SECURITY DEFINER függvényeken át megy, amelyek ellenőrzik a PIN-t és a zárást.
-- A hívható függvények hiba esetén {"error": "..."} JSON-t adnak (nem kivételt), hogy a hibás PIN naplója megmaradjon.
--
-- Fogalmak: tournament = verseny (VB, Premier League-este, European Tour ...), darter = dartsos (versenyző),
-- match = meccs, tipster = tippelő (a felhasználó), pick = tipp. Pontozás: jó győztes = 1 pont (a felhasználó döntése, 2026-12-01).

create extension if not exists pgcrypto with schema extensions;

create table if not exists settings (
  key   text primary key,
  value text not null
);

create table if not exists tournaments (
  slug       text primary key,                         -- pl. wc-2027, pl-2027-n01, et-2027-11
  name       text not null,
  kind       text not null check (kind in ('wc', 'major', 'pl', 'et', 'ws', 'other')),
  starts_on  date not null,
  ends_on    date not null,
  unit       text not null default 'legs' check (unit in ('sets', 'legs')),
  source_ref text,                                     -- a forrás azonosítója (pl. pdc:10873), ha van
  updated_at timestamptz not null default now()
);
-- a felhős húzáshoz (pdc_tick): {"tz": "Europe/London", "best_of": {"1. kör": 5, ...}} — a tools/import.php küldi
alter table tournaments add column if not exists sync_conf jsonb;

create table if not exists darters (
  id         text primary key,                         -- pl. pdc:40676, vagy kézi felvitelnél n:<név-slug>
  name       text not null,
  nickname   text,
  country    text,                                     -- ISO-kód, Egyesült Királyságnál GB-ENG / GB-SCT / GB-WLS / GB-NIR
  ranking    integer,                                  -- PDC Order of Merit helyezés
  updated_at timestamptz not null default now()
);

create table if not exists matches (
  id          text primary key,                        -- pl. pdc:518638, vagy kézi: m:<verseny>:<sorszám>
  tournament  text not null references tournaments (slug) on delete cascade,
  round       text not null,                           -- pl. „1. kör”, „Negyeddöntő”
  round_ord   integer not null default 0,              -- a kör sorrendje (1 = első kör)
  starts_at   timestamptz,                             -- menetrend szerinti (becsült) kezdés
  lock_at     timestamptz,                             -- zárás: az ülés kezdete (null → starts_at); lásd tools/lib/pdc.php
  a           text references darters (id),
  b           text references darters (id),
  best_of     integer,                                 -- a VB-n szett, máshol leg (tournaments.unit)
  status      text not null default 'open' check (status in ('open', 'locked', 'done')),
  winner      text check (winner in ('A', 'B', 'void')),   -- void = elmaradt / visszalépés: senki nem kap pontot
  score_a     integer,
  score_b     integer,
  manual      boolean not null default false,          -- az admin kézzel döntött: az importáló nem írja felül
  updated_at  timestamptz not null default now()
);
alter table matches add column if not exists lock_at timestamptz;   -- újrafuttatáskor is meglegyen
create index if not exists matches_tournament on matches (tournament, starts_at);

create table if not exists tipsters (
  id         bigint generated always as identity primary key,
  nick       text not null,
  pin_hash   text not null,
  created_at timestamptz not null default now()
);
create unique index if not exists tipsters_nick_lower on tipsters (lower(nick));

create table if not exists picks (
  tipster_id bigint not null references tipsters (id) on delete cascade,
  match_id   text   not null references matches (id) on delete cascade,
  side       text   not null check (side in ('A', 'B')),
  updated_at timestamptz not null default now(),
  primary key (tipster_id, match_id)
);

-- Bónuszkérdések versenyenként (2026-12-03, a felhasználó döntése): egész számot kell tippelni, pl. „hány 180-as lesz összesen”.
-- Zárás: lock_at, vagy ha üres, a verseny legelső meccsének zárása. Pontozás:
--   closest_531  — a legközelebbi tipp 5, a második 3, a harmadik 1 pont (holtversenyben mindenki megkapja; rank()).
--   exact3_near1 — pontos találat 3, eggyel mellé 1 pont.
-- max_value + plus_top: a legfelső érték „vagy több" (pl. 4 = 4+); a tényleges eredmény is erre vágódik.
create table if not exists questions (
  id         text primary key,                       -- pl. 'vb-2026-27:180'
  tournament text not null references tournaments (slug) on delete cascade,
  ord        int  not null default 0,
  label      text not null,
  hint       text,
  min_value  int  not null default 0,
  max_value  int  not null,
  plus_top   boolean not null default false,
  scoring    text not null check (scoring in ('closest_531', 'exact3_near1')),
  lock_at    timestamptz,
  answer     int
);

create table if not exists answers (
  tipster_id  bigint not null references tipsters (id) on delete cascade,
  question_id text   not null references questions (id) on delete cascade,
  value       int    not null,
  updated_at  timestamptz not null default now(),
  primary key (tipster_id, question_id)
);

-- Sikertelen PIN-próbálkozások (fékezés a 4 jegyű PIN találgatása ellen)
create table if not exists login_fails (
  nick text not null,
  at   timestamptz not null default now()
);

alter table settings    enable row level security;
alter table tournaments enable row level security;
alter table darters     enable row level security;
alter table matches     enable row level security;
alter table tipsters    enable row level security;
alter table picks       enable row level security;
alter table login_fails enable row level security;
alter table questions   enable row level security;
alter table answers     enable row level security;
-- nincs policy → anon kulccsal közvetlenül semmi nem érhető el; minden a függvényeken át megy

-- ---------------------------------------------------------------- segédfüggvények

-- Nyitott-e a meccs tippelésre: nem zárták, mindkét dartsos ismert, és a menetrend szerinti kezdés még nem jött el
create or replace function match_is_open(m matches) returns boolean
language sql stable set search_path = public as $$
  select m.status = 'open' and m.a is not null and m.b is not null
         and (coalesce(m.lock_at, m.starts_at) is null or now() < coalesce(m.lock_at, m.starts_at));
$$;

create or replace function auth_tipster(p_nick text, p_pin text, out id bigint, out err text)
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_hash text;
begin
  if (select count(*) from login_fails l where lower(l.nick) = lower(trim(p_nick)) and l.at > now() - interval '10 minutes') >= 8 then
    err := 'Túl sok hibás PIN. Próbáld újra 10 perc múlva.';
    return;
  end if;
  select t.id, t.pin_hash into id, v_hash from tipsters t where lower(t.nick) = lower(trim(p_nick));
  if id is null then
    err := 'Nincs ilyen becenév.';
    return;
  end if;
  if v_hash <> crypt(coalesce(p_pin, ''), v_hash) then
    insert into login_fails (nick) values (trim(p_nick));
    id := null;
    err := 'Hibás PIN.';
  end if;
end $$;

create or replace function auth_admin(p_pin text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_hash text;
begin
  if (select count(*) from login_fails where nick = '#admin' and at > now() - interval '10 minutes') >= 8 then
    return 'Túl sok hibás admin-PIN. Próbáld újra 10 perc múlva.';
  end if;
  select value into v_hash from settings where key = 'admin_pin_hash';
  if v_hash is null then
    return 'Az admin-PIN nincs beállítva (lásd README).';
  end if;
  if v_hash <> crypt(coalesce(p_pin, ''), v_hash) then
    insert into login_fails (nick) values ('#admin');
    return 'Hibás admin-PIN.';
  end if;
  return null;
end $$;

-- Egy meccs nyilvános JSON-ja (a tippek csak a meccs végén látszanak — mint a UfcTippben)
create or replace function match_json(m matches) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'id', m.id, 'round', m.round, 'round_ord', m.round_ord, 'starts_at', m.starts_at, 'lock_at', coalesce(m.lock_at, m.starts_at), 'best_of', m.best_of,
    'status', m.status, 'open', match_is_open(m), 'winner', m.winner, 'score_a', m.score_a, 'score_b', m.score_b,
    'a', (select json_build_object('id', d.id, 'name', d.name, 'nickname', d.nickname, 'country', d.country, 'ranking', d.ranking)
          from darters d where d.id = m.a),
    'b', (select json_build_object('id', d.id, 'name', d.name, 'nickname', d.nickname, 'country', d.country, 'ranking', d.ranking)
          from darters d where d.id = m.b),
    'count_total', (select count(*) from picks p where p.match_id = m.id),
    'count_a', case when m.status = 'done' then (select count(*) from picks p where p.match_id = m.id and p.side = 'A') end,
    'count_b', case when m.status = 'done' then (select count(*) from picks p where p.match_id = m.id and p.side = 'B') end,
    'picks', case when m.status <> 'done' then null else (
      select coalesce(json_agg(json_build_object('nick', t.nick, 'side', p.side) order by lower(t.nick)), '[]'::json)
      from picks p join tipsters t on t.id = p.tipster_id where p.match_id = m.id) end
  );
$$;

-- Bónuszkérdés zárása: a megadott lock_at, különben a verseny legelső meccsének zárása
create or replace function question_lock(q questions) returns timestamptz
language sql stable set search_path = public as $$
  select coalesce(q.lock_at, (select min(coalesce(m.lock_at, m.starts_at)) from matches m where m.tournament = q.tournament));
$$;

create or replace function question_is_open(q questions) returns boolean
language sql stable set search_path = public as $$
  select q.answer is null and question_lock(q) is not null and now() < question_lock(q);
$$;

-- A bónuszválaszok pontjai (csak a kiértékelt kérdéseké)
create or replace function answer_points()
returns table (tipster_id bigint, question_id text, tournament text, points int)
language sql stable security definer set search_path = public as $$
  with d as (
    select a.tipster_id, q.id as qid, q.tournament, q.scoring,
           abs(least(a.value, q.max_value) - least(q.answer, q.max_value)) as dist
    from answers a join questions q on q.id = a.question_id
    where q.answer is not null
  ), r as (
    select d.*, rank() over (partition by d.qid order by d.dist) as rk from d
  )
  select r.tipster_id, r.qid, r.tournament,
         (case r.scoring
            when 'closest_531'  then case r.rk when 1 then 5 when 2 then 3 when 3 then 1 else 0 end
            when 'exact3_near1' then case r.dist when 0 then 3 when 1 then 1 else 0 end
            else 0 end)::int
  from r;
$$;

-- Egy bónuszkérdés nyilvános JSON-ja (mások válasza a zárás után látszik)
create or replace function question_json(q questions) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'id', q.id, 'label', q.label, 'hint', q.hint, 'min', q.min_value, 'max', q.max_value, 'plus_top', q.plus_top,
    'scoring', q.scoring, 'lock_at', question_lock(q), 'open', question_is_open(q), 'answer', q.answer,
    'count', (select count(*) from answers a where a.question_id = q.id),
    'answers', case when question_is_open(q) then null else (
      select coalesce(json_agg(json_build_object('nick', t.nick, 'value', a.value,
                                                 'points', (select ap.points from answer_points() ap
                                                            where ap.tipster_id = a.tipster_id and ap.question_id = q.id))
                               order by abs(a.value - coalesce(q.answer, a.value)), a.value, lower(t.nick)), '[]'::json)
      from answers a join tipsters t on t.id = a.tipster_id where a.question_id = q.id) end
  );
$$;

-- Ranglista: p_tournament = null → minden verseny együtt (szezon). points = meccspont + bónusz.
create or replace function leaderboard_json(p_tournament text) returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(r order by r.points desc, r.decided asc, lower(r.nick)), '[]'::json)
  from (
    select t.nick,
           (coalesce(mp.pts, 0) + coalesce(bp.pts, 0))::int as points,
           coalesce(mp.pts, 0)::int as match_points,
           coalesce(bp.pts, 0)::int as bonus,
           coalesce(mp.decided, 0)::int as decided,
           coalesce(mp.picks, 0)::int as picks
    from tipsters t
    left join (
      select p.tipster_id,
             count(m.id) filter (where m.status = 'done' and m.winner = p.side) as pts,
             count(m.id) filter (where m.status = 'done' and m.winner in ('A', 'B')) as decided,
             count(m.id) as picks
      from picks p join matches m on m.id = p.match_id and (p_tournament is null or m.tournament = p_tournament)
      group by p.tipster_id
    ) mp on mp.tipster_id = t.id
    left join (
      select ap.tipster_id, sum(ap.points) as pts from answer_points() ap
      where p_tournament is null or ap.tournament = p_tournament
      group by ap.tipster_id
    ) bp on bp.tipster_id = t.id
    where mp.tipster_id is not null
       or exists (select 1 from answers a join questions q on q.id = a.question_id
                  where a.tipster_id = t.id and (p_tournament is null or q.tournament = p_tournament))
  ) r;
$$;

-- ---------------------------------------------------------------- nyilvános és játékos-függvények

create or replace function get_tournaments() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('now', now(), 'tournaments', coalesce((
    select json_agg(json_build_object(
      'slug', t.slug, 'name', t.name, 'kind', t.kind, 'starts_on', t.starts_on, 'ends_on', t.ends_on, 'unit', t.unit,
      'matches', (select count(*) from matches m where m.tournament = t.slug),
      'done', (select count(*) from matches m where m.tournament = t.slug and m.status = 'done'),
      'open', (select count(*) from matches m where m.tournament = t.slug and match_is_open(m))
    ) order by t.starts_on desc, t.slug)
    from tournaments t), '[]'::json));
$$;

create or replace function get_board(p_tournament text) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object(
    'now', now(),
    'tournament', (select json_build_object('slug', t.slug, 'name', t.name, 'kind', t.kind, 'unit', t.unit,
                                            'starts_on', t.starts_on, 'ends_on', t.ends_on)
                   from tournaments t where t.slug = p_tournament),
    'matches', coalesce((select json_agg(match_json(m) order by m.starts_at nulls last, m.round_ord, m.id)
                         from matches m where m.tournament = p_tournament), '[]'::json),
    'questions', coalesce((select json_agg(question_json(q) order by q.ord, q.id)
                           from questions q where q.tournament = p_tournament), '[]'::json),
    'leaderboard', leaderboard_json(p_tournament),
    'last_sync', (select value from settings where key = 'last_sync'),
    'sync_error', (select value from settings where key = 'pdc_last_error')   -- a felhős import utolsó hibája (felho-import.sql)
  );
$$;

create or replace function get_overall() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('now', now(), 'tipsters', (select count(*) from tipsters), 'leaderboard', leaderboard_json(null));
$$;

create or replace function join_game(p_nick text, p_pin text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_nick text := trim(p_nick);
  v_new boolean := false;
  a record;
begin
  if v_nick is null or v_nick !~ '^[[:alnum:] _.\-áéíóöőúüűÁÉÍÓÖŐÚÜŰ]{2,20}$' then
    return json_build_object('error', 'A becenév 2–20 karakter legyen (betű, szám, szóköz, _ . -).');
  end if;
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then
    return json_build_object('error', 'A PIN 4 számjegy legyen.');
  end if;
  if not exists (select 1 from tipsters where lower(nick) = lower(v_nick)) then
    insert into tipsters (nick, pin_hash) values (v_nick, crypt(p_pin, gen_salt('bf')));
    v_new := true;
  end if;
  select * into a from auth_tipster(v_nick, p_pin);
  if a.err is not null then
    if a.err = 'Hibás PIN.' then
      return json_build_object('error', 'Ez a becenév már foglalt, és a PIN nem egyezik. Ha a tiéd, írd be a régi PIN-edet.');
    end if;
    return json_build_object('error', a.err);
  end if;
  return json_build_object('nick', (select nick from tipsters where id = a.id), 'created', v_new);
end $$;

create or replace function my_picks(p_nick text, p_pin text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  a record;
begin
  select * into a from auth_tipster(p_nick, p_pin);
  if a.err is not null then
    return json_build_object('error', a.err);
  end if;
  return json_build_object(
    'picks',   coalesce((select json_object_agg(match_id, side) from picks where tipster_id = a.id), '{}'::json),
    'answers', coalesce((select json_object_agg(question_id, value) from answers where tipster_id = a.id), '{}'::json));
end $$;

-- Bónuszválasz mentése (p_value = null → törlés)
create or replace function place_answer(p_nick text, p_pin text, p_question text, p_value int) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  a record;
  q questions;
begin
  select * into a from auth_tipster(p_nick, p_pin);
  if a.err is not null then
    return json_build_object('error', a.err);
  end if;
  select * into q from questions where questions.id = p_question;
  if q.id is null then
    return json_build_object('error', 'Nincs ilyen kérdés.');
  end if;
  if not question_is_open(q) then
    return json_build_object('error', 'Erre a kérdésre már nem lehet tippelni — lezárult.');
  end if;
  if p_value is null then
    delete from answers where tipster_id = a.id and question_id = p_question;
  elsif p_value < q.min_value or p_value > q.max_value then
    return json_build_object('error', format('A tipp %s és %s között legyen.', q.min_value, q.max_value));
  else
    insert into answers (tipster_id, question_id, value) values (a.id, p_question, p_value)
    on conflict (tipster_id, question_id) do update set value = excluded.value, updated_at = now();
  end if;
  return json_build_object('question', p_question, 'value', p_value);
end $$;

create or replace function place_pick(p_nick text, p_pin text, p_match text, p_side text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  a record;
  m matches;
begin
  select * into a from auth_tipster(p_nick, p_pin);
  if a.err is not null then
    return json_build_object('error', a.err);
  end if;
  select * into m from matches where matches.id = p_match;
  if m.id is null then
    return json_build_object('error', 'Nincs ilyen meccs.');
  end if;
  if not match_is_open(m) then
    return json_build_object('error', 'Erre a meccsre már nem lehet tippelni — lezárult.');
  end if;
  if p_side is null then
    delete from picks where tipster_id = a.id and match_id = p_match;
  elsif p_side in ('A', 'B') then
    insert into picks (tipster_id, match_id, side) values (a.id, p_match, p_side)
    on conflict (tipster_id, match_id) do update set side = excluded.side, updated_at = now();
  else
    return json_build_object('error', 'Érvénytelen oldal.');
  end if;
  return json_build_object('match', p_match, 'side', p_side);
end $$;

-- ---------------------------------------------------------------- admin-függvények

create or replace function admin_check(p_pin text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  return json_build_object('ok', true);
end $$;

-- Meccs állapota kézzel. p_status: open | locked | done. Eredménynél p_winner: A | B | void (+ opcionálisan az állás).
-- Ha az állás megvan és a győztes nincs megadva, az állásból adódik. A kézi döntést az importáló nem írja felül (manual).
create or replace function admin_set_match(
  p_pin text, p_match text, p_status text, p_winner text default null,
  p_score_a integer default null, p_score_b integer default null
) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
  v_winner text := p_winner;
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  if p_status is null or p_status not in ('open', 'locked', 'done') then
    return json_build_object('error', 'Érvénytelen állapot.');
  end if;
  if p_status = 'done' and v_winner is null and p_score_a is not null and p_score_b is not null and p_score_a <> p_score_b then
    v_winner := case when p_score_a > p_score_b then 'A' else 'B' end;
  end if;
  if p_status = 'done' and (v_winner is null or v_winner not in ('A', 'B', 'void')) then
    return json_build_object('error', 'Eredményhez győztes kell (A, B vagy elmaradt), vagy egy nem döntetlen állás.');
  end if;
  if p_status = 'done' and v_winner in ('A', 'B') and p_score_a is not null and p_score_b is not null
     and (p_score_a > p_score_b) <> (v_winner = 'A') then
    return json_build_object('error', 'Az állás és a győztes ellentmond egymásnak.');
  end if;
  update matches set
    status  = p_status,
    winner  = case when p_status = 'done' then v_winner end,
    score_a = case when p_status = 'done' then p_score_a end,
    score_b = case when p_status = 'done' then p_score_b end,
    manual  = true,
    updated_at = now()
  where id = p_match;
  if not found then
    return json_build_object('error', 'Nincs ilyen meccs.');
  end if;
  return json_build_object('match', p_match, 'status', p_status, 'winner', v_winner);
end $$;

-- A kézi döntés visszaadása az automatának (manual = false)
create or replace function admin_release_match(p_pin text, p_match text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  update matches set manual = false, updated_at = now() where id = p_match;
  return json_build_object('match', p_match, 'manual', false);
end $$;

-- Kézi párosítás (ha nincs automata forrás): a dartsost név alapján keresi, ha nincs, létrehozza (n:<név>).
-- Ha a párosítás változik, a meccs tippjei törlődnek (mint a UfcTipp beugrójánál).
create or replace function admin_set_pairing(
  p_pin text, p_match text, p_a_name text, p_a_country text, p_b_name text, p_b_country text, p_starts_at timestamptz
) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
  m matches;
  v_a text;
  v_b text;
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  select * into m from matches where id = p_match;
  if m.id is null then
    return json_build_object('error', 'Nincs ilyen meccs.');
  end if;
  if m.status = 'done' then
    return json_build_object('error', 'Lejátszott meccs párosítása nem módosítható.');
  end if;
  if nullif(trim(p_a_name), '') is not null then
    select id into v_a from darters where lower(name) = lower(trim(p_a_name)) order by (id like 'pdc:%') desc limit 1;
    if v_a is null then
      v_a := 'n:' || lower(regexp_replace(trim(p_a_name), '[^[:alnum:]]+', '-', 'g'));
      insert into darters (id, name, country) values (v_a, trim(p_a_name), nullif(trim(p_a_country), ''))
      on conflict (id) do nothing;
    end if;
  end if;
  if nullif(trim(p_b_name), '') is not null then
    select id into v_b from darters where lower(name) = lower(trim(p_b_name)) order by (id like 'pdc:%') desc limit 1;
    if v_b is null then
      v_b := 'n:' || lower(regexp_replace(trim(p_b_name), '[^[:alnum:]]+', '-', 'g'));
      insert into darters (id, name, country) values (v_b, trim(p_b_name), nullif(trim(p_b_country), ''))
      on conflict (id) do nothing;
    end if;
  end if;
  if v_a is distinct from m.a or v_b is distinct from m.b then
    delete from picks where match_id = p_match;
  end if;
  update matches set a = v_a, b = v_b, starts_at = coalesce(p_starts_at, starts_at),
    lock_at = case when p_starts_at is not null then null else lock_at end, manual = true, updated_at = now()
  where id = p_match;
  return json_build_object('match', p_match, 'a', v_a, 'b', v_b);
end $$;

-- Verseny feltöltése / frissítése egy JSON-csomagból (tools/import.php készíti, vagy kézzel írható; formátum: README).
-- Szabályok: a kézi (manual) meccshez nem nyúl; lejátszott meccs párosítását nem írja át; párosítás-változásnál
-- a nyitott meccs tippjei törlődnek; eredményt csak egyértelmű adatból ír (status=done + A/B győztes vagy void).
-- Védőkorlát: ha egy körben több mint 2 nyitott, tippelt meccs párosítása változna egyszerre, elutasít (hibás forrás gyanúja).
create or replace function admin_sync(p_pin text, p_payload json) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  return sync_apply(p_payload);
end $$;

-- A csomag alkalmazása (belső, PIN nélkül): az admin_sync (gépről) és a felhős húzás (pdc_tick) hívja.
create or replace function sync_apply(p_payload json) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  t json := p_payload -> 'tournament';
  d json;
  x json;
  m matches;
  v_slug text;
  v_new int := 0; v_upd int := 0; v_res int := 0; v_skip int := 0; v_repair int := 0;
  v_changed_with_picks int := 0;
begin
  v_slug := t ->> 'slug';
  if v_slug is null or (t ->> 'name') is null then
    return json_build_object('error', 'A csomagból hiányzik a verseny (slug, name).');
  end if;

  -- védőkorlát előre: hány tippelt, nyitott meccs párosítása változna?
  select count(*) into v_changed_with_picks
  from json_array_elements(coalesce(p_payload -> 'matches', '[]'::json)) j
  join matches mm on mm.id = j ->> 'id'
  where mm.status = 'open' and not mm.manual
    and (mm.a is distinct from (j ->> 'a') or mm.b is distinct from (j ->> 'b'))
    and mm.a is not null and mm.b is not null
    and exists (select 1 from picks p where p.match_id = mm.id);
  if v_changed_with_picks > 2 and coalesce((p_payload ->> 'force')::boolean, false) = false then
    return json_build_object('error', format('%s tippelt meccs párosítása változna egyszerre — gyanús, elutasítva (force: true-val átengedhető).', v_changed_with_picks));
  end if;

  insert into tournaments (slug, name, kind, starts_on, ends_on, unit, source_ref, sync_conf, updated_at)
  values (v_slug, t ->> 'name', coalesce(t ->> 'kind', 'other'), (t ->> 'starts_on')::date, (t ->> 'ends_on')::date,
          coalesce(t ->> 'unit', 'legs'), t ->> 'source_ref', (t -> 'conf')::jsonb, now())
  on conflict (slug) do update set name = excluded.name, kind = excluded.kind, starts_on = excluded.starts_on,
    ends_on = excluded.ends_on, unit = excluded.unit, source_ref = excluded.source_ref,
    sync_conf = coalesce(excluded.sync_conf, tournaments.sync_conf), updated_at = now();

  for d in select * from json_array_elements(coalesce(p_payload -> 'darters', '[]'::json)) loop
    insert into darters (id, name, nickname, country, ranking, updated_at)
    values (d ->> 'id', d ->> 'name', d ->> 'nickname', d ->> 'country', (d ->> 'ranking')::int, now())
    on conflict (id) do update set name = excluded.name, nickname = excluded.nickname, country = excluded.country,
      ranking = excluded.ranking, updated_at = now();
  end loop;

  for x in select * from json_array_elements(coalesce(p_payload -> 'matches', '[]'::json)) loop
    select * into m from matches where id = x ->> 'id';
    if m.id is null then
      insert into matches (id, tournament, round, round_ord, starts_at, lock_at, a, b, best_of)
      values (x ->> 'id', v_slug, x ->> 'round', coalesce((x ->> 'round_ord')::int, 0), (x ->> 'starts_at')::timestamptz,
              (x ->> 'lock_at')::timestamptz,
              x ->> 'a', x ->> 'b', (x ->> 'best_of')::int);
      v_new := v_new + 1;
      select * into m from matches where id = x ->> 'id';
    elsif m.manual then
      v_skip := v_skip + 1;
      continue;
    elsif m.status <> 'done' then
      if m.a is distinct from (x ->> 'a') or m.b is distinct from (x ->> 'b') then
        delete from picks where match_id = m.id;
        v_repair := v_repair + 1;
      end if;
      -- Zárásvédelem (2026-12-03): a PDC a kezdés után a TÉNYLEGES időt írja be, ettől az ülés újraszámolt zárása
      -- későbbre tolódhatna, és a már zárt meccs újra nyílna. Ha a zárás elmúlt és a párosítás ismert volt, marad.
      update matches set round = x ->> 'round', round_ord = coalesce((x ->> 'round_ord')::int, 0),
        starts_at = (x ->> 'starts_at')::timestamptz,
        lock_at = case when m.a is not null and m.b is not null and coalesce(m.lock_at, m.starts_at) <= now()
                       then coalesce(m.lock_at, m.starts_at) else (x ->> 'lock_at')::timestamptz end,
        a = x ->> 'a', b = x ->> 'b', best_of = (x ->> 'best_of')::int,
        updated_at = now()
      where id = m.id;
      v_upd := v_upd + 1;
    end if;

    -- eredmény a forrásból (csak egyértelmű adat, és csak nem kézi, még le nem zárt meccsre)
    if (x ->> 'status') = 'done' and (x ->> 'winner') in ('A', 'B', 'void') and m.status <> 'done' then
      update matches set status = 'done', winner = x ->> 'winner',
        score_a = (x ->> 'score_a')::int, score_b = (x ->> 'score_b')::int, updated_at = now()
      where id = m.id and not manual;
      v_res := v_res + 1;
    end if;
  end loop;

  insert into settings (key, value) values ('last_sync', json_build_object('at', now(), 'tournament', v_slug,
    'new', v_new, 'updated', v_upd, 'results', v_res, 'manual_skipped', v_skip, 'repaired', v_repair)::text)
  on conflict (key) do update set value = excluded.value;

  return json_build_object('tournament', v_slug, 'new', v_new, 'updated', v_upd, 'results', v_res,
                           'manual_skipped', v_skip, 'repaired', v_repair);
end $$;

create or replace function admin_tipsters(p_pin text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  return json_build_object('tipsters', coalesce((
    select json_agg(json_build_object('nick', nick, 'created_at', created_at,
                                      'picks', (select count(*) from picks where tipster_id = tipsters.id))
                    order by lower(nick))
    from tipsters), '[]'::json));
end $$;

-- A verseny két alap-bónuszkérdése (idempotens): összes 180-as, és hány 9 nyilas (0–4+)
create or replace function admin_add_default_questions(p_pin text, p_tournament text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  if not exists (select 1 from tournaments where slug = p_tournament) then
    return json_build_object('error', 'Nincs ilyen verseny.');
  end if;
  insert into questions (id, tournament, ord, label, hint, min_value, max_value, plus_top, scoring) values
    (p_tournament || ':180', p_tournament, 1, 'Hány 180-as lesz összesen a versenyen?',
     'A legközelebbi tipp 5, a második 3, a harmadik 1 pont.', 0, 5000, false, 'closest_531'),
    (p_tournament || ':9darter', p_tournament, 2, 'Hány 9 nyilas lesz a versenyen?',
     'Pontos találat 3 pont, eggyel mellé 1 pont.', 0, 4, true, 'exact3_near1')
  on conflict (id) do nothing;
  return json_build_object('questions', (select count(*) from questions where tournament = p_tournament));
end $$;

-- Bónuszkérdés eredménye (p_answer = null → visszavonás)
create or replace function admin_set_answer(p_pin text, p_question text, p_answer int) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  if p_answer is not null and p_answer < 0 then
    return json_build_object('error', 'Az eredmény nem lehet negatív.');
  end if;
  update questions set answer = p_answer where id = p_question;
  if not found then
    return json_build_object('error', 'Nincs ilyen kérdés.');
  end if;
  return json_build_object('question', p_question, 'answer', p_answer);
end $$;

create or replace function admin_delete_question(p_pin text, p_question text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  delete from questions where id = p_question;
  return json_build_object('deleted', p_question);
end $$;

create or replace function admin_delete_tipster(p_pin text, p_nick text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  delete from tipsters where lower(nick) = lower(trim(p_nick));
  return json_build_object('deleted', p_nick);
end $$;

create or replace function admin_reset_pin(p_pin text, p_nick text, p_new_pin text) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_err text := auth_admin(p_pin);
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
  if p_new_pin is null or p_new_pin !~ '^[0-9]{4}$' then
    return json_build_object('error', 'A PIN 4 számjegy legyen.');
  end if;
  update tipsters set pin_hash = crypt(p_new_pin, gen_salt('bf')) where lower(nick) = lower(trim(p_nick));
  delete from login_fails where lower(nick) = lower(trim(p_nick));
  return json_build_object('reset', p_nick);
end $$;

-- ---------------------------------------------------------------- PDC → csomag, az adatbázisban (felhős húzás, 2026-12-03)
-- A tools/lib/pdc.php pdc_build_payload() SQL-párja: ugyanazt a csomagot adja a PDC fixtures-válaszából
-- (a két megvalósítás egyezését a tests/db/probe-pcf.mjs ellenőrzi a mentett válaszokon). A húzást a
-- supabase/felho-import.sql ütemezi (pg_cron + pg_net); ez a rész hálózat nélkül tesztelhető.
create or replace function pdc_round_name(p text) returns text
language sql immutable as $$
  select case p when 'Last 128' then '1. kör' when 'Last 64' then '2. kör' when 'Last 32' then '3. kör'
                when 'Last 16' then 'Nyolcaddöntő' when 'Quarter-Final' then 'Negyeddöntő'
                when 'Semi-Final' then 'Elődöntő' when 'Final' then 'Döntő' else p end;
$$;

-- p_ranks: {participantID: helyezés} (opcionális); ha nincs, a dartsos meglévő helyezése marad
create or replace function pdc_payload(p_fx jsonb, p_t jsonb, p_ranks jsonb default null) returns jsonb
language plpgsql stable set search_path = public as $$
declare
  v_tz text := coalesce(p_t #>> '{conf,tz}', 'Europe/London');
  v_matches jsonb;
  v_darters jsonb;
begin
  with rows as (
    select r ->> 'id' as id, r -> 'attributes' as a, ord
    from jsonb_array_elements(coalesce(p_fx -> 'data', '[]'::jsonb)) with ordinality as x(r, ord)
  ), base as (
    select id, a, ord, coalesce(a #>> '{stage,name}', '?') as stage,
           coalesce(a ->> 'startDate', '9999') || ' ' || coalesce(a ->> 'startTime', '') as k,
           nullif(a #>> '{participant1,participantID}', '') as p1,
           nullif(a #>> '{participant2,participantID}', '') as p2,
           case when nullif(a ->> 'startDate', '') is not null and nullif(a ->> 'startTime', '') is not null
                then ((a ->> 'startDate') || ' ' || (a ->> 'startTime'))::timestamp at time zone v_tz end as t
    from rows
  ), stages as (
    select stage, row_number() over (order by min(k), min(ord)) as round_ord from base group by stage
  ), sess as (
    select id, t, case when lag(t) over w is null or t - lag(t) over w > interval '3 hours' then 1 else 0 end as brk
    from base where t is not null window w as (order by t, id)
  ), sess2 as (
    select id, t, sum(brk) over (order by t, id) as sid from sess
  ), locks as (
    select id, min(t) over (partition by sid) - interval '15 minutes' as lock_t from sess2
  ), m as (
    select b.*, s.round_ord, pdc_round_name(b.stage) as round, l.lock_t,
           case when b.a ->> 'status' = 'Result' and b.p1 is not null and b.p2 is not null then
             case b.a ->> 'winnerParticipantID' when b.p1 then 'A' when b.p2 then 'B' end end as winner
    from base b join stages s using (stage) left join locks l using (id)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', 'pdc:' || id, 'round', round, 'round_ord', round_ord,
           'starts_at', to_char(t at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
           'lock_at', to_char(lock_t at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
           'a', 'pdc:' || p1, 'b', 'pdc:' || p2,
           'best_of', (p_t #>> array['conf', 'best_of', round])::int,
           'status', case when winner is not null then 'done' else 'open' end,
           'winner', winner,
           'score_a', case when winner is not null then (a ->> 'participant1Score')::int end,
           'score_b', case when winner is not null then (a ->> 'participant2Score')::int end)
         order by round_ord, t nulls last, id), '[]'::jsonb)
  into v_matches from m;

  with p as (
    select r -> 'attributes' -> side as d
    from jsonb_array_elements(coalesce(p_fx -> 'data', '[]'::jsonb)) r, unnest(array['participant1', 'participant2']) side
  ), u as (
    select distinct on (d ->> 'participantID') d from p where nullif(d ->> 'participantID', '') is not null
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', 'pdc:' || (d ->> 'participantID'),
           'name', trim(coalesce(d ->> 'firstName', '') || ' ' || coalesce(d ->> 'lastName', '')),
           'nickname', d ->> 'nickname', 'country', d ->> 'countryCode',
           'ranking', coalesce((p_ranks ->> (d ->> 'participantID'))::int,
                               (select ranking from darters x where x.id = 'pdc:' || (d ->> 'participantID'))))
         order by d ->> 'participantID'), '[]'::jsonb)
  into v_darters from u;

  return jsonb_build_object('tournament', p_t, 'darters', v_darters, 'matches', v_matches);
end $$;

-- ---------------------------------------------------------------- jogosultságok
revoke all on function sync_apply(json) from public, anon, authenticated;
revoke all on function pdc_payload(jsonb, jsonb, jsonb) from public, anon, authenticated;
revoke all on function auth_tipster(text, text) from public, anon, authenticated;
revoke all on function auth_admin(text) from public, anon, authenticated;
revoke all on function match_json(matches) from public, anon, authenticated;
revoke all on function leaderboard_json(text) from public, anon, authenticated;
revoke all on function answer_points() from public, anon, authenticated;
revoke all on function question_json(questions) from public, anon, authenticated;

grant execute on function get_tournaments()                     to anon, authenticated;
grant execute on function get_board(text)                       to anon, authenticated;
grant execute on function get_overall()                         to anon, authenticated;
grant execute on function join_game(text, text)                 to anon, authenticated;
grant execute on function my_picks(text, text)                  to anon, authenticated;
grant execute on function place_pick(text, text, text, text)    to anon, authenticated;
grant execute on function admin_check(text)                     to anon, authenticated;
grant execute on function admin_set_match(text, text, text, text, integer, integer) to anon, authenticated;
grant execute on function admin_release_match(text, text)       to anon, authenticated;
grant execute on function admin_set_pairing(text, text, text, text, text, text, timestamptz) to anon, authenticated;
grant execute on function admin_sync(text, json)                to anon, authenticated;
grant execute on function admin_tipsters(text)                  to anon, authenticated;
grant execute on function admin_delete_tipster(text, text)      to anon, authenticated;
grant execute on function admin_reset_pin(text, text, text)     to anon, authenticated;
grant execute on function place_answer(text, text, text, integer)          to anon, authenticated;
grant execute on function admin_add_default_questions(text, text)          to anon, authenticated;
grant execute on function admin_set_answer(text, text, integer)            to anon, authenticated;
grant execute on function admin_delete_question(text, text)                to anon, authenticated;
