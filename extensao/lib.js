// Configuração e funções compartilhadas entre o popup e a página de configuração.
const CFG = {
  sbUrl: 'https://cczqveaozswobnwsanoj.supabase.co',
  sbKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNjenF2ZWFvenN3b2Jud3Nhbm9qIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTEyMjAzNDAsImV4cCI6MjEwNjc5NjM0MH0.zswSbOzsimIIEYCREjsdUMK3a1G4bR5cIcDyHvnN-JA',
  // Contas Google: a pessoal lê calendários + Gmail; a do trabalho lê o Gmail (e o calendário do trabalho, se a pessoal não conseguir).
  accounts: {
    pessoal: { email: 'cewaks@gmail.com', label: 'Pessoal' },
    trabalho: { email: 'yossef.wakslicht@worthy.com', label: 'Trabalho' }
  },
  calendars: [
    { id: 'cewaks@gmail.com', label: 'Pessoal', color: '#2f6f5e' },
    { id: 'yossef.wakslicht@worthy.com', label: 'Trabalho', color: '#5b7fa6', work: true },
    { id: 'family09721499730358130368@group.calendar.google.com', label: 'Família', color: '#b7791f' },
    { id: 'pt-br.judaism#holiday@group.v.calendar.google.com', label: 'Feriados', color: '#8a6fb0' }
  ],
  // Calendários extras da conta do trabalho, procurados pelo nome (ex.: "Dealers Squad")
  workExtra: ['dealers squad'],
  scopes: {
    pessoal: 'https://www.googleapis.com/auth/calendar.readonly https://www.googleapis.com/auth/gmail.modify',
    trabalho: 'https://www.googleapis.com/auth/calendar.readonly https://www.googleapis.com/auth/gmail.modify'
  }
};

const store = {
  get: k => new Promise(r => chrome.storage.local.get(k, v => r(v[k]))),
  set: (k, v) => new Promise(r => chrome.storage.local.set({ [k]: v }, r))
};

