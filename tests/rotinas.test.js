// Testa as ferramentas de rotina do servidor MCP com um banco falso em memória. Rodar: npm test
const test = require('node:test'), assert = require('node:assert'), path = require('path'), { pathToFileURL } = require('url');
const mod = import(pathToFileURL(path.join(__dirname, '..', 'supabase/functions/tarefas-mcp/rotinas.mjs')));
let db;

function bank(...L) {
  let v = 0;
  const b = { beforeUpdate: null };
  b.items = L.map(r => ({ household: 'h', kind: 'rot', owner: 'u1', priv: false, deleted: false, updated_at: 'v' + ++v, ...r }));
  b.from = tb => {
    const f = []; let op = 'select', val, single = false;
    const run = () => {
      if (op === 'insert') { b[tb].push({ deleted: false, updated_at: 'v' + ++v, ...structuredClone(val) }); return { data: null, error: null }; }
      if (op === 'update' && b.beforeUpdate) { b.beforeUpdate(); b.beforeUpdate = null; }
      const m = b[tb].filter(r => f.every(([k, x]) => r[k] === x));
      if (op === 'update') m.forEach(r => Object.assign(r, structuredClone(val)));
      return { data: single ? structuredClone(m[0] || null) : structuredClone(m), error: null };
    };
    const p = { select: () => p, insert: x => (op = 'insert', val = x, p), update: x => (op = 'update', val = x, p), eq: (k, x) => (f.push([k, x]), p), maybeSingle: () => (single = true, p), then: (a, c) => Promise.resolve().then(run).then(a, c) };
    return p;
  };
  return b;
}
const H = '2026-12-31'; // quinta
const rot = (id, o = {}, row = {}) => ({ id, data: { id, t: id, k: 'w', d: [0, 1, 2, 3, 4, 5, 6], m: 1, log: [], c: 'eu', pd: '', n: 1, ...o }, ...row });
const ctx = { user: 'u1', hh: 'h', slot: 'eu', names: {} };
const call = async (name, a = {}) => (await mod).callRot(db, ctx, H, name, a);
const dt = i => db.items[i].data;

test('lista só as do dia, por período e horário, com feita ou não', async () => {
  db = bank(rot('noite', { tms: ['22:00'] }), rot('livre'), rot('remedio', { pd: 'm', tms: ['08:10'], log: [H] }), rot('sexta', { d: [5] }), rot('fim', { k: 'm', d: [], m: 31 }));
  assert.equal(await call('listar_rotinas'), `Rotinas de hoje, qui ${H}: 1 de 4 feitas
☑ [remedio] remedio · manhã · 08:10 · todo dia
☐ [noite] noite · noite · 22:00 · todo dia
☐ [fim] fim · dia 31 do mês
☐ [livre] livre · todo dia`);
  assert.match(await call('listar_rotinas', { todas: true }), /Outros dias:\n\[sexta\] sexta · sex$/);
  assert.match(await call('listar_rotinas', { dia: '2026-12-30' }), /qua 2026-12-30: 0 de 3/);
});

test('dia 31 cai no último dia dos meses curtos', async () => {
  const { cai } = await mod;
  assert.equal(cai({ k: 'm', m: 31 }, '2027-02-28'), true);
  assert.equal(cai({ k: 'm', m: 31 }, '2026-12-30'), false);
});

test('marca e desmarca, sem perder os outros dias', async () => {
  db = bank(rot('a', { log: ['2026-12-30'] }), rot('b'));
  assert.match(await call('marcar_rotinas', { ids: ['a', 'b'] }), /☑ \[a\][^]*☑ \[b\]/);
  assert.deepEqual([dt(0).log, dt(1).log], [['2026-12-30', H], [H]]);
  await call('marcar_rotinas', { ids: ['a'] });
  assert.equal(dt(0).log.length, 2);
  await call('marcar_rotinas', { ids: ['a'], feita: false });
  assert.deepEqual(dt(0).log, ['2026-12-30']);
  await call('marcar_rotinas', { ids: ['b'], dia: '2026-12-29' });
  assert.deepEqual(dt(1).log, ['2026-12-29', H]);
});

