// Subtarefas das tarefas: ficam em data.subs como { t: texto, d: 0 ou 1 }, na ordem em que aparecem no app.
// Não têm id: o app e a sincronização reconhecem cada uma pelo texto, e aqui também.
// Em .mjs, sem nada do Deno, para o npm test conseguir rodar.
const id = { type: "string", description: "id da tarefa, de listar_tarefas" };
const lista = { type: "array", items: { type: "string" }, minItems: 1, description: "Textos das subtarefas, como aparecem em listar_tarefas" };
export const SUB_TOOLS = [
  {
    name: "marcar_subtarefas",
    description: "Marca uma ou mais subtarefas como feitas, ou desmarca com feita=false. Não conclui a tarefa: para isso use concluir_tarefa.",
    inputSchema: {
      type: "object",
      properties: { id, subtarefas: lista, feita: { type: "boolean", description: "Padrão: true. false volta para não feita" } },
      required: ["id", "subtarefas"],
    },
  },
  {
    name: "editar_subtarefa",
    description: "Muda o texto de uma subtarefa, a posição dela na lista ou os dois. Continua feita ou não feita como estava.",
    inputSchema: {
      type: "object",
      properties: {
        id,
        subtarefa: { type: "string", description: "Texto atual, como aparece em listar_tarefas" },
        novo_texto: { type: "string" },
        posicao: { type: "integer", minimum: 1, description: "Nova posição na lista; 1 é a primeira" },
      },
      required: ["id", "subtarefa"],
    },
  },
  {
    name: "excluir_subtarefas",
    description: "Exclui uma ou mais subtarefas de uma tarefa. O app não tem como trazer de volta: use só quando a pessoa pedir para excluir.",
    inputSchema: { type: "object", properties: { id, subtarefas: lista }, required: ["id", "subtarefas"] },
  },
];

// Uma linha só, porque o app separa as subtarefas por linha
export function subText(v) {
  const s = typeof v === "string" ? v.replace(/\s+/g, " ").trim() : "";
  if (!s) throw new Error("O texto da subtarefa não pode ficar vazio");
  return s;
}
export const newSubs = (l) => {
  if (!Array.isArray(l)) throw new Error("As subtarefas precisam ser uma lista de textos");
  return l.map((s) => ({ t: subText(s), d: 0 }));
};
export const fmtSubs = (subs) => (subs || []).map((s) => `\n    ${s.d ? "☑" : "☐"} ${s.t}`).join("");

const low = (s) => String(s || "").replace(/\s+/g, " ").trim().toLowerCase();

// Posição da subtarefa com esse texto: primeiro igual, depois sem ligar para maiúsculas.
// Entre textos repetidos, fica com a primeira que passa em pref.
function find(subs, v, pref = () => true) {
  const txt = subText(v);
  for (const eq of [(s) => s.t === txt, (s) => low(s.t) === low(txt)]) {
    const m = subs.map((s, i) => i).filter((i) => eq(subs[i]));
    if (m.length) return m.find((i) => pref(subs[i])) ?? m[0];
  }
  throw new Error(`Subtarefa "${txt}" não encontrada. ` + (subs.length ? "A tarefa tem:" + fmtSubs(subs) : "A tarefa não tem subtarefas."));
}
// Confere todas antes de mudar alguma, para o erro mostrar a lista como ela está
const refs = (subs, v) => {
  if (!Array.isArray(v) || !v.length) throw new Error("Informe em subtarefas a lista de textos");
  v.forEach((x) => find(subs, x));
  return v;
};

// Responde às ferramentas de subtarefa; null quando o nome não é de nenhuma delas
export async function callSub(sb, ctx, lg, name, a) {
  if (!SUB_TOOLS.some((x) => x.name === name)) return null;
  const { data: r, error } = await sb.from("items").select("id,owner,priv,data,updated_at")
    .eq("household", ctx.hh).eq("id", a.id).eq("kind", "task").eq("deleted", false).maybeSingle();
  if (error) throw new Error(error.message);
  if (!r || (r.priv && r.owner !== ctx.user)) throw new Error(`Tarefa ${a.id} não encontrada`);
  const t = { ...r.data, id: r.id, log: r.data.log || [] }, subs = (r.data.subs || []).map((s) => ({ ...s }));
  const antes = JSON.stringify(subs);
  let oque;

  if (name === "marcar_subtarefas") {
    const feita = a.feita ?? true;
    if (typeof feita !== "boolean") throw new Error("feita precisa ser true ou false");
    for (const v of refs(subs, a.subtarefas)) subs[find(subs, v, (s) => !!s.d !== feita)].d = feita ? 1 : 0;
    oque = feita ? "subtarefas feitas" : "subtarefas reabertas";
  } else if (name === "editar_subtarefa") {
    if (a.novo_texto === undefined && a.posicao === undefined) throw new Error("Informe novo_texto ou posicao");
    const i = find(subs, a.subtarefa);
    if (a.novo_texto !== undefined) {
      const n = subText(a.novo_texto);
      if (subs.some((s, j) => j !== i && low(s.t) === low(n))) throw new Error(`Já existe a subtarefa "${n}" nesta tarefa`);
      subs[i].t = n;
    }
    if (a.posicao !== undefined) {
      if (!Number.isInteger(a.posicao) || a.posicao < 1 || a.posicao > subs.length) throw new Error(`A posição vai de 1 a ${subs.length}`);
      subs.splice(a.posicao - 1, 0, ...subs.splice(i, 1));
    }
    oque = "subtarefas";
  } else {
    for (const v of refs(subs, a.subtarefas)) subs.splice(find(subs, v), 1);
    oque = "subtarefas excluídas";
  }

  const res = () => `[${t.id}] ${t.t}` + (subs.length ? ` · subtarefas ${subs.filter((s) => s.d).length}/${subs.length}` + fmtSubs(subs) : " · sem subtarefas");
  if (JSON.stringify(subs) === antes) return "Nada para alterar:\n" + res();
  t.subs = subs;
  lg(t, "Editada pelo Claude: " + oque);
  // Só grava se ninguém mudou a tarefa desde a leitura, para não apagar uma edição feita no celular
  const u = await sb.from("items").update({ data: t, updated_at: new Date().toISOString() })
    .eq("household", ctx.hh).eq("id", r.id).eq("kind", "task").eq("updated_at", r.updated_at).select("id");
  if (u.error) throw new Error(u.error.message);
  if (!u.data?.length) throw new Error("A tarefa mudou no app neste instante. Liste de novo e repita.");
  return "Subtarefas atualizadas:\n" + res();
}
