// Testa as ferramentas de lembrete do servidor MCP com um banco falso em memória. Rodar: npm test
const test = require('node:test'), assert = require('node:assert'), path = require('path'), { pathToFileURL } = require('url');
const mod = import(pathToFileURL(path.join(__dirname, '..', 'supabase/functions/tarefas-mcp/lembretes.mjs')));
const ctx = { user: 'u1', hh: 'h', slot: 'eu', names: {} };

function bank(...L) {
  let v = 0;
  const db = { rows: L.map(r => ({ household: 'h', kind: 'note', owner: 'u1', priv: false, deleted: false, updated_at: 'v' + ++v, ...r })), beforeUpdate: null };
  db.from = () => {
    const f = []; let op = 'select', val;
    const run = () => {
      if (op === 'insert') { db.rows.push({ deleted: false, updated_at: 'v' + ++v, ...structuredClone(val) }); return { data: null, error: null }; }
      if (op === 'update' && db.beforeUpdate) { db.beforeUpdate(); db.beforeUpdate = null; }
      const m = db.rows.filter(r => f.every(([k, x]) => r[k] === x));
      if (op === 'update') m.forEach(r => Object.assign(r, structuredClone(val)));
      return { data: structuredClone(m), error: null };
    };
    const p = { select: () => p, insert: x => (op = 'insert', val = x, p), update: x => (op = 'update', val = x, p), eq: (k, x) => (f.push([k, x]), p), then: (a, b) => Promise.resolve().then(run).then(a, b) };
    return p;
  };
  return db;
}
const note = (id, o = {}, row = {}) => ({ id, data: { id, t: '', x: '', pin: false, priv: false, c: 'eu', up: '2026-01-01', ...o }, ...row });
const call = async (db, name, a = {}) => (await mod).callNote(db, ctx, () => 'novo1', name, a);

test('lista fixados primeiro e não mostra tarefa, excluído, outra casa nem privado de outra pessoa', async () => {
  const db = bank(note('a', { t: 'Seguro', up: '2026-02-01' }), note('b', { t: 'Wi-Fi', x: 'senha 123', pin: true }), note('c', { t: 'Apagado' }, { deleted: true }),
    note('d', { t: 'Dela' }, { priv: true, owner: 'u2' }), note('e', { t: 'Tarefa' }, { kind: 'task' }), note('f', { t: 'Vizinho' }, { household: 'z' }));
  const r = await call(db, 'listar_lembretes');
  assert.match(r, /^2 lembrete/);
  assert.ok(r.indexOf('[b]') < r.indexOf('[a]'));
  assert.match(await call(db, 'listar_lembretes', { busca: 'SENHA' }), /^1 lembrete[^]*\[b\] Wi-Fi · fixado\n {4}senha 123/);
  assert.match(await call(db, 'listar_lembretes', { busca: 'xyz' }), /Nenhum/);
  for (const id of ['c', 'd', 'e', 'f']) for (const n of ['editar_lembrete', 'excluir_lembrete', 'listar_lembretes'])
    await assert.rejects(call(db, n, { id, titulo: 'x' }), /não encontrado/);
});

test('texto longo vem cortado na lista e inteiro pelo id', async () => {
  const x = 'a'.repeat(700) + 'FIM', db = bank(note('a', { x }));
  const r = await call(db, 'listar_lembretes');
  assert.ok(!r.includes('FIM')); assert.match(r, /cortado/);
  assert.ok((await call(db, 'listar_lembretes', { id: 'a' })).includes('FIM'));
});

test('cria no mesmo formato do app', async () => {
  const db = bank();
  await call(db, 'adicionar_lembrete', { titulo: ' Wi-Fi ', texto: 'casa\n123\n' });
  const { up, ...d } = db.rows[0].data;
  assert.deepEqual(d, { id: 'novo1', t: 'Wi-Fi', x: 'casa\n123', pin: false, priv: false, c: 'eu' });
  assert.ok(!isNaN(Date.parse(up)));
  assert.equal(db.rows[0].kind, 'note'); assert.equal(db.rows[0].owner, 'u1');
  await assert.rejects(call(db, 'adicionar_lembrete', { texto: '  ' }), /Informe/);
});

test('edita só o que foi pedido, acrescenta no fim e não deixa vazio', async () => {
  const db = bank(note('a', { t: 'T', x: 'um' }));
  await call(db, 'editar_lembrete', { id: 'a', acrescentar: 'dois' });
  await call(db, 'editar_lembrete', { id: 'a', fixar: true });
  const d = db.rows[0].data;
  assert.equal(d.t, 'T'); assert.equal(d.x, 'um\ndois'); assert.equal(d.pin, true); assert.notEqual(d.up, '2026-01-01');
  assert.match(await call(db, 'editar_lembrete', { id: 'a' }), /Nada/);
  await assert.rejects(call(db, 'editar_lembrete', { id: 'a', titulo: '', texto: '' }), /vazio/);
  await assert.rejects(call(db, 'editar_lembrete', { id: 'a', fixar: 'não' }), /true ou false/);
});

test('não passa por cima de uma mudança feita no celular no mesmo instante', async () => {
  const db = bank(note('a', { x: 'um' }));
  db.beforeUpdate = () => { db.rows[0].data.x = 'do celular'; db.rows[0].updated_at = 'outra'; };
  await assert.rejects(call(db, 'editar_lembrete', { id: 'a', texto: 'do Claude' }), /mudou no app/);
  assert.equal(db.rows[0].data.x, 'do celular');
});

test('excluir marca como excluído, sem apagar a linha', async () => {
  const db = bank(note('a', { t: 'T' }));
  await call(db, 'excluir_lembrete', { id: 'a' });
  assert.equal(db.rows[0].deleted, true); assert.equal(db.rows[0].data.t, 'T');
  assert.match(await call(db, 'listar_lembretes'), /Nenhum/);
});

test('nome de outra ferramenta devolve null', async () => assert.equal(await call(bank(), 'listar_tarefas'), null));
