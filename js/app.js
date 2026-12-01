// DartsTipp — mobil-első felület. Nézetek (hash): #meccsek (alap), #ranglista, #szabalyok, #admin.
// Állapot: a választott verseny és a belépés (becenév + PIN) a localStorage-ban.
(function () {
  const cfg = window.DARTSTIPP_CONFIG;
  const api = window.createApi(cfg);
  const $ = (sel, el = document) => el.querySelector(sel);
  const app = $('#app');
  const TZ = 'Europe/Budapest';
  const LS_USER = 'dartstipp-user';
  const LS_T = 'dartstipp-tournament';

  let user = null;
  try { user = JSON.parse(localStorage.getItem(LS_USER)); } catch (e) { user = null; }
  let tournaments = [];
  let current = localStorage.getItem(LS_T) || cfg.defaultTournament;
  let board = null;
  let picks = {};
  let adminPin = sessionStorage.getItem('dartstipp-admin') || '';
  let lbScope = 'tournament';
  let timer = null;

  // ------------------------------------------------------------ segédek
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const fmtTime = (iso) => new Date(iso).toLocaleTimeString('hu-HU', { timeZone: TZ, hour: '2-digit', minute: '2-digit' });
  const dayKey = (iso) => new Date(iso).toLocaleDateString('sv-SE', { timeZone: TZ });
  const fmtDay = (iso) => new Date(iso).toLocaleDateString('hu-HU', { timeZone: TZ, weekday: 'long', month: 'long', day: 'numeric' });
  const COUNTRY = { 'GB-ENG': 'ENG', 'GB-SCT': 'SCO', 'GB-WLS': 'WAL', 'GB-NIR': 'NIR', NL: 'NED', DE: 'GER', BE: 'BEL', AT: 'AUT',
    IE: 'IRL', PL: 'POL', LV: 'LAT', LT: 'LTU', CZ: 'CZE', HU: 'HUN', ES: 'ESP', PT: 'POR', SE: 'SWE', DK: 'DEN', NO: 'NOR',
    FI: 'FIN', AU: 'AUS', NZ: 'NZL', US: 'USA', CA: 'CAN', JP: 'JPN', CN: 'CHN', HK: 'HKG', PH: 'PHI', ZA: 'RSA', KE: 'KEN',
    IN: 'IND', CH: 'SUI', IT: 'ITA', FR: 'FRA', HR: 'CRO', SK: 'SVK', SI: 'SLO', GI: 'GIB', BH: 'BRN', SA: 'KSA', TR: 'TUR' };
  const cc = (c) => (c ? (COUNTRY[c] || c.replace(/^GB-/, '')) : '');
  function rel(ms) {
    if (ms <= 0) return 'most';
    const m = Math.round(ms / 60000);
    if (m < 60) return `${m} perc`;
    const h = Math.floor(m / 60);
    if (h < 48) return `${h} óra ${m % 60} perc`;
    return `${Math.round(h / 24)} nap`;
  }
  function toast(msg, bad) {
    const t = $('#toast');
    t.textContent = msg;
    t.className = 'toast show' + (bad ? ' bad' : '');
    clearTimeout(toast.h);
    toast.h = setTimeout(() => { t.className = 'toast'; }, 2600);
  }
  const unitWord = (t) => (t && t.unit === 'sets' ? 'szett' : 'leg');

  // ------------------------------------------------------------ fejléc, navigáció
  function renderChrome() {
    $('#who').innerHTML = user
      ? `<button class="who" id="whoBtn" aria-label="Kilépés">${esc(user.nick)}</button>`
      : `<button class="who join" id="whoBtn">Belépés</button>`;
    $('#whoBtn').onclick = () => (user ? confirmLogout() : openJoin());
    const view = currentView();
    document.querySelectorAll('nav a').forEach((a) => a.setAttribute('aria-current', a.dataset.view === view ? 'page' : 'false'));
    const sel = $('#tsel');
    sel.innerHTML = tournaments.map((t) => `<option value="${esc(t.slug)}"${t.slug === current ? ' selected' : ''}>${esc(t.name)}</option>`).join('');
    sel.hidden = !tournaments.length || view === 'szabalyok';
  }
  const currentView = () => (location.hash.replace('#', '') || 'meccsek').split('/')[0];

  function confirmLogout() {
    if (confirm(`Kilépsz (${user.nick})? A tippjeid megmaradnak; ugyanazzal a becenévvel és PIN-nel visszajöhetsz.`)) {
      user = null; picks = {}; localStorage.removeItem(LS_USER); render();
    }
  }

  function openJoin(after) {
    const d = $('#joinDlg');
    d.innerHTML = `
      <form method="dialog" class="sheet" id="joinForm">
        <h2>Belépés a tippjátékba</h2>
        <p class="muted">Új becenévnél most jön létre a fiókod. Ha már játszottál, írd be ugyanazt a becenevet és PIN-t.</p>
        <label>Becenév<input name="nick" autocomplete="nickname" maxlength="20" required value="${esc(user ? user.nick : '')}"></label>
        <label>PIN (4 számjegy)<input name="pin" inputmode="numeric" pattern="[0-9]{4}" maxlength="4" autocomplete="off" required></label>
        <p class="err" id="joinErr" role="alert"></p>
        <div class="row"><button type="button" class="ghost" id="joinCancel">Mégse</button><button class="primary">Belépés</button></div>
      </form>`;
    d.showModal();
    $('#joinCancel').onclick = () => d.close();
    $('#joinForm').onsubmit = async (e) => {
      e.preventDefault();
      const f = e.target;
      try {
        const r = await api.join(f.nick.value, f.pin.value);
        user = { nick: r.nick, pin: f.pin.value };
        localStorage.setItem(LS_USER, JSON.stringify(user));
        picks = await api.myPicks(user.nick, user.pin);
        d.close();
        toast(r.created ? `Üdv, ${r.nick}! Tippelhetsz.` : `Szia, ${r.nick}!`);
        render();
        if (after) after();
      } catch (err) { $('#joinErr').textContent = err.message; }
    };
  }

  // ------------------------------------------------------------ adatok
  async function loadAll() {
    tournaments = await api.tournaments();
    if (!tournaments.find((t) => t.slug === current) && tournaments.length) {
      const live = tournaments.find((t) => t.open > 0) || tournaments[0];
      current = live.slug;
    }
    await loadBoard();
    if (user) { try { picks = await api.myPicks(user.nick, user.pin); } catch (e) { toast(e.message, true); } }
  }
  async function loadBoard() { board = current ? await api.board(current) : null; }

  // ------------------------------------------------------------ meccsek
  function darterBtn(m, side) {
    const d = m[side.toLowerCase()];
    const mine = picks[m.id] === side;
    const won = m.status === 'done' && m.winner === side;
    const cls = ['side', `side-${side}`, mine ? 'mine' : '', won ? 'won' : '', m.status === 'done' && m.winner && !won ? 'lost' : ''].join(' ');
    const meta = [d.ranking ? `#${d.ranking}` : '', cc(d.country)].filter(Boolean).join(' ');
    return `<button class="${cls}" data-pick="${esc(m.id)}" data-side="${side}" ${m.open ? '' : 'disabled'} aria-pressed="${mine}">
        <span class="nm">${esc(d.name)}</span>
        <span class="meta">${esc(meta)}${d.nickname ? ` <i>${esc(d.nickname)}</i>` : ''}</span>
      </button>`;
  }
  function matchCard(m, t) {
    const done = m.status === 'done';
    const mid = done && m.winner !== 'void' && m.score_a != null
      ? `<span class="score" aria-label="Eredmény">${m.score_a}<b>–</b>${m.score_b}</span>`
      : done && m.winner === 'void' ? '<span class="vs small">elmaradt</span>' : '<span class="vs">vs</span>';
    let foot = '';
    if (done) {
      const my = picks[m.id];
      const verdict = !my ? 'Nem tippeltél.' : m.winner === 'void' ? 'Elmaradt — nincs pont.' : my === m.winner ? 'Talált: +1 pont' : 'Nem talált.';
      const who = (m.picks || []).map((p) => `<span class="${p.side === m.winner ? 'hit' : ''}">${esc(p.nick)} → ${esc((p.side === 'A' ? m.a : m.b).name.split(' ').slice(-1)[0])}</span>`).join('');
      foot = `<div class="foot"><span class="${my && my === m.winner ? 'hit' : ''}">${verdict}</span>
        ${m.count_total ? `<details><summary>Tippek: ${m.count_a}–${m.count_b}</summary><div class="who-list">${who}</div></details>` : ''}</div>`;
    } else if (m.open) {
      foot = `<div class="foot"><span class="muted">${m.count_total} tipp · tippelhető ${fmtTime(m.lock_at)}-ig</span>${picks[m.id] ? '<button class="link" data-clear="' + esc(m.id) + '">Tipp törlése</button>' : ''}</div>`;
    } else {
      foot = `<div class="foot"><span class="locked">Lezárva — zajlik vagy hamarosan kezdődik</span><span class="muted">${m.count_total} tipp</span></div>`;
    }
    const bo = m.best_of ? ` · ${Math.ceil(m.best_of / 2)} nyert ${unitWord(t)}ig` : '';
    return `<article class="match ${done ? 'done' : m.open ? 'open' : 'closed'}" id="m-${esc(m.id)}">
      <header><time title="becsült kezdés">${m.starts_at ? fmtTime(m.starts_at) : '–'}</time><span>${esc(m.round)}${bo}</span></header>
      <div class="pair">${darterBtn(m, 'A')}${mid}${darterBtn(m, 'B')}</div>
      ${foot}
    </article>`;
  }
  function renderMatches() {
    if (!board || !board.tournament) {
      app.innerHTML = '<section class="empty"><h2>Még nincs feltöltött verseny</h2><p>A sorsolás megjelenése után itt lesznek a meccsek.</p></section>';
      return;
    }
    const t = board.tournament;
    const ready = board.matches.filter((m) => m.a && m.b);
    const later = board.matches.filter((m) => !(m.a && m.b));
    const nowMs = Date.parse(board.now);
    const next = ready.filter((m) => m.open).sort((a, b) => a.lock_at.localeCompare(b.lock_at))[0];
    const openN = ready.filter((m) => m.open).length;
    const mineOpen = ready.filter((m) => m.open && picks[m.id]).length;

    let html = `<section class="intro">
      <h1>${esc(t.name)}</h1>
      ${next ? `<p class="next">Következő zárás <strong>${fmtTime(next.lock_at)}</strong> — ${rel(Date.parse(next.lock_at) - nowMs)} múlva</p>` : ''}
      ${user ? `<p class="muted">${mineOpen} / ${openN} nyitott meccsre tippeltél.</p>`
             : `<p><button class="primary" id="joinCta">Belépés és tippelés</button></p>`}
    </section>`;

    const days = {};
    ready.forEach((m) => { const k = m.starts_at ? dayKey(m.starts_at) : 'zz'; (days[k] = days[k] || []).push(m); });
    const keys = Object.keys(days).sort();
    const todayK = dayKey(board.now);
    keys.forEach((k) => {
      const list = days[k];
      const allDone = list.every((m) => m.status === 'done');
      const open = !allDone || k >= todayK;
      html += `<details class="day" ${open ? 'open' : ''} id="d-${k}">
        <summary><h2>${k === 'zz' ? 'Időpont nélkül' : fmtDay(list[0].starts_at)}</h2><span class="muted">${list.length} meccs</span></summary>
        ${list.map((m) => matchCard(m, t)).join('')}
      </details>`;
    });
    if (later.length) {
      const rounds = {};
      later.forEach((m) => { rounds[m.round] = rounds[m.round] || { n: 0, at: m.starts_at, ord: m.round_ord }; rounds[m.round].n++; });
      html += `<section class="later"><h2>Később</h2><ul>${Object.entries(rounds).sort((a, b) => a[1].ord - b[1].ord)
        .map(([r, v]) => `<li><span>${esc(r)}</span><span class="muted">${v.n} meccs${v.at ? ` · ${fmtDay(v.at)}-tól` : ''}</span></li>`).join('')}</ul>
        <p class="muted">A párosítás az előző kör után kerül fel; utána lehet rá tippelni.</p></section>`;
    }
    app.innerHTML = html;
    if ($('#joinCta')) $('#joinCta').onclick = () => openJoin();
    // első megnyitáskor a mai napra ugrik (ha van aznap meccs)
    if (!renderMatches.scrolled) {
      renderMatches.scrolled = true;
      const el = keys.includes(todayK) && document.getElementById('d-' + todayK);
      if (el && keys[0] !== todayK) el.scrollIntoView({ block: 'start' });
    }
  }

  app.addEventListener('click', async (e) => {
    const b = e.target.closest('[data-pick]');
    const c = e.target.closest('[data-clear]');
    if (!b && !c) return;
    if (!user) { openJoin(); return; }
    const id = (b || c).dataset.pick || c.dataset.clear;
    const side = b ? (picks[id] === b.dataset.side ? null : b.dataset.side) : null;
    const prev = picks[id];
    if (side) picks[id] = side; else delete picks[id];
    renderMatches();
    try {
      await api.pick(user.nick, user.pin, id, side);
      toast(side ? 'Tipp mentve' : 'Tipp törölve');
      loadBoard().then(() => { if (currentView() === 'meccsek') renderMatches(); }).catch(() => {});
    } catch (err) {
      if (prev) picks[id] = prev; else delete picks[id];
      toast(err.message, true);
      await loadBoard();
      renderMatches();
    }
  });

  // ------------------------------------------------------------ ranglista
  async function renderBoardView() {
    let rows = [];
    let title = '';
    if (lbScope === 'season') {
      const o = await api.overall();
      rows = o.leaderboard;
      title = 'Összesítve — minden verseny';
    } else {
      rows = board ? board.leaderboard : [];
      title = board && board.tournament ? board.tournament.name : '';
    }
    let rank = 0, prevPts = null;
    const trs = rows.map((r, i) => {
      if (r.points !== prevPts) { rank = i + 1; prevPts = r.points; }
      const me = user && r.nick.toLowerCase() === user.nick.toLowerCase();
      return `<tr class="${me ? 'me' : ''}"><td class="rk">${rank}.</td><td>${esc(r.nick)}</td>
        <td class="num">${r.points}</td><td class="num muted">${r.decided ? Math.round((r.points / r.decided) * 100) + '%' : '–'}</td></tr>`;
    }).join('');
    app.innerHTML = `<section class="intro"><h1>Ranglista</h1>
      <div class="seg" role="tablist">
        <button role="tab" aria-selected="${lbScope === 'tournament'}" data-scope="tournament">Ez a verseny</button>
        <button role="tab" aria-selected="${lbScope === 'season'}" data-scope="season">Összesítve</button>
      </div><p class="muted">${esc(title)}</p></section>
      ${rows.length ? `<table class="lb"><thead><tr><th></th><th>Becenév</th><th class="num">Pont</th><th class="num">Találat</th></tr></thead><tbody>${trs}</tbody></table>
        <p class="muted small">Pontegyenlőségnél az áll elöl, akinek kevesebb eldőlt tippje volt.</p>`
        : '<p class="empty">Még nincs eldőlt tipp. Az első lejátszott meccs után itt a sorrend.</p>'}`;
    app.querySelectorAll('[data-scope]').forEach((b) => { b.onclick = () => { lbScope = b.dataset.scope; renderBoardView(); }; });
  }

  // ------------------------------------------------------------ szabályok
  function renderRules() {
    app.innerHTML = `<section class="prose">
      <h1>Hogyan működik</h1>
      <p>Minden meccsnél válaszd ki, szerinted ki nyer. A tipp a meccs menetrend szerinti kezdéséig módosítható, utána lezárul.</p>
      <p>Minden eltalált győztes <strong>1 pont</strong>. Ha egy meccs elmarad vagy valaki visszalép, azért senki nem kap pontot.
         Ha a párosítás a meccs előtt megváltozik, a tippek törlődnek — tippelj újra.</p>
      <p>Hogy ki kire tippelt, a meccs végén látszik. A ranglista versenyenként és összesítve is megvan.</p>
      <h2>Nincs pénz a játékban</h2>
      <p>A DartsTipp ingyenes pontverseny: nincs nevezési díj, nincs pénznyeremény, és nem fogadás.</p>
      <h2>Nem hivatalos</h2>
      <p>A DartsTipp független rajongói oldal. Nem áll kapcsolatban a Professional Darts Corporationnel (PDC), és a PDC nem támogatja.
         A versenyek nevei a jogtulajdonosaikéi; csak a verseny azonosítására használjuk őket.</p>
      <h2>Adatok</h2>
      <p>A játékhoz csak egy becenév és egy 4 jegyű PIN kell; e-mail-címet és más személyes adatot nem kérünk.
         A PIN titkosítva tárolódik. Ha törölni szeretnéd a fiókodat, szólj a szervezőnek.</p>
    </section>`;
  }

  // ------------------------------------------------------------ admin
  async function renderAdmin() {
    if (!adminPin) {
      app.innerHTML = `<section class="intro"><h1>Admin</h1>
        <form id="admForm" class="stack"><label>Admin-PIN<input name="pin" type="password" inputmode="numeric" autocomplete="off" required></label>
        <button class="primary">Belépés</button><p class="err" id="admErr" role="alert"></p></form>
        ${api.mode === 'demo' ? '<p class="muted">Demó módban az admin-PIN: 0000.</p>' : ''}</section>`;
      $('#admForm').onsubmit = async (e) => {
        e.preventDefault();
        try { await api.adminCheck(e.target.pin.value); adminPin = e.target.pin.value; sessionStorage.setItem('dartstipp-admin', adminPin); renderAdmin(); }
        catch (err) { $('#admErr').textContent = err.message; }
      };
      return;
    }
    const t = board && board.tournament;
    const nowMs = Date.parse(board ? board.now : new Date().toISOString());
    const ms = (board ? board.matches : []).filter((m) => m.a && m.b);
    // a legérdekesebbek elöl: elkezdődött, de nincs eredménye; utána a következő nyitottak; a lejátszottak a végén
    const pending = ms.filter((m) => m.status !== 'done' && (!m.open || Date.parse(m.lock_at) <= nowMs));
    const upcoming = ms.filter((m) => m.open).slice(0, 12);
    const finished = ms.filter((m) => m.status === 'done').slice(-12).reverse();
    const row = (m) => `<li class="adm" data-id="${esc(m.id)}">
        <div><strong>${esc(m.a.name)}</strong> – <strong>${esc(m.b.name)}</strong>
          <span class="muted small">${m.starts_at ? fmtDay(m.starts_at) + ' ' + fmtTime(m.starts_at) : ''} · ${esc(m.round)} · ${m.status}${m.winner ? ' · ' + m.winner : ''}</span></div>
        <div class="row wrap">
          <input class="sc" data-k="a" inputmode="numeric" value="${m.score_a ?? ''}" aria-label="${esc(m.a.name)} ${unitWord(t)}">
          <input class="sc" data-k="b" inputmode="numeric" value="${m.score_b ?? ''}" aria-label="${esc(m.b.name)} ${unitWord(t)}">
          <button data-act="result">Eredmény</button>
          ${m.status === 'open' ? '<button data-act="lock">Zárás most</button>' : '<button data-act="open">Újranyitás</button>'}
          <button data-act="void" class="ghost">Elmaradt</button>
          <button data-act="release" class="ghost" title="A kézi döntést visszaadja az automatának">Automata</button>
        </div></li>`;
    app.innerHTML = `<section class="intro"><h1>Admin</h1><p class="muted">${esc(t ? t.name : '')}${board && board.last_sync ? ` · utolsó import: ${esc(JSON.parse(board.last_sync).at || '')}` : ''}</p></section>
      <h2>Eredményre vár</h2>${pending.length ? `<ul class="adm-list">${pending.map(row).join('')}</ul>` : '<p class="muted">Nincs.</p>'}
      <h2>Következő nyitott meccsek</h2><ul class="adm-list">${upcoming.map(row).join('')}</ul>
      <h2>Utoljára lejátszva</h2><ul class="adm-list">${finished.map(row).join('')}</ul>
      <h2>Tippelők</h2><div id="tipsters" class="muted">Betöltés…</div>
      <p><button class="ghost" id="admOut">Kilépés az adminból</button></p>`;
    $('#admOut').onclick = () => { adminPin = ''; sessionStorage.removeItem('dartstipp-admin'); renderAdmin(); };
    app.querySelectorAll('.adm button[data-act]').forEach((b) => {
      b.onclick = async () => {
        const li = b.closest('.adm');
        const id = li.dataset.id;
        const sa = li.querySelector('[data-k=a]').value.trim();
        const sb = li.querySelector('[data-k=b]').value.trim();
        try {
          if (b.dataset.act === 'result') {
            if (sa === '' || sb === '' || sa === sb) throw new Error('Írd be mindkét állást (nem lehet egyenlő).');
            await api.adminSetMatch(adminPin, id, 'done', { score_a: +sa, score_b: +sb });
          } else if (b.dataset.act === 'lock') await api.adminSetMatch(adminPin, id, 'locked');
          else if (b.dataset.act === 'open') await api.adminSetMatch(adminPin, id, 'open');
          else if (b.dataset.act === 'void') { if (!confirm('Elmaradt / visszalépés: senki nem kap pontot. Biztos?')) return; await api.adminSetMatch(adminPin, id, 'done', { winner: 'void' }); }
          else if (b.dataset.act === 'release') await api.adminRelease(adminPin, id);
          toast('Mentve');
          await loadBoard();
          renderAdmin();
        } catch (err) { toast(err.message, true); }
      };
    });
    try {
      const ts = await api.adminTipsters(adminPin);
      $('#tipsters').innerHTML = ts.length ? `<ul class="adm-list">${ts.map((x) => `<li class="row between"><span>${esc(x.nick)} <span class="muted small">${x.picks} tipp</span></span>
        <span><button data-reset="${esc(x.nick)}" class="ghost">Új PIN</button> <button data-del="${esc(x.nick)}" class="ghost">Törlés</button></span></li>`).join('')}</ul>` : 'Még senki.';
      $('#tipsters').querySelectorAll('[data-del]').forEach((b) => { b.onclick = async () => {
        if (!confirm(`${b.dataset.del} törlése a tippjeivel együtt?`)) return;
        await api.adminDeleteTipster(adminPin, b.dataset.del); renderAdmin(); }; });
      $('#tipsters').querySelectorAll('[data-reset]').forEach((b) => { b.onclick = async () => {
        const np = prompt(`Új 4 jegyű PIN ${b.dataset.reset} számára:`);
        if (!np) return;
        try { await api.adminResetPin(adminPin, b.dataset.reset, np); toast('PIN átállítva'); } catch (err) { toast(err.message, true); } }; });
    } catch (err) { $('#tipsters').textContent = err.message; }
  }

  // ------------------------------------------------------------ fő
  async function render() {
    renderChrome();
    const v = currentView();
    if (v === 'ranglista') await renderBoardView();
    else if (v === 'szabalyok') renderRules();
    else if (v === 'admin') await renderAdmin();
    else renderMatches();
    $('#demoBar').hidden = api.mode !== 'demo';
  }

  $('#tsel').onchange = async (e) => {
    current = e.target.value;
    localStorage.setItem(LS_T, current);
    renderMatches.scrolled = false;
    await loadBoard();
    render();
  };
  window.addEventListener('hashchange', () => { window.scrollTo(0, 0); render(); });

  // frissítés: 30 mp-enként, ha az oldal látszik (zárás, eredmény, tippszám)
  function schedule() {
    clearInterval(timer);
    timer = setInterval(async () => {
      if (document.hidden || currentView() === 'admin' || document.querySelector('dialog[open]')) return;
      try { await loadBoard(); if (currentView() === 'meccsek') renderMatches(); } catch (e) { /* csendben újrapróbál */ }
    }, 30000);
  }

  (async () => {
    try { await loadAll(); } catch (e) { app.innerHTML = `<section class="empty"><h2>Nem sikerült betölteni</h2><p>${esc(e.message)}</p></section>`; renderChrome(); return; }
    render();
    schedule();
  })();
})();