const ymd = d => { d = d || new Date(); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0') };
const td = () => ymd();
const ad = (s, n) => { const d = new Date(s + 'T12:00'); d.setDate(d.getDate() + n); return ymd(d) };
const addm = (s, m) => { const d = new Date(s + 'T12:00'); d.setMonth(d.getMonth() + m); return ymd(d) };
const uid = () => Math.random().toString(36).slice(2, 9);
const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

/* ---------- Supabase (app Tarefas) ---------- */
async function sbAuth(body, grant) {
  const r = await fetch(CFG.sbUrl + '/auth/v1/token?grant_type=' + grant, {
    method: 'POST', headers: { apikey: CFG.sbKey, 'Content-Type': 'application/json' }, body: JSON.stringify(body)
  });
  const j = await r.json();
  if (!r.ok) throw new Error(j.error_description || j.msg || 'Falha no login');
  const s = { at: j.access_token, rt: j.refresh_token, exp: Date.now() + (j.expires_in - 60) * 1000, uid: j.user.id, email: j.user.email };
  const m = await sbGet('/rest/v1/members?select=household,slot,name&user_id=eq.' + s.uid, s.at);
  if (!m.length) throw new Error('Esta conta ainda não tem uma casa no app Tarefas.');
  s.hh = m[0].household; s.slot = m[0].slot; s.name = m[0].name;
  await store.set('sb', s);
  return s;
}
const sbLogin = (email, password) => sbAuth({ email, password }, 'password');
async function sbSession() {
  let s = await store.get('sb');
  if (!s) return null;
  if (Date.now() > s.exp) { try { s = await sbAuth({ refresh_token: s.rt }, 'refresh_token') } catch (e) { await store.set('sb', null); return null } }
  return s;
}
async function sbGet(path, at) {
  const r = await fetch(CFG.sbUrl + path, { headers: { apikey: CFG.sbKey, Authorization: 'Bearer ' + at } });
  if (!r.ok) throw new Error('Tarefas: erro ' + r.status);
  return r.json();
}
async function sbWrite(method, path, s, body) {
  const r = await fetch(CFG.sbUrl + path, {
    method, headers: { apikey: CFG.sbKey, Authorization: 'Bearer ' + s.at, 'Content-Type': 'application/json', Prefer: 'return=minimal' }, body: JSON.stringify(body)
  });
  if (!r.ok) throw new Error('Tarefas: erro ' + r.status + ' ' + (await r.text()).slice(0, 120));
}
async function loadTasks(s) {
  const rows = await sbGet('/rest/v1/items?select=id,data&kind=eq.task&deleted=eq.false&household=eq.' + s.hh, s.at);
  return rows.map(r => Object.assign(r.data, { id: r.id }));
}
function newTask(s, o) {
  return Object.assign({ id: uid(), t: '', st: 'fazer', pri: 1, due: '', tm: '', who: 'eu', priv: false, c: s.slot, next: '', wn: '', ph: '', ch: '', subs: [], nt: '', log: [], min: 0, foc: false, rec: '', per: 0, ant: 14, lt: false, rm: [], up: td() }, o);
}
async function insertTask(s, t) {
  await sbWrite('POST', '/rest/v1/items', s, { household: s.hh, id: t.id, kind: 'task', owner: s.uid, priv: !!t.priv, data: t });
}
async function updateTask(s, t, msg) {
  const d = JSON.parse(JSON.stringify(t));
  d.log = (d.log || []).concat({ d: td(), m: msg || 'Editada' }); d.up = td();
  await sbWrite('PATCH', '/rest/v1/items?household=eq.' + s.hh + '&id=eq.' + t.id, s, { data: d, deleted: false, updated_at: new Date().toISOString() });
  return d;
}
// Mesmo comportamento do app: marca como feita e, se for periódica, cria a próxima.
async function completeTask(s, t) {
  const d = JSON.parse(JSON.stringify(t)); delete d.id;
  d.st = 'feito'; d.foc = false; d.log = (d.log || []).concat({ d: td(), m: 'Concluída' }); d.up = td();
  await sbWrite('PATCH', '/rest/v1/items?household=eq.' + s.hh + '&id=eq.' + t.id, s, { data: Object.assign(d, { id: t.id }), deleted: false, updated_at: new Date().toISOString() });
  if (t.per) {
    const n = newTask(s, Object.assign({}, t, { id: uid(), st: 'fazer', lt: true, log: [], subs: (t.subs || []).map(x => ({ t: x.t, d: 0 })), due: addm(td(), t.per), up: td(), foc: false }));
    await insertTask(s, n);
  }
}
// Igual ao "Anotar rápido" do app: "hoje"/"amanhã" no texto viram a data.
function quick(text, st) {
  const x = text.trim().replace(/\s+/g, ' '), l = x.toLowerCase();
  let due = ''; if (/amanh[ãa]/.test(l)) due = ad(td(), 1); else if (/\bhoje\b/.test(l)) due = td();
  let t = x, nt = ''; if (x.length > 70) { t = x.split(/[.!?;]/)[0] || x; if (t.length > 60) t = t.slice(0, 60).replace(/\s\S*$/, '') + '…'; nt = x }
  return { t: t[0].toUpperCase() + t.slice(1), nt, due: st === 'ideia' ? '' : due, st };
}

// Mesmo link do app: abre o Google Agenda (conta pessoal) já preenchido com a tarefa.
function calLink(t) {
  const a = t.due.replace(/-/g, '');
  let d;
  if (t.tm) { const h = +t.tm.slice(0, 2); d = a + 'T' + t.tm.replace(':', '') + '00/' + a + 'T' + String(Math.min(h + 1, 23)).padStart(2, '0') + t.tm.slice(3) + '00' }
  else d = a + '/' + ad(t.due, 1).replace(/-/g, '');
  return 'https://calendar.google.com/calendar/render?action=TEMPLATE&authuser=' + encodeURIComponent(CFG.accounts.pessoal.email) +
    '&text=' + encodeURIComponent(t.t) + '&dates=' + d + '&details=' + encodeURIComponent(t.next || t.nt || '');
}

/* ---------- Gmail: prévia e marcar como lido ---------- */
function b64u(s) {
  const bin = atob(s.replace(/-/g, '+').replace(/_/g, '/'));
  return new TextDecoder('utf-8').decode(Uint8Array.from(bin, c => c.charCodeAt(0)));
}
function htmlToText(h) {
  const d = new DOMParser().parseFromString(h, 'text/html');
  d.querySelectorAll('style,script,head').forEach(e => e.remove());
  d.querySelectorAll('br').forEach(e => e.replaceWith('\n'));
  d.querySelectorAll('p,div,tr,li,h1,h2,h3').forEach(e => e.append('\n'));
  return (d.body ? d.body.textContent : '').replace(/[ \t\u00a0]+/g, ' ').replace(/\n\s*\n\s*\n+/g, '\n\n').trim();
}
async function mailBody(id, token) {
  const m = await gGet('https://gmail.googleapis.com/gmail/v1/users/me/messages/' + id + '?format=full', token);
  let plain = '', html = '';
  (function walk(p) {
    if (!p) return;
    if (p.mimeType === 'text/plain' && p.body && p.body.data && !plain) plain = b64u(p.body.data);
    else if (p.mimeType === 'text/html' && p.body && p.body.data && !html) html = b64u(p.body.data);
    (p.parts || []).forEach(walk);
  })(m.payload);
  return (plain || htmlToText(html) || m.snippet || '').trim();
}
async function markRead(id, token) {
  const r = await fetch('https://gmail.googleapis.com/gmail/v1/users/me/messages/' + id + '/modify', {
    method: 'POST', headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' }, body: JSON.stringify({ removeLabelIds: ['UNREAD'] })
  });
  if (!r.ok) { const e = new Error('Gmail ' + r.status); e.status = r.status; throw e }
}

/* ---------- Google ---------- */
const redirectUri = () => chrome.identity.getRedirectURL();
async function gToken(acct, interactive) {
  const g = (await store.get('g')) || {}, cur = g[acct];
  if (cur && cur.token && Date.now() < cur.exp) return cur.token;
  const cid = await store.get('clientId');
  if (!cid) return null;
  if (!interactive && !(cur && cur.ok)) return null;
  const u = new URL('https://accounts.google.com/o/oauth2/v2/auth');
  u.searchParams.set('client_id', cid);
  u.searchParams.set('response_type', 'token');
  u.searchParams.set('redirect_uri', redirectUri());
  u.searchParams.set('scope', CFG.scopes[acct]);
  u.searchParams.set('login_hint', CFG.accounts[acct].email);
  u.searchParams.set('include_granted_scopes', 'true');
  if (!interactive) u.searchParams.set('prompt', 'none');
  try {
    const back = await chrome.identity.launchWebAuthFlow(interactive ? { url: u.toString(), interactive: true } : { url: u.toString(), interactive: false, abortOnLoadForNonInteractive: false, timeoutMsForNonInteractive: 8000 });
    const p = new URLSearchParams(new URL(back).hash.slice(1));
    if (!p.get('access_token')) throw new Error(p.get('error') || 'sem token');
    const sc = p.get('scope') || '';
    g[acct] = { token: p.get('access_token'), exp: Date.now() + (+p.get('expires_in') - 60) * 1000, ok: true, cal: sc.includes('calendar'), mail: sc.includes('gmail'), mod: sc.includes('gmail.modify') };
    await store.set('g', g);
    return g[acct].token;
  } catch (e) {
    if (interactive) throw e;
    return null;
  }
}
async function gGet(url, token) {
  const r = await fetch(url, { headers: { Authorization: 'Bearer ' + token } });
  if (!r.ok) { const e = new Error('Google ' + r.status); e.status = r.status; throw e }
  return r.json();
}
// Todos os calendários das duas contas (para escolher na ⚙️ e para ler os eventos)
async function calendarListAll(tokP, tokW) {
  const out = [];
  for (const [acct, tok] of [['trabalho', tokW], ['pessoal', tokP]]) {
    if (!tok) continue;
    try {
      const L = await gGet('https://www.googleapis.com/calendar/v3/users/me/calendarList?maxResults=250', tok);
      (L.items || []).forEach(it => {
        if (out.some(c => c.id === it.id)) return; // mesmo calendário nas duas contas: fica o do trabalho (vê os nomes)
        const known = CFG.calendars.find(c => c.id === it.id);
        out.push({ id: it.id, acct, label: known ? known.label : (it.summaryOverride || it.summary || it.id), color: known ? known.color : (it.backgroundColor || '#5b7fa6') });
      });
    } catch (e) { }
  }
  return out;
}
const calDefault = c => CFG.calendars.some(x => x.id === c.id) || /dealer/i.test(c.label);

async function loadEvents(tokP, tokW, from, to) {
  const sel = (await store.get('calSel')) || {};
  const all = await calendarListAll(tokP, tokW);
  if (all.length) {
    const out = [], errs = [];
    for (const c of all.filter(c => sel[c.id] !== undefined ? sel[c.id] : calDefault(c))) {
      const tok = c.acct === 'trabalho' ? tokW : tokP;
      try {
        const u = 'https://www.googleapis.com/calendar/v3/calendars/' + encodeURIComponent(c.id) +
          '/events?singleEvents=true&orderBy=startTime&maxResults=100&timeMin=' + encodeURIComponent(new Date(from + 'T00:00').toISOString()) +
          '&timeMax=' + encodeURIComponent(new Date(to + 'T00:00').toISOString());
        const j = await gGet(u, tok);
        const cal = { id: c.id, label: c.label, color: c.color, work: c.acct === 'trabalho' };
        (j.items || []).forEach(e => pushEvent(out, e, cal, from, to));
      } catch (e) { errs.push(c.label) }
    }
    return { events: out, errs };
  }
  return loadEventsOld(tokP, tokW, from, to);
}
function pushEvent(out, e, c, from, to) {
  if (e.status === 'cancelled') return;
  if ((e.attendees || []).some(a => a.self && a.responseStatus === 'declined')) return;
  const allDay = !!(e.start && e.start.date);
  const sd = allDay ? e.start.date : ymd(new Date(e.start.dateTime));
  const ed = allDay ? ad(e.end.date, -1) : ymd(new Date(e.end.dateTime));
  for (let d = sd; d <= ed && d < to; d = ad(d, 1)) {
    if (d < from) continue;
    const tm = allDay || d !== sd ? '' : new Date(e.start.dateTime).toTimeString().slice(0, 5);
    const au = c.work ? CFG.accounts.trabalho.email : CFG.accounts.pessoal.email, wa = u => u ? u + (u.includes('?') ? '&' : '?') + 'authuser=' + encodeURIComponent(au) : '';
    out.push({ kind: 'ev', day: d, tm, t: e.summary || '(sem título)', cal: c, link: wa(e.htmlLink), meet: wa(e.hangoutLink || '') });
  }
}

async function loadEventsOld(tokP, tokW, from, to) {
  const out = [], errs = [], cals = CFG.calendars.slice();
  if (tokW) {
    try {
      const L = await gGet('https://www.googleapis.com/calendar/v3/users/me/calendarList?maxResults=250', tokW);
      (L.items || []).forEach(it => {
        const n = (it.summaryOverride || it.summary || '').toLowerCase();
        if (CFG.workExtra.some(x => n.includes(x)) && !cals.some(c => c.id === it.id))
          cals.push({ id: it.id, label: it.summaryOverride || it.summary, color: it.backgroundColor || '#5b7fa6', work: true, extra: true });
      });
    } catch (e) { /* sem lista de calendários do trabalho */ }
  }
  for (const c of cals) {
    const tries = c.extra ? [tokW] : c.work ? [tokW, tokP] : [tokP]; // trabalho: primeiro pela conta do trabalho (a pessoal só vê "ocupado")
    let done = false;
    for (const tok of tries) {
      if (!tok || done) continue;
      try {
        const u = 'https://www.googleapis.com/calendar/v3/calendars/' + encodeURIComponent(c.work && !c.extra && tok === tokW ? 'primary' : c.id) +
          '/events?singleEvents=true&orderBy=startTime&maxResults=100&timeMin=' + encodeURIComponent(new Date(from + 'T00:00').toISOString()) +
          '&timeMax=' + encodeURIComponent(new Date(to + 'T00:00').toISOString());
        const j = await gGet(u, tok);
        (j.items || []).forEach(e => {
          if (e.status === 'cancelled') return;
          if ((e.attendees || []).some(a => a.self && a.responseStatus === 'declined')) return;
          const allDay = !!(e.start && e.start.date);
          const sd = allDay ? e.start.date : ymd(new Date(e.start.dateTime));
          const ed = allDay ? ad(e.end.date, -1) : ymd(new Date(e.end.dateTime));
          for (let d = sd; d <= ed && d < to; d = ad(d, 1)) {
            if (d < from) continue;
            const tm = allDay || d !== sd ? '' : new Date(e.start.dateTime).toTimeString().slice(0, 5);
            const au = c.work ? CFG.accounts.trabalho.email : CFG.accounts.pessoal.email, wa = (u, sep) => u ? u + (u.includes('?') ? '&' : '?') + 'authuser=' + encodeURIComponent(au) : '';
            out.push({ kind: 'ev', day: d, tm, t: e.summary || '(sem título)', cal: c, link: wa(e.htmlLink), meet: wa(e.hangoutLink || '') });
          }
        });
        done = true;
      } catch (e) { /* tenta a próxima conta, se houver */ }
    }
    if (!done && tries.some(Boolean)) errs.push(c.label);
  }
  return { events: out, errs };
}
async function loadMail(acct, token) {
  const q = encodeURIComponent('is:unread in:inbox -category:promotions -category:social');
  const j = await gGet('https://gmail.googleapis.com/gmail/v1/users/me/messages?maxResults=10&q=' + q, token);
  const ms = j.messages || [];
  const full = await Promise.all(ms.map(m => gGet('https://gmail.googleapis.com/gmail/v1/users/me/messages/' + m.id + '?format=metadata&metadataHeaders=Subject&metadataHeaders=From', token)));
  const email = CFG.accounts[acct].email;
  return full.map(m => {
    const h = n => ((m.payload.headers || []).find(x => x.name === n) || {}).value || '';
    const from = h('From').replace(/<.*?>/, '').replace(/"/g, '').trim() || h('From');
    return { id: m.id, thread: m.threadId, subj: h('Subject') || '(sem assunto)', from, snip: m.snippet || '', date: new Date(+m.internalDate),
      link: 'https://mail.google.com/mail/u/' + email + '/#all/' + m.threadId };
  });
}
