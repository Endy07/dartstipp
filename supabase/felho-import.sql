-- DartsTipp — felhős import (2026-12-03): a Supabase maga húzza a PDC-ből a menetrendet és az eredményt,
-- 2 percenként, a gép nélkül (pg_cron + pg_net, a UfcTipp espn_tick mintájára). Előfeltétel: schema.sql.
-- Újrafuttatható. A gépes ütemezés (tools\import-hidden.vbs) mellette tartaléknak maradhat — ugyanazt írja.
--
-- Működés: minden futás (1) feldolgozza az előző kérés válaszát (pdc_payload → sync_apply), (2) új kérést indít a
-- következő aktív versenyre (kezdés előtt 3 nappal – vége után 1 nappal; tournaments.source_ref = 'pdc:<id>').
-- Az átalakító SQL-ben van (schema.sql: pdc_payload), egyezése a PHP-val tesztelve (tests/db/probe-pcf.mjs).
-- Állapot: settings 'pdc_last' (utolsó feldolgozás), 'pdc_last_error' (utolsó hiba), 'last_sync' (a szinkron számai).
-- FIGYELEM: a PDC-forrás a zárt próbához való (tools/lib/pdc.php fejléce).

create extension if not exists pg_cron;
create extension if not exists pg_net;

create or replace function pdc_tick() returns void
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_req bigint;
  v_slug text;
  v_body text;
  v_status int;
  v_errmsg text;
  v_t tournaments;
  v_res json;
  v_n int;
begin
  -- 1. az előző kérés válasza
  select (value::json ->> 'req')::bigint, value::json ->> 'slug' into v_req, v_slug from settings where key = 'pdc_req';
  if v_req is not null then
    select content, status_code, error_msg into v_body, v_status, v_errmsg from net._http_response where id = v_req;
    if found then
      delete from settings where key = 'pdc_req';
      begin
        if v_status is distinct from 200 then
          raise exception 'PDC-válasz: HTTP % %', v_status, coalesce(v_errmsg, '');
        end if;
        select * into v_t from tournaments where slug = v_slug;
        v_res := sync_apply(pdc_payload(v_body::jsonb,
          jsonb_build_object('slug', v_t.slug, 'name', v_t.name, 'kind', v_t.kind, 'unit', v_t.unit,
                             'starts_on', v_t.starts_on, 'ends_on', v_t.ends_on, 'source_ref', v_t.source_ref,
                             'conf', v_t.sync_conf))::json);
        insert into settings (key, value) values ('pdc_last', json_build_object('at', now(), 'slug', v_slug, 'result', v_res)::text)
        on conflict (key) do update set value = excluded.value;
        if v_res ->> 'error' is not null then
          raise exception '%', v_res ->> 'error';
        end if;
      exception when others then
        insert into settings (key, value) values ('pdc_last_error', to_char(now(), 'YYYY-MM-DD HH24:MI:SS') || ' ' || v_slug || ': ' || sqlerrm)
        on conflict (key) do update set value = excluded.value;
      end;
    elsif exists (select 1 from settings where key = 'pdc_req' and now() - (value::json ->> 'at')::timestamptz > interval '10 minutes') then
      delete from settings where key = 'pdc_req';   -- elveszett kérés: újrakezdjük
    else
      return;   -- a válasz még úton van
    end if;
  end if;

  -- 2. új kérés: az aktív versenyek közül körbe-körbe (futásonként egy)
  select count(*) into v_n from tournaments
  where source_ref like 'pdc:%' and current_date between starts_on - 3 and ends_on + 1;
  if v_n = 0 then
    return;
  end if;
  select * into v_t from tournaments
  where source_ref like 'pdc:%' and current_date between starts_on - 3 and ends_on + 1
  order by starts_on, slug offset ((extract(epoch from now())::bigint / 120) % v_n) limit 1;

  v_req := net.http_get(
    url := 'https://fixtures.darts.web.gc.pdcservices.co.uk/v2?filter=tournamentID%3Aeq%3A'
           || substr(v_t.source_ref, 5) || '&page.size=500',
    headers := jsonb_build_object('User-Agent', 'DartsTipp/0.1', 'Accept', 'application/json'),
    timeout_milliseconds := 20000);
  insert into settings (key, value) values ('pdc_req', json_build_object('req', v_req, 'slug', v_t.slug, 'at', now())::text)
  on conflict (key) do update set value = excluded.value;
end $$;

revoke all on function pdc_tick() from public, anon, authenticated;

-- ütemezés: 2 percenként (újrafuttatáskor felülírja ugyanazt a nevű feladatot)
select cron.schedule('dartstipp-pdc', '*/2 * * * *', 'select public.pdc_tick()');

-- Ellenőrzés kézzel:
--   select public.pdc_tick();  (kétszer, köztük pár másodperc) → select key, value from settings where key like 'pdc%' or key = 'last_sync';
-- Leállítás: select cron.unschedule('dartstipp-pdc');
