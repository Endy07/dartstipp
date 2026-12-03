// Háttér-elérés: élesben a Supabase RPC-függvényei (supabase/schema.sql), helyben / ?demo-val demó (localStorage).
// Mindkét háttér ugyanazt a felületet adja; hiba esetén Error-t dob olvasható üzenettel.

window.createApi = function createApi(cfg) {
  const q = new URLSearchParams(location.search);
  if (cfg.supabaseUrl && cfg.supabaseKey && !q.has('demo')) return supabaseApi(cfg);
  return demoApi(cfg, q.get('now'));
};

function supabaseApi(cfg) {
  const base = cfg.supabaseUrl.replace(/\/+$/, '') + '/rest/v1/rpc/';
  const headers = { apikey: cfg.supabaseKey, 'Content-Type': 'application/json' };
  if (!cfg.supabaseKey.startsWith('sb_')) headers.Authorization = 'Bearer ' + cfg.supabaseKey;

  async function rpc(fn, args) {
    let res;
    try {
      res = await fetch(base + fn, { method: 'POST', headers, body: JSON.stringify(args || {}) });
    } catch (e) {
      throw new Error('Nincs kapcsolat a szerverrel. Ellenőrizd a netet, és próbáld újra.');
    }
    const body = await res.json().catch(() => null);
    if (!res.ok) throw new Error((body && body.message) || `Szerverhiba (${res.status}).`);
    if (body && body.error) throw new Error(body.error);
    return body;
  }

  return {
    mode: 'live',
    tournaments: () => rpc('get_tournaments').then((r) => r.tournaments),
    board: (slug) => rpc('get_board', { p_tournament: slug }),
    overall: () => rpc('get_overall'),
    join: (nick, pin) => rpc('join_game', { p_nick: nick, p_pin: pin }),
    myPicks: (nick, pin) => rpc('my_picks', { p_nick: nick, p_pin: pin }).then((r) => ({ picks: r.picks || {}, answers: r.answers || {} })),
    pick: (nick, pin, match, side) => rpc('place_pick', { p_nick: nick, p_pin: pin, p_match: match, p_side: side }),
    answer: (nick, pin, question, value) => rpc('place_answer', { p_nick: nick, p_pin: pin, p_question: question, p_value: value }),
    adminAddQuestions: (pin, slug) => rpc('admin_add_default_questions', { p_pin: pin, p_tournament: slug }),
    adminSetAnswer: (pin, question, value) => rpc('admin_set_answer', { p_pin: pin, p_question: question, p_answer: value }),
    adminDeleteQuestion: (pin, question) => rpc('admin_delete_question', { p_pin: pin, p_question: question }),
    adminCheck: (pin) => rpc('admin_check', { p_pin: pin }),
    adminSetMatch: (pin, match, status, r = {}) => rpc('admin_set_match', {
      p_pin: pin, p_match: match, p_status: status, p_winner: r.winner || null,
      p_score_a: r.score_a ?? null, p_score_b: r.score_b ?? null,
    }),
    adminRelease: (pin, match) => rpc('admin_release_match', { p_pin: pin, p_match: match }),
    adminSetPairing: (pin, match, p) => rpc('admin_set_pairing', {
      p_pin: pin, p_match: match, p_a_name: p.a_name, p_a_country: p.a_country || null,
      p_b_name: p.b_name, p_b_country: p.b_country || null, p_starts_at: p.starts_at || null,
    }),
    adminTipsters: (pin) => rpc('admin_tipsters', { p_pin: pin }).then((r) => r.tipsters),
    adminDeleteTipster: (pin, nick) => rpc('admin_delete_tipster', { p_pin: pin, p_nick: nick }),
    adminResetPin: (pin, nick, newPin) => rpc('admin_reset_pin', { p_pin: pin, p_nick: nick, p_new_pin: newPin }),
  };
}

