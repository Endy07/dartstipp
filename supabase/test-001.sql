-- DartsTipp — az adatbázis-szabályok tesztje. A Supabase SQL-szerkesztőjében (vagy psql-ben) futtatható:
-- minden egy tranzakcióban fut és a végén VISSZAGÖRGET, tehát éles adatbázison sem hagy nyomot.
-- Siker: egy „OK” sor. Hiba: kivétel a hibás lépés leírásával.
begin;

do $$
declare
  r json;
  v_pin constant text := 'teszt-admin-pin-001';
  fut constant text := to_char(now() + interval '2 hours', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  past constant text := to_char(now() - interval '1 hour', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  payload json;
begin
  insert into settings (key, value) values ('admin_pin_hash', extensions.crypt(v_pin, extensions.gen_salt('bf')))
  on conflict (key) do update set value = excluded.value;

  payload := json_build_object(
    'tournament', json_build_object('slug', 'teszt-001', 'name', 'Teszt verseny', 'kind', 'other', 'unit', 'sets',
                                    'starts_on', '2026-12-11', 'ends_on', '2026-12-12'),
    'darters', json_build_array(
      json_build_object('id', 't:a', 'name', 'Teszt Anna', 'country', 'HU', 'ranking', 1),
      json_build_object('id', 't:b', 'name', 'Teszt Béla', 'country', 'GB-ENG'),
      json_build_object('id', 't:c', 'name', 'Teszt Cili'),
      json_build_object('id', 't:d', 'name', 'Teszt Dani')),
    'matches', json_build_array(
      json_build_object('id', 't:m1', 'round', '1. kör', 'round_ord', 1, 'starts_at', fut, 'lock_at', fut, 'a', 't:a', 'b', 't:b', 'best_of', 5),
      json_build_object('id', 't:m2', 'round', '1. kör', 'round_ord', 1, 'starts_at', fut, 'lock_at', past, 'a', 't:c', 'b', 't:d'),
      json_build_object('id', 't:m3', 'round', 'Döntő', 'round_ord', 2, 'starts_at', fut),
      json_build_object('id', 't:m4', 'round', '1. kör', 'round_ord', 1, 'starts_at', fut, 'lock_at', fut, 'a', 't:c', 'b', 't:d')));

  -- feltöltés
  r := admin_sync('rossz-pin', payload);
  if r ->> 'error' is null then raise exception '1: rossz admin-PIN-nel is ment a szinkron'; end if;
  r := admin_sync(v_pin, payload);
  if (r ->> 'new')::int <> 4 then raise exception '2: 4 új meccs kellett volna: %', r; end if;

  -- csatlakozás, tipp
  r := join_game('Teszt Elek', '1234');
  if r ->> 'error' is not null then raise exception '3: csatlakozás: %', r; end if;
  r := join_game('teszt elek', '9999');
  if r ->> 'error' is null then raise exception '4: foglalt becenév más PIN-nel átment'; end if;
  r := place_pick('Teszt Elek', '1234', 't:m1', 'A');
  if r ->> 'error' is not null then raise exception '5: nyitott meccsre nem ment a tipp: %', r; end if;
  r := place_pick('Teszt Elek', '1234', 't:m2', 'A');
  if r ->> 'error' is null then raise exception '6: az ülés zárása (lock_at) után is ment a tipp'; end if;
  r := place_pick('Teszt Elek', '1234', 't:m3', 'A');
  if r ->> 'error' is null then raise exception '7: párosítás nélküli meccsre is ment a tipp'; end if;
  r := place_pick('Teszt Elek', '0000', 't:m1', 'B');
  if r ->> 'error' is null then raise exception '8: rossz PIN-nel is ment a tipp'; end if;
  r := place_pick('Teszt Elek', '1234', 't:m4', 'B');

  -- mások tippje a meccs vége előtt nem látszik
  r := get_board('teszt-001');
  if (select (m ->> 'picks') from json_array_elements(r -> 'matches') m where m ->> 'id' = 't:m1') is not null then
    raise exception '9: a tippek a meccs vége előtt látszanak';
  end if;
  if (select (m ->> 'open')::boolean from json_array_elements(r -> 'matches') m where m ->> 'id' = 't:m2') then
    raise exception '10: a lezárt ülés meccse nyitottnak látszik';
  end if;

  -- admin eredmény az állásból
  r := admin_set_match(v_pin, 't:m1', 'done', null, 3, 1);
  if r ->> 'winner' <> 'A' then raise exception '11: a 3–1-ből nem A lett a győztes: %', r; end if;
  r := admin_set_match(v_pin, 't:m1', 'done', 'B', 3, 1);
  if r ->> 'error' is null then raise exception '12: ellentmondó állás és győztes átment'; end if;
  r := get_board('teszt-001');
  if (select (x ->> 'points')::int from json_array_elements(r -> 'leaderboard') x where x ->> 'nick' = 'Teszt Elek') <> 1 then
    raise exception '13: a jó tipp nem 1 pont: %', r -> 'leaderboard';
  end if;
  if (select json_array_length(m -> 'picks') from json_array_elements(r -> 'matches') m where m ->> 'id' = 't:m1') <> 1 then
    raise exception '14: a lejátszott meccs tippjei nem látszanak';
  end if;

  -- a kézi döntést az import nem írja felül
  payload := json_build_object('tournament', payload -> 'tournament', 'matches', json_build_array(
    json_build_object('id', 't:m1', 'round', '1. kör', 'starts_at', fut, 'a', 't:a', 'b', 't:b', 'status', 'done', 'winner', 'B', 'score_a', 0, 'score_b', 3)));
  r := admin_sync(v_pin, payload);
  if (select winner from matches where id = 't:m1') <> 'A' then raise exception '15: az import felülírta a kézi eredményt'; end if;

  -- párosítás-változás nyitott meccsen: a tippek törlődnek
  payload := json_build_object('tournament', payload -> 'tournament', 'matches', json_build_array(
    json_build_object('id', 't:m4', 'round', '1. kör', 'starts_at', fut, 'lock_at', fut, 'a', 't:c', 'b', 't:a')));
  r := admin_sync(v_pin, payload);
  if exists (select 1 from picks where match_id = 't:m4') then raise exception '16: párosítás-változás után megmaradt a tipp'; end if;

  -- eredmény a forrásból (nem kézi meccsre)
  update matches set lock_at = null, starts_at = now() - interval '5 minutes' where id = 't:m4';
  payload := json_build_object('tournament', payload -> 'tournament', 'matches', json_build_array(
    json_build_object('id', 't:m4', 'round', '1. kör', 'starts_at', past, 'a', 't:c', 'b', 't:a', 'status', 'done', 'winner', 'B', 'score_a', 1, 'score_b', 3)));
  r := admin_sync(v_pin, payload);
  if (select status || winner from matches where id = 't:m4') <> 'doneB' then raise exception '17: a forrás eredménye nem került be: %', r; end if;

  -- elmaradt meccs: senki nem kap pontot
  r := admin_set_match(v_pin, 't:m1', 'done', 'void');
  if (select (x ->> 'points')::int from json_array_elements(leaderboard_json('teszt-001')) x where x ->> 'nick' = 'Teszt Elek') <> 0 then
    raise exception '18: elmaradt meccsért pont járt';
  end if;

  -- a böngésző a táblákat közvetlenül nem érheti el: minden táblán RLS, policy nélkül
  if exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
             where n.nspname = 'public' and c.relname in ('settings', 'tournaments', 'darters', 'matches', 'tipsters', 'picks', 'login_fails', 'questions', 'answers')
               and not c.relrowsecurity) then
    raise exception '19: van tábla RLS nélkül';
  end if;
  if exists (select 1 from pg_policies where schemaname = 'public') then raise exception '19b: van policy (szándékosan nincs)'; end if;
  if exists (select 1 from pg_roles where rolname = 'anon') then
    if has_function_privilege('anon', 'auth_admin(text)', 'execute') then raise exception '20: az anon hívhatja az auth_admin-t'; end if;
  end if;
end $$;

select 'OK' as eredmeny;
rollback;
