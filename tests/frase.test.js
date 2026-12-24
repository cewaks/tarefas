// Testa a leitura das frases do campo rápido. "Hoje" é quinta, 24/12/2026.
const test = require('node:test'), assert = require('node:assert'), fs = require('fs'), path = require('path'), vm = require('vm');
const html = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
const cut = (a, b) => html.slice(html.indexOf(a), html.indexOf(b, html.indexOf(a)));
class Hoje extends Date { constructor(...a) { a.length ? super(...a) : super(2026, 11, 24, 10); } }
const ctx = vm.createContext({ Date: Hoje, document: {} });
vm.runInContext(cut('const $=', 'const WHO=') + cut('function addm(', 'function wake(') + cut('function sm(', 'const addR='), ctx);
const tudo = [0, 1, 2, 3, 4, 5, 6];
const f = x => JSON.parse(JSON.stringify(ctx.frase(x)));

for (const [x, t, due, per, dm] of [
  ['pagar luz todo dia 10', 'Pagar luz', '2027-01-10', 1, 10],
  ['pagar luz todo dia 10 às 9h', 'Pagar luz', '2027-01-10', 1, 10],
  ['pagar aluguel todo mês dia 5', 'Pagar aluguel', '2027-01-05', 1, 5],
  ['condomínio todo dia 24', 'Condomínio', '2026-12-24', 1, 24],
  ['trocar filtro a cada 6 meses', 'Trocar filtro', '2026-12-24', 6, 0],
  ['aniversário da Ana todo ano 12/03', 'Aniversário da Ana', '2027-03-12', 12, 0],
  ['aniversário da Ana todo dia 12/03', 'Aniversário da Ana', '2027-03-12', 12, 0],
]) test('tarefa que volta: ' + x, () => { const p = f(x); assert.deepEqual([p.t, p.due, p.per, p.dm, !!p.rot], [t, due, per, dm, false]); });

for (const [x, t, d, tms, pd] of [
  ['lavar roupa toda segunda e quinta', 'Lavar roupa', [1, 4], [], ''],
  ['academia toda seg, qua e sex 7h', 'Academia', [1, 3, 5], ['07:00'], ''],
  ['tirar o lixo todas as terças', 'Tirar o lixo', [2], [], ''],
  ['tomar remédio todo dia 8h', 'Tomar remédio', tudo, ['08:00'], ''],
  ['tomar remédio todos os dias às 20:30', 'Tomar remédio', tudo, ['20:30'], ''],
  ['ler toda noite', 'Ler', tudo, [], 'n'],
  ['alongar todo dia de manhã', 'Alongar', tudo, [], 'm'],
  ['levar as crianças de segunda a sexta 7h', 'Levar as crianças', [1, 2, 3, 4, 5], ['07:00'], ''],
  ['regar plantas todo sábado', 'Regar plantas', [6], [], ''],
]) test('rotina: ' + x, () => { const p = f(x); assert.deepEqual([p.rot, p.t, p.d, p.tms, p.pd], [1, t, d, tms, pd]); });

for (const [x, t, due] of [
  ['dentista amanhã 15h', 'Dentista', '2026-12-25'], ['reunião segunda', 'Reunião', '2026-12-28'],
  ['arrumar todo o armário', 'Arrumar todo o armário', ''], ['comprar presente para toda a família', 'Comprar presente para toda a família', ''],
]) test('sem repetição: ' + x, () => { const p = f(x); assert.deepEqual([p.t, p.due, p.per, p.rot], [t, due, undefined, undefined]); });

test('próxima data mantém o dia fixo, mesmo pago antes ou depois', () => {
  assert.equal(ctx.nxd({ due: '2027-01-10', per: 1, dm: 10 }), '2027-02-10');
  assert.equal(ctx.nxd({ due: '2026-11-10', per: 1, dm: 10 }), '2027-01-10');
  assert.equal(ctx.nxd({ due: '2027-01-31', per: 1, dm: 31 }), '2027-02-28');
  assert.equal(ctx.nxd({ due: '2027-02-28', per: 1, dm: 31 }), '2027-03-31');
  assert.equal(ctx.nxd({ due: '2027-03-12', per: 12, dm: 0 }), '2028-03-12');
  assert.equal(ctx.nxd({ due: '2027-02-02', d0: '2027-01-30', per: 1, dm: 30 }), '2027-02-28');
  assert.equal(ctx.nxd({ due: '2027-04-01', d0: '2027-03-12', per: 12 }), '2028-03-12');
  assert.equal(ctx.nxd({ due: '2026-10-01', per: 6, dm: 0 }), '2027-06-24');
});
