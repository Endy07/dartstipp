-- Helyi (Docker) Postgres előkészítése a Supabase-szerű környezethez: szerepek és az extensions séma.
-- Csak a helyi teszthez kell (tests/run-db-test.sh); Supabase-en ezek már megvannak.
create role anon nologin;
create role authenticated nologin;
create schema if not exists extensions;
