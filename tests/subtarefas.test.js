// Testa as ferramentas de subtarefa do servidor MCP com um banco falso em memória. Rodar: npm test
const test = require('node:test'), assert = require('node:assert'), path = require('path'), { pathToFileURL } = require('url');
const mod = import(pathToFileURL(path.join(__dirname, '..', 'supabase/functions/tarefas-mcp/subtarefas.mjs')));
let db;

function bank(...L) {
  let v = 0;
  const b = { beforeUpdate: null };
  b.items = L.map(r => ({ household: 'h', kind: 'task', owner: 'u1', priv: false, deleted: false, updated_at: 'v' + ++v, ...r }));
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
const task = (id, subs, row = {}) => ({ id, data: { id, t: 'Viagem', st: 'fazer', who: 'eu', nt: '', due: '', subs, log: [], up: '2026-01-01' }, ...row });
const S = () => [{ t: 'Comprar passagem', d: 0 }, { t: 'Reservar hotel', d: 1 }, { t: 'Fazer mala', d: 0 }];

const ctx = { user: 'u1', hh: 'h', slot: 'eu', names: {} };
const lg = (t, m) => { t.log.push({ d: 'hoje', m }); t.up = 'hoje'; };
const call = async (name, a) => (await mod).callSub(db, ctx, lg, name, a);
const subs = () => db.items[0].data.subs;

test('mostra cada subtarefa e limpa o texto das novas', async () => {
  const { fmtSubs, newSubs } = await mod;
  assert.equal(fmtSubs(S()), '\n    ☐ Comprar passagem\n    ☑ Reservar hotel\n    ☐ Fazer mala');
  assert.equal(fmtSubs(undefined), '');
  assert.deepEqual(newSubs([' Seguro\nviagem ']), [{ t: 'Seguro viagem', d: 0 }]);
  assert.throws(() => newSubs(['ok', ' ']), /vazio/);
});

test('marca e desmarca várias, sem mexer no resto da tarefa', async () => {
  db = bank(task('a', S()));
  assert.match(await call('marcar_subtarefas', { id: 'a', subtarefas: ['fazer  MALA', 'Comprar passagem'] }), /subtarefas 3\/3/);
  assert.deepEqual(subs().map(s => s.d), [1, 1, 1]);
  assert.equal(db.items[0].data.st, 'fazer'); assert.equal(db.items[0].data.log.length, 1);
  await call('marcar_subtarefas', { id: 'a', subtarefas: ['Reservar hotel'], feita: false });
  assert.deepEqual(subs().map(s => s.d), [1, 0, 1]);
  assert.match(await call('marcar_subtarefas', { id: 'a', subtarefas: ['Fazer mala'] }), /Nada para alterar/);
});

test('com textos repetidos, marca a que ainda falta', async () => {
  db = bank(task('a', [{ t: 'Ligar', d: 1 }, { t: 'Ligar', d: 0 }]));
  await call('marcar_subtarefas', { id: 'a', subtarefas: ['Ligar'] });
  assert.deepEqual(subs().map(s => s.d), [1, 1]);
});

test('muda o texto e a posição, mantendo se está feita', async () => {
  db = bank(task('a', S()));
  await call('editar_subtarefa', { id: 'a', subtarefa: 'Reservar hotel', novo_texto: ' Reservar\npousada ', posicao: 1 });
  assert.deepEqual(subs(), [{ t: 'Reservar pousada', d: 1 }, { t: 'Comprar passagem', d: 0 }, { t: 'Fazer mala', d: 0 }]);
  await call('editar_subtarefa', { id: 'a', subtarefa: 'Reservar pousada', posicao: 3 });
  assert.equal(subs()[2].t, 'Reservar pousada');
  await assert.rejects(call('editar_subtarefa', { id: 'a', subtarefa: 'Fazer mala', novo_texto: 'comprar passagem' }), /Já existe/);
  await assert.rejects(call('editar_subtarefa', { id: 'a', subtarefa: 'Fazer mala', novo_texto: ' ' }), /vazio/);
  await assert.rejects(call('editar_subtarefa', { id: 'a', subtarefa: 'Fazer mala', posicao: 4 }), /1 a 3/);
  await assert.rejects(call('editar_subtarefa', { id: 'a', subtarefa: 'Fazer mala' }), /Informe/);
});

test('exclui; se uma não existe, não exclui nenhuma', async () => {
  db = bank(task('a', S()));
  await assert.rejects(call('excluir_subtarefas', { id: 'a', subtarefas: ['Fazer mala', 'Xyz'] }), /"Xyz" não encontrada[^]*Fazer mala/);
  assert.equal(subs().length, 3);
  await call('excluir_subtarefas', { id: 'a', subtarefas: ['Fazer mala'] });
  assert.deepEqual(subs().map(s => s.t), ['Comprar passagem', 'Reservar hotel']);
});

test('não alcança tarefa excluída, de outra casa, privada de outra pessoa nem lembrete', async () => {
  for (const row of [{ deleted: true }, { household: 'z' }, { priv: true, owner: 'u2' }, { kind: 'note' }]) {
    db = bank(task('a', S(), row));
    await assert.rejects(call('marcar_subtarefas', { id: 'a', subtarefas: ['Fazer mala'] }), /não encontrada/);
  }
});

test('não passa por cima de uma mudança feita no celular no mesmo instante', async () => {
  db = bank(task('a', S()));
  db.beforeUpdate = () => { subs()[0].d = 1; db.items[0].updated_at = 'outra'; };
  await assert.rejects(call('excluir_subtarefas', { id: 'a', subtarefas: ['Fazer mala'] }), /mudou no app/);
  assert.deepEqual(subs().map(s => s.d), [1, 1, 0]);
});

test('nome de outra ferramenta devolve null', async () => assert.equal(await call('listar_tarefas', {}), null));
