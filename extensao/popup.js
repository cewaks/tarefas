const $ = s => document.querySelector(s);
let S = null, TASKS = [], DATA = { events: [], errs: [], mail: {}, mailErr: {} };

function toast(m) { const e = $('#tt'); e.textContent = m; e.className = 'on'; clearTimeout(toast.t); toast.t = setTimeout(() => e.className = '', 2500) }
const cap = z => z[0].toUpperCase() + z.slice(1);
const dayName = d => cap(new Date(d + 'T12:00').toLocaleDateString('pt-BR', { weekday: 'long', day: 'numeric', month: 'short' }));
const fm = d => d.slice(8) + '/' + d.slice(5, 7);

function visibleTasks() {
  const lim = ad(td(), 7);
  return TASKS.filter(t => t.st !== 'feito' && t.st !== 'ideia' && !t.lt && t.due && t.due <= lim && (!t.priv || t.c === (S && S.slot)));
}

function render() {
  const x = td(), tasks = visibleTasks();
  let h = '';
  if (!S) h += '<div class="warn">Entre no app Tarefas em ⚙️ Configurar para ver suas tarefas.</div>';
  if (DATA.needGoogle) h += '<div class="warn">Conecte suas contas Google em ⚙️ Configurar para ver calendários e e-mails.</div>';
  if (DATA.errs && DATA.errs.length) h += `<div class="warn">Não consegui ler: ${esc(DATA.errs.join(', '))}.</div>`;

  for (let i = 0; i <= 7; i++) {
    const d = ad(x, i);
    const tk = tasks.filter(t => i === 0 ? t.due <= x : t.due === d).map(t => ({ kind: 'tk', tm: t.tm || '', t: t.t, late: t.due < x, due: t.due, ref: t }));
    const ev = (DATA.events || []).filter(e => e.day === d);
    const items = ev.concat(tk).sort((a, b) => (a.tm || '00:00').localeCompare(b.tm || '00:00') || (a.kind === 'ev' ? -1 : 1));
    const title = i === 0 ? '🎯 Hoje · ' + fm(d) : i === 1 ? 'Amanhã · ' + fm(d) : dayName(d);
    if (i > 1 && !items.length) continue;
    h += `<h4${i === 0 ? ' class="hoje"' : ''}>${title}</h4>`;
    if (!items.length) { h += '<p class="mu">Nada marcado 🎉</p>'; continue }
    h += items.map(row).join('');
  }

  h += '<h3>✉️ E-mails não lidos</h3>';
  for (const a of Object.keys(CFG.accounts)) {
    const L = DATA.mail[a], err = DATA.mailErr[a];
    h += `<h4 class="acct">${CFG.accounts[a].label} <span class="mu">${L ? L.length : ''}</span></h4>`;
    if (err) { h += `<p class="mu">${esc(err)}</p>`; continue }
    if (!L) { h += '<p class="mu">—</p>'; continue }
    if (!L.length) { h += '<p class="mu">Nada não lido 🎉</p>'; continue }
    h += L.map(m => `<div class="row"><div class="bx" data-prev="${a}|${m.id}" title="Ver e-mail"><div class="t" dir="auto">${esc(m.subj)}</div><div class="s" dir="auto">${esc(m.from)} · ${esc(m.snip)}</div></div><button class="sm" data-read="${a}|${m.id}" title="Marcar como lido">✓</button></div>`).join('');
  }
  $('#app').innerHTML = h;
}

function row(it) {
  if (it.kind === 'ev') {
    const body = `<div class="t" dir="auto">${esc(it.t)}</div><div class="s">${esc(it.cal.label)}${it.meet ? ' · 🎥 Meet' : ''}</div>`;
    return `<div class="row ev" style="--c:${it.cal.color}"><div class="tm">${it.tm || 'dia'}</div><div class="bx"><a href="${esc(it.meet || it.link)}" target="_blank">${body}</a></div></div>`;
  }
  const t = it.ref, sub = [it.late ? 'Atrasada ' + fm(it.due) : '', t.st === 'aguardando' ? '⏳ ' + (t.wn || 'aguardando') : '', (t.subs || []).length ? (t.subs.filter(s => s.d).length + '/' + t.subs.length) : ''].filter(Boolean).join(' · ');
  return `<div class="row tk${it.late ? ' late' : ''}"><button class="ck" data-done="${t.id}" title="Concluir"></button><div class="tm">${it.tm || ''}</div><div class="bx" data-edit="${t.id}" title="Editar"><div class="t" dir="auto">${esc(t.t)}</div>${sub ? `<div class="s">${esc(sub)}</div>` : ''}</div>${t.due ? `<a class="sm cal" href="${esc(calLink(t))}" target="_blank" title="Adicionar ao Google Agenda (pessoal)">🗓</a>` : ''}</div>`;
}

