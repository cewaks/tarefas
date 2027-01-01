// Testa o sync.js com um banco falso em memória e vários "aparelhos". Rodar: npm test
const test = require('node:test'), assert = require('node:assert'), fs = require('fs'), path = require('path'), vm = require('vm');
const code = fs.readFileSync(path.join(__dirname, '..', 'sync.js'), 'utf8');
const tick = () => new Promise(r => setTimeout(r, 5));
const copy = o => JSON.parse(JSON.stringify(o));
const task = o => ({ id: 't1', t: 'Tarefa', st: 'fazer', next: '', nt: '', subs: [], log: [], up: '2026-01-01', ...o });

function bank() {
  const db = { rows: new Map(), v: 0, beforeUpdate: null };
  db.put = (id, data, kind = 'task') => db.rows.set(id, { household: 'h', id, kind, data: copy(data), deleted: false, updated_at: 'v' + ++db.v });
  return db;
}

async function device(db, { confirm = () => true } = {}) {
  const dev = { offline: false, toasts: [], confirms: 0 }, els = {};
  const run = q => {
    if (q.table === 'members') return { data: q.one ? { user_id: 'u', slot: 'eu', household: 'h', name: 'A' } : [{ slot: 'eu', name: 'A' }] };
    if (dev.offline) return { error: { message: 'offline' } };
    if (q.op === 'insert') {
      if (q.v.some(r => db.rows.has(r.id))) return { error: { message: 'duplicate' } };
      q.v.forEach(r => db.rows.set(r.id, { deleted: false, ...copy(r), updated_at: 'v' + ++db.v })); return { data: null };
    }
    if (q.op === 'update' && db.beforeUpdate) { const f = db.beforeUpdate; db.beforeUpdate = null; f(); }
    let L = [...db.rows.values()].filter(r => q.f.every(([k, v]) => Array.isArray(v) ? v.includes(r[k]) : r[k] === v)).sort((a, b) => a.id < b.id ? -1 : 1);
    if (q.op === 'update') L.forEach(r => Object.assign(r, copy(q.v), { updated_at: 'v' + ++db.v }));
    else L = q.range ? L.slice(q.range[0], q.range[1] + 1) : L.slice(0, 1000);
    return { data: copy(L) };
  };
  const from = table => {
    const q = { table, op: 'select', f: [] };
    const p = { select: () => p, insert: v => (q.op = 'insert', q.v = v, p), update: v => (q.op = 'update', q.v = v, p), eq: (k, v) => (q.f.push([k, v]), p), in: (k, v) => (q.f.push([k, v]), p),
      order: () => p, range: (a, b) => (q.range = [a, b], p), maybeSingle: () => (q.one = 1, p), then: (a, b) => Promise.resolve().then(() => run(q)).then(a, b) };
    return p;
  };
  const el = () => ({ style: {}, remove() { delete els['#' + this.id]; }, appendChild() {} });
  els['#me'] = { ...el(), parentNode: { insertBefore: e => { els['#' + e.id] = e; } } };
  const store = {}, ch = { on: () => ch, subscribe: () => ch };
  const w = { S: { tasks: [], rot: [], notes: [], me: 'eu' }, WHO: { eu: 'Eu', ela: '' }, TAREFAS_CFG: { url: 'x', key: 'x' }, navigator: { onLine: true },
    localStorage: { getItem: k => store[k] ?? null, setItem: (k, v) => { store[k] = v; }, removeItem: k => { delete store[k]; } },
    document: { querySelector: s => els[s] || null, createElement: el, body: { appendChild: e => { els['#' + e.id] = e; } }, addEventListener() {} },
    supabase: { createClient: () => ({ from, channel: () => ch, removeChannel() {}, auth: { getSession: async () => ({ data: { session: { user: { id: 'u', email: '' } } } }), signOut: async () => {} } }) },
    addEventListener() {}, render() {}, save() {}, cl() {}, modal() {}, esc: x => x, toast: m => dev.toasts.push(m), confirm: m => { dev.confirms++; return confirm(m); },
    setTimeout: (f, ms) => { const t = setTimeout(f, ms); t.unref(); return t; }, clearTimeout, console };
  dev.ts = () => w.TS; w.window = w; vm.runInContext(code, vm.createContext(w)); await tick();
  return Object.assign(dev, { S: w.S, sync: () => w.SYNC.sync(), out: () => w.SYNC.out(), badge: () => els['#syb'] && els['#syb'].textContent });
}
async function pair(data, kind = 'task') { const db = bank(); db.put(data.id, data, kind); return { db, A: await device(db), B: await device(db) }; }