test('várias vezes por dia: só fica feita quando completa', async () => {
  db = bank(rot('agua', { n: 3, cnt: { '2026-12-01': 2, '2026-12-30': 1 } }));
  assert.match(await call('marcar_rotinas', { ids: ['agua'], vezes: 2 }), /☐ .*2\/3 vezes/);
  assert.deepEqual(dt(0).cnt, { '2026-12-30': 1, [H]: 2 }); assert.deepEqual(dt(0).log, []);
  assert.match(await call('marcar_rotinas', { ids: ['agua'] }), /☑ .*3\/3 vezes/);
  assert.deepEqual(dt(0).log, [H]);
  await call('marcar_rotinas', { ids: ['agua'], feita: false });
  assert.deepEqual([dt(0).log, dt(0).cnt[H]], [[], 0]);
  await assert.rejects(call('marcar_rotinas', { ids: ['agua'], vezes: 4 }), /0 a 3/);
});

test('se uma não serve, não marca nenhuma', async () => {
  db = bank(rot('a'), rot('sexta', { d: [5] }));
  await assert.rejects(call('marcar_rotinas', { ids: ['a', 'x'] }), /x não encontrada/);
  await assert.rejects(call('marcar_rotinas', { ids: ['a', 'sexta'] }), /não cai em/);
  for (const dia of ['2027-01-01', '2026-12-24', '2026-02-31', 'ontem']) await assert.rejects(call('marcar_rotinas', { ids: ['a'], dia }), /dia vai de|formato/);
  assert.deepEqual(dt(0).log, []);
});

test('não alcança rotina excluída, de outra casa, privada de outra pessoa nem tarefa', async () => {
  for (const row of [{ deleted: true }, { household: 'z' }, { priv: true, owner: 'u2' }, { kind: 'task' }]) {
    db = bank(rot('a', {}, row));
    assert.match(await call('listar_rotinas'), /nenhuma/);
    await assert.rejects(call('marcar_rotinas', { ids: ['a'] }), /não encontrada/);
  }
});

test('não passa por cima do que foi marcado no celular no mesmo instante', async () => {
  db = bank(rot('a'), rot('b'));
  db.beforeUpdate = () => { dt(0).log.push('2026-12-30'); db.items[0].updated_at = 'outra'; };
  await assert.rejects(call('marcar_rotinas', { ids: ['a', 'b'] }), /"a": mudou no app[^]*☑ \[b\]/);
  assert.deepEqual(dt(0).log, ['2026-12-30']);
});

test('muda os horários sem mexer no que já foi feito', async () => {
  db = bank(rot('a', { pd: 'm', tms: ['08:10'], log: [H] }), rot('b', { tms: ['08:00'] }));
  assert.match(await call('editar_rotina', { id: 'a', horarios: ['09:55'] }), /☑ \[a\] a · manhã · 09:55 · todo dia$/);
  assert.deepEqual([dt(0).tms, dt(0).pd, dt(0).log], [['09:55'], 'm', [H]]);
  await call('editar_rotina', { id: 'a', horarios: ['21:00', '18:30', '21:00'] });
  assert.deepEqual([dt(0).tms, dt(0).pd], [['18:30', '21:00'], 'n']);
  await call('editar_rotina', { id: 'a', horarios: [], periodo: 'tarde' });
  assert.deepEqual([dt(0).tms, dt(0).pd], [[], 't']);
  await call('editar_rotina', { id: 'b', horarios: ['13:00'] });
  assert.equal(dt(1).pd, '');
});

test('não muda com horário errado, rotina de outra pessoa nem por cima do celular', async () => {
  db = bank(rot('a', { tms: ['08:10'] }), rot('p', {}, { priv: true, owner: 'u2' }));
  for (const horarios of [['9:55'], ['24:00'], '09:55']) await assert.rejects(call('editar_rotina', { id: 'a', horarios }), /HH:MM/);
  await assert.rejects(call('editar_rotina', { id: 'a' }), /Informe/);
  await assert.rejects(call('editar_rotina', { id: 'p', horarios: ['09:55'] }), /não encontrada/);
  db.beforeUpdate = () => { db.items[0].updated_at = 'outra'; };
  await assert.rejects(call('editar_rotina', { id: 'a', horarios: ['09:55'] }), /mudou no app/);
  assert.deepEqual(dt(0).tms, ['08:10']);
});

test('nome de outra ferramenta devolve null', async () => assert.equal(await call('listar_tarefas'), null));