async function refresh() {
  // Tarefas
  try { S = await sbSession(); if (S) TASKS = await loadTasks(S) } catch (e) { toast(e.message) }
  render();
  // Google
  const [tp, tw] = await Promise.all([gToken('pessoal', false), gToken('trabalho', false)]);
  DATA.needGoogle = !tp && !tw;
  try { const r = await loadEvents(tp, tw, td(), ad(td(), 8)); DATA.events = r.events; DATA.errs = r.errs } catch (e) { DATA.errs = ['calendários'] }
  for (const [a, tok] of [['pessoal', tp], ['trabalho', tw]]) {
    if (!tok) { DATA.mail[a] = null; DATA.mailErr[a] = 'Conta não conectada (⚙️ Configurar).'; continue }
    try { DATA.mail[a] = await loadMail(a, tok); DATA.mailErr[a] = '' }
    catch (e) { DATA.mail[a] = null; DATA.mailErr[a] = e.status === 403 ? 'Sem permissão para o Gmail. Em ⚙️, clique em Reconectar e marque a caixa do Gmail.' : 'Erro ao ler e-mails (' + (e.status || e.message) + ').' }
  }
  render();
  store.set('cache', { TASKS, DATA, at: Date.now() });
}

async function addQuick(st) {
  const v = $('#q').value.trim(); if (!v) return;
  if (!S) return toast('Entre no app Tarefas em ⚙️');
  const t = newTask(S, quick(v, st));
  try { await insertTask(S, t); TASKS.push(t); $('#q').value = ''; render(); toast(st === 'ideia' ? 'Guardada em Ideias' : 'Criada em A fazer') } catch (e) { toast(e.message) }
}