// Demó: ugyanazok a szabályok a böngészőben, a data/versenyek.json és a data/t/<slug>.json adataival.
// Admin-PIN demóban: 0000. A ?now=2026-12-12T00:00:00Z paraméterrel az „idő” eltolható (záráspróba).
function demoApi(cfg, nowParam) {
  const KEY = 'dartstipp-demo';
  const ADMIN = '0000';
  const offset = nowParam ? Date.parse(nowParam) - Date.now() : 0;
  const now = () => Date.now() + offset;
  const cache = {};
  let list = null;

  const load = () => { try { return JSON.parse(localStorage.getItem(KEY)) || null; } catch (e) { return null; } };
  const save = (s) => { try { localStorage.setItem(KEY, JSON.stringify(s)); } catch (e) { /* demóban nem baj */ } };
  // over: meccsenkénti admin-felülírás; questions: versenyenkénti bónuszkérdések; answers: becenév → kérdés → tipp
  const state = () => ({ questions: {}, answers: {}, ...(load() || { tipsters: [], picks: {}, over: {} }) });

  async function getList() {
    if (!list) {
      const r = await fetch('data/versenyek.json', { cache: 'no-cache' });
      const ix = await fetch('data/t/_index.json', { cache: 'no-cache' }).then((x) => (x.ok ? x.json() : [])).catch(() => []);
      list = (await r.json()).tournaments.filter((t) => t.active !== false && ix.includes(t.slug));
    }
    return list;
  }
  async function getT(slug) {
    if (!cache[slug]) {
      const r = await fetch(`data/t/${slug}.json`, { cache: 'no-cache' });
      cache[slug] = r.ok ? await r.json() : { matches: [], darters: [] };
    }
    return cache[slug];
  }
  function merged(m, s) {
    const o = s.over[m.id] || {};
    return { ...m, ...o, status: o.status || m.status || 'open' };
  }
  const isOpen = (m) => m.status === 'open' && m.a && m.b && (!(m.lock_at || m.starts_at) || now() < Date.parse(m.lock_at || m.starts_at));
  function auth(s, nick, pin) {
    const p = s.tipsters.find((x) => x.nick.toLowerCase() === String(nick).trim().toLowerCase());
    if (!p) throw new Error('Nincs ilyen becenév.');
    if (p.pin !== pin) throw new Error('Hibás PIN.');
    return p;
  }
  const admin = (pin) => { if (pin !== ADMIN) throw new Error('Hibás admin-PIN. (Demó módban: 0000)'); };
  const later = (fn) => new Promise((ok, no) => setTimeout(() => { try { ok(fn()); } catch (e) { no(e); } }, 100));

  async function allMatches() {
    const out = [];
    for (const t of await getList()) {
      const d = await getT(t.slug);
      d.matches.forEach((m) => out.push({ ...m, tournament: t.slug }));
    }
    return out;
  }
  // bónuszkérdés: zárás = a verseny első meccsének zárása (mint a supabase/schema.sql question_lock)
  function qLock(q, tMatches) {
    if (q.lock_at) return q.lock_at;
    const ls = tMatches.map((m) => m.lock_at || m.starts_at).filter(Boolean).sort();
    return ls[0] || null;
  }
  const qOpen = (q, tMatches) => q.answer == null && qLock(q, tMatches) && now() < Date.parse(qLock(q, tMatches));
  // pontok egy kérdésre: { nickLower: pont } (mint az answer_points)
  function qPoints(s, q) {
    if (q.answer == null) return {};
    const cap = (v) => Math.min(v, q.max);
    const rows = Object.entries(s.answers).filter(([, a]) => a[q.id] != null).map(([k, a]) => ({ k, d: Math.abs(cap(a[q.id]) - cap(q.answer)) }));
    const out = {};
    rows.forEach((r) => {
      const rk = 1 + rows.filter((x) => x.d < r.d).length;
      out[r.k] = q.scoring === 'closest_531' ? ({ 1: 5, 2: 3, 3: 1 }[rk] || 0) : ({ 0: 3, 1: 1 }[r.d] || 0);
    });
    return out;
  }
  function leaderboard(s, matches, slugs) {
    const byId = Object.fromEntries(matches.map((m) => [m.id, merged(m, s)]));
    const bonus = {};
    const answered = new Set();
    slugs.forEach((slug) => (s.questions[slug] || []).forEach((q) => {
      Object.entries(qPoints(s, q)).forEach(([k, p]) => { bonus[k] = (bonus[k] || 0) + p; });
      Object.entries(s.answers).forEach(([k, a]) => { if (a[q.id] != null) answered.add(k); });
    }));
    return s.tipsters.map((t) => {
      const k = t.nick.toLowerCase();
      const my = s.picks[k] || {};
      let mp = 0, decided = 0, picks = 0;
      Object.entries(my).forEach(([id, side]) => {
        const m = byId[id];
        if (!m) return;
        picks++;
        if (m.status === 'done' && (m.winner === 'A' || m.winner === 'B')) decided++;
        if (m.status === 'done' && m.winner === side) mp++;
      });
      const b = bonus[k] || 0;
      return { nick: t.nick, points: mp + b, match_points: mp, bonus: b, decided, picks, _in: picks > 0 || answered.has(k) };
    }).filter((r) => r._in).map(({ _in, ...r }) => r)
      .sort((a, b) => b.points - a.points || a.decided - b.decided || a.nick.localeCompare(b.nick, 'hu'));
  }
  async function findQ(id) {
    const slug = id.split(':')[0];
    const s = state();
    const q = (s.questions[slug] || []).find((x) => x.id === id);
    return { s, q, slug, tMatches: q ? (await getT(slug)).matches.map((m) => merged(m, s)) : [] };
  }

  return {
    mode: 'demo',
    tournaments: async () => {
      const s = state();
      const out = [];
      for (const t of await getList()) {
        const d = await getT(t.slug);
        const ms = d.matches.map((m) => merged(m, s));
        out.push({ slug: t.slug, name: t.name, kind: t.kind, starts_on: t.starts_on, ends_on: t.ends_on, unit: t.unit,
                   matches: ms.length, done: ms.filter((m) => m.status === 'done').length, open: ms.filter(isOpen).length });
      }
      return out.filter((t) => t.matches > 0).sort((a, b) => b.starts_on.localeCompare(a.starts_on));
    },
    board: async (slug) => {
      const t = (await getList()).find((x) => x.slug === slug);
      const d = await getT(slug);
      const s = state();
      const dar = Object.fromEntries(d.darters.map((x) => [x.id, x]));
      const matches = d.matches.map((m0) => {
        const m = merged(m0, s);
        const all = s.tipsters.map((p) => ({ nick: p.nick, side: (s.picks[p.nick.toLowerCase()] || {})[m.id] })).filter((x) => x.side);
        const done = m.status === 'done';
        return {
          id: m.id, round: m.round, round_ord: m.round_ord, starts_at: m.starts_at, lock_at: m.lock_at || m.starts_at, best_of: m.best_of, status: m.status,
          open: isOpen(m), winner: m.winner || null, score_a: m.score_a ?? null, score_b: m.score_b ?? null,
          a: dar[m.a] || null, b: dar[m.b] || null, count_total: all.length,
          count_a: done ? all.filter((x) => x.side === 'A').length : null,
          count_b: done ? all.filter((x) => x.side === 'B').length : null,
          picks: done ? all.sort((x, y) => x.nick.localeCompare(y.nick, 'hu')) : null,
        };
      }).sort((x, y) => (x.starts_at || 'z').localeCompare(y.starts_at || 'z') || x.round_ord - y.round_ord);
      const tMatches = d.matches.map((m) => merged(m, s));
      const questions = (s.questions[slug] || []).map((q) => {
        const open = !!qOpen(q, tMatches);
        const pts = qPoints(s, q);
        const all = s.tipsters.map((p) => ({ nick: p.nick, value: (s.answers[p.nick.toLowerCase()] || {})[q.id] })).filter((x) => x.value != null);
        return { ...q, lock_at: qLock(q, tMatches), open, count: all.length,
                 answers: open ? null : all.map((x) => ({ ...x, points: q.answer == null ? null : pts[x.nick.toLowerCase()] ?? 0 }))
                   .sort((x, y) => Math.abs(x.value - (q.answer ?? x.value)) - Math.abs(y.value - (q.answer ?? y.value)) || x.value - y.value) };
      });
      return { now: new Date(now()).toISOString(), tournament: t, matches, questions,
               leaderboard: leaderboard(s, d.matches, [slug]), last_sync: null };
    },
    overall: async () => {
      const s = state();
      return { now: new Date(now()).toISOString(), tipsters: s.tipsters.length,
               leaderboard: leaderboard(s, await allMatches(), (await getList()).map((t) => t.slug)) };
    },
    answer: async (nick, pin, qid, value) => {
      const { s, q, tMatches } = await findQ(qid);
      return later(() => {
        const p = auth(s, nick, pin);
        if (!q) throw new Error('Nincs ilyen kérdés.');
        if (!qOpen(q, tMatches)) throw new Error('Erre a kérdésre már nem lehet tippelni — lezárult.');
        if (value != null && (value < q.min || value > q.max)) throw new Error(`A tipp ${q.min} és ${q.max} között legyen.`);
        const k = p.nick.toLowerCase();
        s.answers[k] = s.answers[k] || {};
        if (value == null) delete s.answers[k][qid]; else s.answers[k][qid] = value;
        save(s);
        return { question: qid, value };
      });
    },
    adminAddQuestions: (pin, slug) => later(() => {
      admin(pin);
      const s = state();
      const have = s.questions[slug] || [];
      const def = [
        { id: `${slug}:180`, label: 'Hány 180-as lesz összesen a versenyen?', hint: 'A legközelebbi tipp 5, a második 3, a harmadik 1 pont.',
          min: 0, max: 5000, plus_top: false, scoring: 'closest_531', answer: null },
        { id: `${slug}:9darter`, label: 'Hány 9 nyilas lesz a versenyen?', hint: 'Pontos találat 3 pont, eggyel mellé 1 pont.',
          min: 0, max: 4, plus_top: true, scoring: 'exact3_near1', answer: null },
      ];
      s.questions[slug] = have.concat(def.filter((q) => !have.find((h) => h.id === q.id)));
      save(s);
      return { questions: s.questions[slug].length };
    }),
    adminSetAnswer: (pin, qid, value) => later(() => {
      admin(pin);
      const s = state();
      const q = (s.questions[qid.split(':')[0]] || []).find((x) => x.id === qid);
      if (!q) throw new Error('Nincs ilyen kérdés.');
      q.answer = value;
      save(s);
      return { question: qid, answer: value };
    }),
    adminDeleteQuestion: (pin, qid) => later(() => {
      admin(pin);
      const s = state();
      const slug = qid.split(':')[0];
      s.questions[slug] = (s.questions[slug] || []).filter((x) => x.id !== qid);
      save(s);
      return { deleted: qid };
    }),
    join: (nick, pin) => later(() => {
      const s = state();
      const n = String(nick).trim();
      if (!/^[\p{L}\p{N} _.\-]{2,20}$/u.test(n)) throw new Error('A becenév 2–20 karakter legyen (betű, szám, szóköz, _ . -).');
      if (!/^\d{4}$/.test(pin)) throw new Error('A PIN 4 számjegy legyen.');
      let p = s.tipsters.find((x) => x.nick.toLowerCase() === n.toLowerCase());
      let created = false;
      if (!p) { p = { nick: n, pin, created_at: new Date().toISOString() }; s.tipsters.push(p); created = true; save(s); }
      if (p.pin !== pin) throw new Error('Ez a becenév már foglalt, és a PIN nem egyezik. Ha a tiéd, írd be a régi PIN-edet.');
      return { nick: p.nick, created };
    }),
    myPicks: (nick, pin) => later(() => {
      const s = state();
      const p = auth(s, nick, pin);
      return { picks: s.picks[p.nick.toLowerCase()] || {}, answers: s.answers[p.nick.toLowerCase()] || {} };
    }),
    pick: async (nick, pin, matchId, side) => {
      const m0 = (await allMatches()).find((m) => m.id === matchId);
      return later(() => {
        const s = state();
        const p = auth(s, nick, pin);
        if (!m0) throw new Error('Nincs ilyen meccs.');
        if (!isOpen(merged(m0, s))) throw new Error('Erre a meccsre már nem lehet tippelni — lezárult.');
        const k = p.nick.toLowerCase();
        s.picks[k] = s.picks[k] || {};
        if (side) s.picks[k][matchId] = side; else delete s.picks[k][matchId];
        save(s);
        return { match: matchId, side };
      });
    },
    adminCheck: (pin) => later(() => { admin(pin); return { ok: true }; }),
    adminSetMatch: (pin, matchId, status, r = {}) => later(() => {
      admin(pin);
      let w = r.winner || null;
      if (status === 'done' && !w && r.score_a != null && r.score_b != null && r.score_a !== r.score_b) w = r.score_a > r.score_b ? 'A' : 'B';
      if (status === 'done' && !['A', 'B', 'void'].includes(w)) throw new Error('Eredményhez győztes kell (A, B vagy elmaradt), vagy egy nem döntetlen állás.');
      const s = state();
      const done = status === 'done';
      s.over[matchId] = { ...(s.over[matchId] || {}), status, winner: done ? w : null,
                          score_a: done ? r.score_a ?? null : null, score_b: done ? r.score_b ?? null : null, manual: true };
      save(s);
      return { match: matchId, status, winner: w };
    }),
    adminRelease: (pin, matchId) => later(() => { admin(pin); const s = state(); delete s.over[matchId]; save(s); return { match: matchId }; }),
    adminSetPairing: () => Promise.reject(new Error('Demóban a párosítás nem szerkeszthető.')),
    adminTipsters: (pin) => later(() => {
      admin(pin);
      const s = state();
      return s.tipsters.map((p) => ({ nick: p.nick, created_at: p.created_at, picks: Object.keys(s.picks[p.nick.toLowerCase()] || {}).length }));
    }),
    adminDeleteTipster: (pin, nick) => later(() => {
      admin(pin);
      const s = state();
      s.tipsters = s.tipsters.filter((p) => p.nick.toLowerCase() !== nick.toLowerCase());
      delete s.picks[nick.toLowerCase()];
      delete s.answers[nick.toLowerCase()];
      save(s);
      return { deleted: nick };
    }),
    adminResetPin: (pin, nick, newPin) => later(() => {
      admin(pin);
      if (!/^\d{4}$/.test(newPin)) throw new Error('A PIN 4 számjegy legyen.');
      const s = state();
      const p = s.tipsters.find((x) => x.nick.toLowerCase() === nick.toLowerCase());
      if (p) p.pin = newPin;
      save(s);
      return { reset: nick };
    }),
  };
}
