-- DartsTipp — bónuszkérdések tesztje (180-asok összesen, 9 nyilasok száma). Mint a test-001: tranzakcióban fut, a végén VISSZAGÖRGET.
-- Siker: egy „OK” sor. Hiba: kivétel a hibás lépés leírásával.
begin;

do $$
declare
  r json;
  v_pin constant text := 'teszt-admin-pin-002';
  fut constant text := to_char(now() + interval '2 hours', 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  q180 constant text := 'teszt-002:180';
  q9 constant text := 'teszt-002:9darter';
  pts int;
begin
  insert into settings (key, value) values ('admin_pin_hash', extensions.crypt(v_pin, extensions.gen_salt('bf')))
  on conflict (key) do update set value = excluded.value;

  r := admin_sync(v_pin, json_build_object(
    'tournament', json_build_object('slug', 'teszt-002', 'name', 'Teszt 2', 'kind', 'wc', 'unit', 'sets',
                                    'starts_on', '2026-12-11', 'ends_on', '2026-12-12'),
    'darters', json_build_array(json_build_object('id', 't2:a', 'name', 'A'), json_build_object('id', 't2:b', 'name', 'B')),
    'matches', json_build_array(
      json_build_object('id', 't2:m1', 'round', '1. kör', 'round_ord', 1, 'starts_at', fut, 'lock_at', fut, 'a', 't2:a', 'b', 't2:b'))));

  r := admin_add_default_questions('rossz', 'teszt-002');
  if r ->> 'error' is null then raise exception '1: rossz admin-PIN-nel is felvette a kérdéseket'; end if;
  r := admin_add_default_questions(v_pin, 'teszt-002');
  r := admin_add_default_questions(v_pin, 'teszt-002');   -- másodszor sem duplikál
  if (r ->> 'questions')::int <> 2 then raise exception '2: 2 kérdés kellett: %', r; end if;

  -- a zárás a verseny első meccsének zárása
  r := get_board('teszt-002');
  if (select (q ->> 'open')::boolean from json_array_elements(r -> 'questions') q where q ->> 'id' = q180) is not true then
    raise exception '3: a kérdés nem nyitott a verseny előtt: %', r -> 'questions';
  end if;

  perform join_game('Anna', '1111'); perform join_game('Béla', '2222'); perform join_game('Cili', '3333');
  perform join_game('Dani', '4444'); perform join_game('Edit', '5555');
  r := place_answer('Anna', '1111', q180, 1000);
  if r ->> 'error' is not null then raise exception '4: nyitott kérdésre nem ment a tipp: %', r; end if;
  perform place_answer('Béla', '2222', q180, 1040);   -- 1020-hoz: Béla 20, Anna 20 → holtverseny az élen
  perform place_answer('Cili', '3333', q180, 1050);   -- 30 → 3. hely (rank 3) → 1 pont
  perform place_answer('Dani', '4444', q180, 900);    -- 120 → 4. → 0
  r := place_answer('Edit', '5555', q180, 6000);
  if r ->> 'error' is null then raise exception '5: tartományon kívüli tipp átment'; end if;
  r := place_answer('Anna', '9999', q9, 1);
  if r ->> 'error' is null then raise exception '6: rossz PIN-nel is ment a bónusztipp'; end if;
  perform place_answer('Anna', '1111', q9, 2);
  perform place_answer('Béla', '2222', q9, 1);
  perform place_answer('Cili', '3333', q9, 4);        -- „4+”
  perform place_answer('Dani', '4444', q9, 3);        -- eggyel mellé → 1 pont

  -- zárás előtt mások válasza nem látszik; a my_picks visszaadja a sajátot
  r := get_board('teszt-002');
  if (select q ->> 'answers' from json_array_elements(r -> 'questions') q where q ->> 'id' = q180) is not null then
    raise exception '7: mások bónusztippje zárás előtt látszik';
  end if;
  if (my_picks('Anna', '1111') -> 'answers' ->> q180)::int <> 1000 then raise exception '8: my_picks nem adja vissza a bónusztippet'; end if;

  -- zárás (az első meccs zárása elmúlik) → nem módosítható, a válaszok látszanak
  update matches set lock_at = now() - interval '1 minute' where id = 't2:m1';
  r := place_answer('Anna', '1111', q180, 1020);
  if r ->> 'error' is null then raise exception '9: zárás után is ment a bónusztipp'; end if;
  r := get_board('teszt-002');
  if (select json_array_length(q -> 'answers') from json_array_elements(r -> 'questions') q where q ->> 'id' = q180) <> 4 then
    raise exception '10: zárás után nem látszik a 4 válasz';
  end if;

  -- kiértékelés: 180 = 1020; 9 nyilas = 5 (→ 4+)
  perform admin_set_answer(v_pin, q180, 1020);
  perform admin_set_answer(v_pin, q9, 5);
  select coalesce(sum(points), 0) into pts from answer_points() where tipster_id = (select id from tipsters where nick = 'Anna');
  if pts <> 5 then raise exception '11: Anna 5 pont kellett (180 holtverseny az élen, 9 nyilas 2 vs 4+ = 0), kapott: %', pts; end if;
  select coalesce(sum(points), 0) into pts from answer_points() where tipster_id = (select id from tipsters where nick = 'Béla');
  if pts <> 5 then raise exception '12: Béla 5 pont kellett, kapott: %', pts; end if;
  select coalesce(sum(points), 0) into pts from answer_points() where tipster_id = (select id from tipsters where nick = 'Cili');
  if pts <> 4 then raise exception '13: Cili 1 + 3 (4+ pontos) = 4 pont kellett, kapott: %', pts; end if;
  select coalesce(sum(points), 0) into pts from answer_points() where tipster_id = (select id from tipsters where nick = 'Dani');
  if pts <> 1 then raise exception '14: Dani 0 (180) + 1 (9 nyilas eggyel mellé) pont kellett, kapott: %', pts; end if;

  -- a ranglistán a bónusz külön oszlopban és a pontokban is; meccstipp nélkül is szerepel
  r := leaderboard_json('teszt-002');
  if (select (x ->> 'bonus')::int from json_array_elements(r) x where x ->> 'nick' = 'Cili') <> 4
     or (select (x ->> 'points')::int from json_array_elements(r) x where x ->> 'nick' = 'Cili') <> 4 then
    raise exception '15: a ranglista bónusza hibás: %', r;
  end if;
  perform place_pick('Anna', '1111', 't2:m1', 'A');   -- már zárt → nem megy, de a ranglista így is számol
  update matches set lock_at = now() + interval '1 hour' where id = 't2:m1';
  perform place_pick('Anna', '1111', 't2:m1', 'A');
  perform admin_set_match(v_pin, 't2:m1', 'done', null, 3, 0);
  if (select (x ->> 'points')::int from json_array_elements(leaderboard_json('teszt-002')) x where x ->> 'nick' = 'Anna') <> 6 then
    raise exception '16: Anna 1 meccspont + 5 bónusz = 6 kellett: %', leaderboard_json('teszt-002');
  end if;
  if (select (x ->> 'points')::int from json_array_elements(leaderboard_json(null)) x where x ->> 'nick' = 'Anna') < 6 then
    raise exception '17: az összesített ranglistában nincs benne a bónusz';
  end if;

  -- visszavonás: az eredmény törlésével a bónusz eltűnik
  perform admin_set_answer(v_pin, q9, null);
  select coalesce(sum(points), 0) into pts from answer_points() where tipster_id = (select id from tipsters where nick = 'Cili');
  if pts <> 1 then raise exception '18: az eredmény visszavonása után is számol: %', pts; end if;

  if exists (select 1 from pg_roles where rolname = 'anon') then
    if has_function_privilege('anon', 'answer_points()', 'execute') then raise exception '19: az anon hívhatja az answer_points-ot'; end if;
  end if;
end $$;

select 'OK' as eredmeny;
rollback;