test('campos diferentes mudados em dois aparelhos ficam os dois', async () => {
  const { db, A, B } = await pair(task());
  A.S.tasks[0].next = 'ligar'; await A.sync(); B.S.tasks[0].nt = 'nota'; await B.sync(); await A.sync();
  for (const d of [db.rows.get('t1').data, A.S.tasks[0], B.S.tasks[0]]) { assert.equal(d.next, 'ligar'); assert.equal(d.nt, 'nota'); }
});
test('anotações mudadas nos dois lados se juntam', async () => {
  const { db, A, B } = await pair(task({ nt: 'base' }));
  A.S.tasks[0].nt = 'texto A'; await A.sync(); B.S.tasks[0].nt = 'texto B'; await B.sync();
  assert.equal(db.rows.get('t1').data.nt, 'texto A\ntexto B');
});
test('subtarefas e histórico se somam', async () => {
  const { db, A, B } = await pair(task({ subs: [{ t: 'um', d: 0 }, { t: 'dois', d: 0 }], log: [{ d: '1', m: 'x' }] }));
  A.S.tasks[0].subs[0].d = 1; A.S.tasks[0].log.push({ d: '2', m: 'a' }); await A.sync();
  B.S.tasks[0].subs[1].d = 1; B.S.tasks[0].subs.push({ t: 'três', d: 0 }); B.S.tasks[0].log.push({ d: '2', m: 'b' }); await B.sync();
  const d = db.rows.get('t1').data;
  assert.deepEqual(d.subs, [{ t: 'um', d: 1 }, { t: 'dois', d: 1 }, { t: 'três', d: 0 }]); assert.deepEqual(d.log.map(x => x.m), ['x', 'a', 'b']);
});
test('contagem da rotina: junta dias diferentes, fica com a maior e fecha o dia no total', async () => {
  const { db, A, B } = await pair({ id: 'r1', t: 'Água', n: 3, cnt: { d1: 1 }, log: [] }, 'rot');
  A.S.rot[0].cnt = { d1: 3 }; await A.sync(); B.S.rot[0].cnt = { d1: 2, d2: 1 }; await B.sync();
  assert.deepEqual(db.rows.get('r1').data.cnt, { d1: 3, d2: 1 }); assert.deepEqual(db.rows.get('r1').data.log, ['d1']);
});
test('envio que chegou sem a resposta voltar não conta em dobro', async () => {
  const { db, A } = await pair({ id: 'r1', t: 'Água', n: 5, cnt: { d1: 1 }, log: [{ d: '1', m: 'a' }] }, 'rot');
  db.put('r1', { ...copy(A.S.rot[0]), cnt: { d1: 2 }, log: [{ d: '1', m: 'a' }, { d: '1', m: 'b' }] }, 'rot');
  A.S.rot[0].cnt = { d1: 3 }; A.S.rot[0].log.push({ d: '1', m: 'b' }, { d: '1', m: 'c' }); await A.sync();
  assert.deepEqual(db.rows.get('r1').data.cnt, { d1: 3 }); assert.deepEqual(db.rows.get('r1').data.log.map(x => x.m), ['a', 'b', 'c']);
});
test('mudança feita no banco no meio do envio não é sobrescrita', async () => {
  const { db, A } = await pair(task());
  A.S.tasks[0].nt = 'meu'; db.beforeUpdate = () => db.put('t1', task({ next: 'de fora' })); await A.sync();
  assert.equal(db.rows.get('t1').data.nt, 'meu'); assert.equal(db.rows.get('t1').data.next, 'de fora');
});
test('sem conexão avisa, mostra o que falta e envia depois', async () => {
  const { db, A } = await pair(task());
  A.offline = true; A.S.tasks[0].nt = 'offline'; await A.sync();
  assert.match(A.toasts.at(-1), /Não consegui/); assert.equal(A.badge(), '⚠️ 1 por enviar');
  A.offline = false; await A.sync();
  assert.equal(A.toasts.at(-1), 'Sincronizado'); assert.equal(A.badge(), undefined); assert.equal(db.rows.get('t1').data.nt, 'offline');
});
test('sair com mudança não enviada pede confirmação', async () => {
  const db = bank(); db.put('t1', task()); const A = await device(db, { confirm: () => false });
  A.offline = true; A.S.tasks[0].nt = 'offline'; await A.out();
  assert.equal(A.confirms, 1); assert.equal(A.S.tasks[0].nt, 'offline');
});
test('exclusão: vai para o outro aparelho, mas não apaga uma mudança feita lá', async () => {
  const { db, A, B } = await pair(task());
  A.S.tasks.length = 0; await A.sync(); assert.equal(db.rows.get('t1').deleted, true);
  B.S.tasks[0].nt = 'ainda preciso'; await B.sync();
  assert.equal(db.rows.get('t1').deleted, false); assert.equal(db.rows.get('t1').data.nt, 'ainda preciso');
  B.S.tasks.length = 0; await B.sync(); await A.sync(); assert.equal(A.S.tasks.length, 0);
});
test('desfazer uma exclusão já enviada traz o item de volta', async () => {
  const { db, A } = await pair(task()); const t = A.S.tasks.pop(); await A.sync();
  A.S.tasks.push(t); await A.sync(); assert.equal(db.rows.get('t1').deleted, false);
});
test('formulário aberto continua ligado ao item depois de uma atualização', async () => {
  const { db, A } = await pair(task()); const open = A.S.tasks[0];
  db.put('t1', task({ next: 'novo' })); await A.sync(); assert.equal(A.S.tasks[0], open); assert.equal(open.next, 'novo');
});
test('mais de 1000 itens são todos lidos', async () => {
  const db = bank(); for (let i = 0; i < 1005; i++) db.put('x' + i, task({ id: 'x' + i }));
  const A = await device(db); await tick(); assert.equal(A.S.tasks.length, 1005);
});

test('guarda a hora de criação e de mudança que vem do banco, fora dos dados da tarefa', async () => {
  const db = bank(); db.put('t1', task()); db.rows.get('t1').created_at = 'c1';
  const d = await device(db);
  assert.deepEqual(copy(d.ts().t1), ['c1', db.rows.get('t1').updated_at]);
  assert.equal(d.S.tasks[0].created_at, undefined);
  d.S.tasks[0].nt = 'x'; await d.sync();
  assert.deepEqual(copy(d.ts().t1), ['c1', db.rows.get('t1').updated_at]);
  assert.equal(db.rows.get('t1').data.nt, 'x');
  db.rows.get('t1').deleted = true; await d.sync();
  assert.equal(d.ts().t1, undefined);
});
