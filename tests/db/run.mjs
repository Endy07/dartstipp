// A DartsTipp séma + supabase/test-001.sql futtatása PGlite-ban (Postgres WASM, szerver és port nélkül).
// Egyszer: cd tests/db && npm install   — utána: node tests/db/run.mjs .
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const dir = process.argv[2];
const db = new PGlite({ extensions: { pgcrypto } });
const run = async (label, sql) => {
  try { const r = await db.exec(sql); console.log(`[${label}] rendben`); return r; }
  catch (e) { console.error(`[${label}] HIBA: ${e.message}`); process.exit(1); }
};
await run('elokeszites', readFileSync(join(dir, 'tests/pg-prep.sql'), 'utf8'));
await run('schema', readFileSync(join(dir, 'supabase/schema.sql'), 'utf8'));
await run('schema ujra (ujrafuttathato?)', readFileSync(join(dir, 'supabase/schema.sql'), 'utf8'));
for (const t of ['test-001', 'test-002']) {
  const res = await run(t, readFileSync(join(dir, `supabase/${t}.sql`), 'utf8'));
  const ok = res.find((r) => r.rows && r.rows[0] && r.rows[0].eredmeny);
  console.log(`Eredmény (${t}):`, ok ? ok.rows[0].eredmeny : 'nincs OK sor');
}
const left = await db.query("select count(*)::int n from matches");
console.log('Maradék meccs a visszagörgetés után:', left.rows[0].n);
