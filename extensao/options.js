const $ = s => document.querySelector(s);
function toast(m) { const e = $('#tt'); e.textContent = m; e.className = 'on'; clearTimeout(toast.t); toast.t = setTimeout(() => e.className = '', 3500) }

async function show() {
  const s = await store.get('sb');
  $('#sbst').innerHTML = s ? `<p><span class="ok">✓ Conectado</span> como ${esc(s.name || s.email)} (${esc(s.email)})</p>` : '<p class="no">Não conectado</p>';
  $('#sbf').style.display = s ? 'none' : '';
  $('#sbo').style.display = s ? '' : 'none';
  $('#ru').textContent = redirectUri();
  $('#cid').value = (await store.get('clientId')) || '';
  const g = (await store.get('g')) || {};
  $('#gst').innerHTML = Object.entries(CFG.accounts).map(([k, a]) =>
    `<div class="row"><div class="bx"><div class="t">${a.label}</div><div class="s">${a.email}</div></div>${g[k] && g[k].ok ? (g[k].mail === false || g[k].cal === false || g[k].mod === false ? `<span class="no">falta ${[g[k].cal === false ? 'Calendário' : '', g[k].mail === false ? 'Gmail' : g[k].mod === false ? 'permissão de marcar lido (reconecte)' : ''].filter(Boolean).join(' e ')}</span>` : '<span class="ok">✓</span>') : ''}<button class="sm" data-g="${k}">${g[k] && g[k].ok ? 'Reconectar' : 'Conectar'}</button></div>`).join('');
}

$('#sbl').onclick = async () => {
  try { await sbLogin($('#se').value.trim(), $('#sp').value); toast('Conectado ao app Tarefas'); show() } catch (e) { toast(e.message) }
};
$('#sbo').onclick = async () => { await store.set('sb', null); await store.set('cache', null); show() };
$('#cids').onclick = async () => { await store.set('clientId', $('#cid').value.trim()); toast('ID salvo'); show() };
document.addEventListener('click', async e => {
  const b = e.target.closest('[data-g]'); if (!b) return;
  const k = b.dataset.g;
  if (!(await store.get('clientId'))) return toast('Cole e salve o ID do cliente primeiro');
  const g = (await store.get('g')) || {}; delete g[k]; await store.set('g', g);
  try { await gToken(k, true); toast(CFG.accounts[k].label + ' conectada'); await store.set('cache', null) }
  catch (err) { toast('Não conectou: ' + err.message) }
  show(); showCals();
});
  async function showCals() {
  const [tp, tw] = await Promise.all([gToken('pessoal', false), gToken('trabalho', false)]);
  const all = await calendarListAll(tp, tw);
  if (!all.length) return;
  const sel = (await store.get('calSel')) || {};
  $('#cals').innerHTML = all.map(c => `<label class="row" style="color:var(--tx);align-items:center"><input type="checkbox" data-cal="${esc(c.id)}" style="width:auto" ${(sel[c.id] !== undefined ? sel[c.id] : calDefault(c)) ? 'checked' : ''}><span style="width:12px;height:12px;border-radius:3px;background:${esc(c.color)};flex:none"></span><span class="bx"><span class="t">${esc(c.label)}</span><span class="s"> · ${c.acct === 'trabalho' ? 'Trabalho' : 'Pessoal'}</span></span></label>`).join('');
}
document.addEventListener('change', async e => {
  const cb = e.target.closest('[data-cal]'); if (!cb) return;
  const sel = (await store.get('calSel')) || {}; sel[cb.dataset.cal] = cb.checked; await store.set('calSel', sel); await store.set('cache', null);
  toast(cb.checked ? 'Calendário incluído' : 'Calendário escondido');
});
show();
showCals();
