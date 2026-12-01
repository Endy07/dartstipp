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

-- Ranglista: p_tournament = null → minden verseny együtt (szezon)
create or replace function leaderboard_json(p_tournament text) returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(r order by r.points desc, r.decided asc, lower(r.nick)), '[]'::json)
  from (
    select t.nick,
           count(m.id) filter (where m.status = 'done' and m.winner = p.side)::int as points,
           count(m.id) filter (where m.status = 'done' and m.winner in ('A', 'B'))::int as decided,
           count(m.id)::int as picks
    from tipsters t
    join picks p on p.tipster_id = t.id
    join matches m on m.id = p.match_id and (p_tournament is null or m.tournament = p_tournament)
    group by t.id, t.nick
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
    'leaderboard', leaderboard_json(p_tournament),
    'last_sync', (select value from settings where key = 'last_sync')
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
  return json_build_object('picks',
    coalesce((select json_object_agg(match_id, side) from picks where tipster_id = a.id), '{}'::json));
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
  t json := p_payload -> 'tournament';
  d json;
  x json;
  m matches;
  v_slug text;
  v_new int := 0; v_upd int := 0; v_res int := 0; v_skip int := 0; v_repair int := 0;
  v_changed_with_picks int := 0;
begin
  if v_err is not null then
    return json_build_object('error', v_err);
  end if;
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

  insert into tournaments (slug, name, kind, starts_on, ends_on, unit, source_ref, updated_at)
  values (v_slug, t ->> 'name', coalesce(t ->> 'kind', 'other'), (t ->> 'starts_on')::date, (t ->> 'ends_on')::date,
          coalesce(t ->> 'unit', 'legs'), t ->> 'source_ref', now())
  on conflict (slug) do update set name = excluded.name, kind = excluded.kind, starts_on = excluded.starts_on,
    ends_on = excluded.ends_on, unit = excluded.unit, source_ref = excluded.source_ref, updated_at = now();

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
      update matches set round = x ->> 'round', round_ord = coalesce((x ->> 'round_ord')::int, 0),
        starts_at = (x ->> 'starts_at')::timestamptz, lock_at = (x ->> 'lock_at')::timestamptz, a = x ->> 'a', b = x ->> 'b', best_of = (x ->> 'best_of')::int,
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

-- ---------------------------------------------------------------- jogosultságok
revoke all on function auth_tipster(text, text) from public, anon, authenticated;
revoke all on function auth_admin(text) from public, anon, authenticated;
revoke all on function match_json(matches) from public, anon, authenticated;
revoke all on function leaderboard_json(text) from public, anon, authenticated;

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
