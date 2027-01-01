// Quando a tarefa foi criada e mudada. As horas vêm das colunas created_at e updated_at do banco.
// Tarefas de antes de jan/2027 não têm created_at: vale o dia do registro "Criada" do histórico ou, sem ele,
// o dia mais antigo que o histórico mostra (a tarefa foi criada nesse dia ou antes). As contas são as mesmas do index.html (tmp).
// Em .mjs, sem nada do Deno, para o npm test conseguir rodar.
export function fmtTempos(row, tz) {
  const dh = (x) => {
    const p = {};
    new Intl.DateTimeFormat("en-GB", { timeZone: tz, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
      .formatToParts(new Date(x)).forEach((q) => { p[q.type] = q.value; });
    return `${p.year}-${p.month}-${p.day} ${p.hour}:${p.minute}`;
  };
  const t = row.data || {}, l = (t.log || [])[0], d = (l && l.d) || t.up;
  const c = row.created_at ? dh(row.created_at) : !d ? "" : l && /^(Criada|Importada)/.test(l.m) ? d : d + " ou antes";
  const o = [c && "criada: " + c, row.updated_at && "atualizada: " + dh(row.updated_at)].filter(Boolean);
  return o.length ? "\n    " + o.join(" · ") : "";
}