document.addEventListener('click', async e => {
  const d = e.target.closest('[data-done]');
  if (d) {
    const t = TASKS.find(x => x.id === d.dataset.done); if (!t || !S) return;
    try { await completeTask(S, t); t.st = 'feito'; render(); toast('Feito! 🎉' + (t.per ? ' A próxima foi criada.' : '')) } catch (err) { toast(err.message) }
    return;
  }
  const ed = e.target.closest('[data-edit]');
  if (ed) { openEditor(ed.dataset.edit); return }
  if (e.target.closest('#md') && !e.target.closest('.md')) { closeEditor(); return }
  const pv = e.target.closest('[data-prev]');
  if (pv) { openMail(...pv.dataset.prev.split('|')); return }
  const rd = e.target.closest('[data-read]');
  if (rd) { readMail(...rd.dataset.read.split('|')); return }
  const m = e.target.closest('[data-mail]');
  if (m) {
    if (!S) return toast('Entre no app Tarefas em ⚙️');
    const [a, id] = m.dataset.mail.split('|'), mail = (DATA.mail[a] || []).find(x => x.id === id); if (!mail) return;
    const t = newTask(S, { t: mail.subj.slice(0, 80), due: td(), nt: 'E-mail (' + CFG.accounts[a].label + ') de ' + mail.from + '\n' + mail.link });
    try { await insertTask(S, t); TASKS.push(t); closeEditor(); render(); toast('Tarefa criada para hoje') } catch (err) { toast(err.message) }
  }
});
const ST = [['fazer', 'A fazer'], ['aguardando', 'Aguardando'], ['ideia', 'Ideia (sem data)']];
function openEditor(id) {
  const t = TASKS.find(x => x.id === id); if (!t) return;
  const div = document.createElement('div'); div.id = 'md';
  div.innerHTML = `<div class="md"><h3>Editar tarefa</h3>
  <label>Título<input id="et" value="${esc(t.t)}" dir="auto"></label>
  <label>Etapa<select id="es">${ST.map(([k, l]) => `<option value="${k}"${k === t.st ? ' selected' : ''}>${l}</option>`).join('')}</select></label>
  <div class="r2"><label>Dia<input id="ed" type="date" value="${esc(t.due || '')}"></label><label>Hora<input id="eh" type="time" value="${esc(t.tm || '')}"></label></div>
  <div class="r3"><button class="sm" data-q="1">Amanhã</button><button class="sm" data-q="sun">Domingo</button><button class="sm" data-q="7">+1 semana</button></div>
  ${t.st === 'aguardando' || t.wn ? `<label>Aguardando quem?<input id="ew" value="${esc(t.wn || '')}"></label>` : ''}
  <label>Subtarefas (uma por linha)<textarea id="eb" dir="auto">${esc((t.subs || []).map(x => x.t).join('\n'))}</textarea></label>
  <label>Anotações<textarea id="en" dir="auto" rows="5">${esc(t.nt || '')}</textarea></label>
  ${t.due ? `<a class="b g" style="text-align:center" href="${esc(calLink(t))}" target="_blank">🗓 Adicionar ao Google Agenda (pessoal)</a>` : ''}
  <div class="r2"><button class="b" id="esv">Salvar</button><button class="b g" id="ecl">Cancelar</button></div></div>`;
  document.body.appendChild(div);
  div.querySelectorAll('[data-q]').forEach(b => b.onclick = () => { const q = b.dataset.q, x = td(); $('#ed').value = q === 'sun' ? ad(x, (7 - new Date().getDay()) % 7 || 7) : ad(x, +q) });
  $('#ecl').onclick = closeEditor;
  $('#esv').onclick = async () => {
    const title = $('#et').value.trim(); if (!title) return toast('Dê um título');
    const st = $('#es').value, old = t.subs || [];
    const n = Object.assign({}, t, { t: title, st, due: st === 'ideia' ? '' : $('#ed').value, tm: st === 'ideia' || !$('#ed').value ? '' : $('#eh').value, nt: $('#en').value,
      subs: $('#eb').value.split('\n').map(x => x.trim()).filter(Boolean).map(x => ({ t: x, d: (old.find(q => q.t === x) || {}).d || 0 })) });
    if ($('#ew')) n.wn = $('#ew').value;
    try { const d = await updateTask(S, n); Object.assign(t, d); closeEditor(); render(); toast('Salvo') } catch (err) { toast(err.message) }
  };
  $('#et').focus();
}
async function openMail(a, id) {
  const mail = (DATA.mail[a] || []).find(x => x.id === id); if (!mail) return;
  const div = document.createElement('div'); div.id = 'md';
  div.innerHTML = `<div class="md"><div class="s mu">${esc(CFG.accounts[a].label)} · ${esc(new Date(mail.date).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' }))}</div>
  <h3 dir="auto">${esc(mail.subj)}</h3><div class="mu" dir="auto">${esc(mail.from)}</div>
  <div class="mb" id="mbody" dir="auto">Carregando…</div>
  <div class="r3"><a class="b g" href="${esc(mail.link)}" target="_blank" style="text-align:center">Abrir no Gmail</a><button class="b g" data-mail="${a}|${id}">＋ Tarefa</button><button class="b" data-read="${a}|${id}">✓ Lido</button></div></div>`;
  document.body.appendChild(div);
  try { const tok = await gToken(a, false); const txt = await mailBody(id, tok); const el = $('#mbody'); if (el) el.textContent = txt || '(sem texto)' }
  catch (err) { const el = $('#mbody'); if (el) el.textContent = 'Não consegui carregar o texto. Use "Abrir no Gmail".' }
}
async function readMail(a, id) {
  try {
    const tok = await gToken(a, false); await markRead(id, tok);
    DATA.mail[a] = (DATA.mail[a] || []).filter(x => x.id !== id); closeEditor(); render(); toast('Marcado como lido');
    store.set('cache', { TASKS, DATA, at: Date.now() });
  } catch (err) { toast(err.status === 403 ? 'Falta permissão: em ⚙️, clique em Reconectar nesta conta.' : 'Não consegui marcar: ' + err.message) }
}
function closeEditor() { const d = $('#md'); if (d) d.remove() }
document.addEventListener('keydown', e => { if (e.key === 'Escape') closeEditor() });
$('#bi').onclick = () => addQuick('ideia');
$('#bf').onclick = () => addQuick('fazer');
$('#q').addEventListener('keydown', e => { if (e.key === 'Enter') addQuick('fazer') });
$('#op').onclick = () => chrome.runtime.openOptionsPage();
$('#rf').onclick = () => { toast('Atualizando…'); refresh() };

(async () => {
  const c = await store.get('cache');
  if (c) { TASKS = c.TASKS || []; DATA = c.DATA || DATA; S = await store.get('sb'); render() }
  refresh();
})();
