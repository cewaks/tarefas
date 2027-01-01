const test = require('node:test'), assert = require('node:assert');
const mod = import('../supabase/functions/tarefas-mcp/tempos.mjs'), TZ = 'Asia/Jerusalem';
const f = async r => (await mod).fmtTempos(r, TZ);
test('usa as horas do banco, no fuso pedido', async () => assert.equal(
  await f({ created_at: '2027-01-01T22:30:00Z', updated_at: '2027-01-02T06:05:00Z', data: { log: [] } }), '\n    criada: 2027-01-02 00:30 · atualizada: 2027-01-02 08:05'));
test('antiga com registro de criação: só o dia', async () => assert.equal(
  await f({ created_at: null, updated_at: '2027-01-02T06:05:00Z', data: { log: [{ d: '2026-11-03', m: 'Criada pelo Claude' }] } }), '\n    criada: 2026-11-03 · atualizada: 2027-01-02 08:05'));
test('antiga sem registro de criação: dia ou antes', async () => {
  assert.match(await f({ data: { up: '2026-12-01', log: [{ d: '2026-11-03', m: 'Concluída' }] } }), /criada: 2026-11-03 ou antes$/);
  assert.match(await f({ data: { up: '2026-12-01' } }), /criada: 2026-12-01 ou antes$/);
  assert.equal(await f({ data: {} }), '');
});
