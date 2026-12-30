// Lembretes (aba Lembretes do app): textos para consultar, sem data. No banco são items com kind 'note':
// t título, x texto, pin fixado no topo, priv só de quem criou, c quem criou, up última mudança.
// Em .mjs, sem nada do Deno, para o npm test conseguir rodar.
const CUT = 500, MAX = 100;

const id = { type: "string", description: "id de listar_lembretes" };
export const NOTE_TOOLS = [
  {
    name: "listar_lembretes",
    description: "Lista ou procura os lembretes do app: textos guardados para consultar (senha do Wi-Fi, medidas, número do seguro...). Lembrete não tem data nem se conclui; para algo a fazer, use as tarefas. Texto longo vem cortado: passe o id para ler inteiro.",
    inputSchema: {
      type: "object",
      properties: {
        busca: { type: "string", description: "Texto para procurar no título e no texto" },
        id: { type: "string", description: "Mostra só este lembrete, com o texto inteiro" },
      },
    },
  },
  {
    name: "adicionar_lembrete",
    description: "Guarda um lembrete (texto para consultar depois, sem data). Informe texto, título ou os dois.",
    inputSchema: {
      type: "object",
      properties: {
        texto: { type: "string" },
        titulo: { type: "string", description: "Opcional. Ex.: Wi-Fi da casa" },
        fixar: { type: "boolean", description: "Fixa no topo da lista" },
      },
    },
  },
  {
    name: "editar_lembrete",
    description: "Altera um lembrete. Envie só o que muda. Para incluir algo sem mexer no resto, use acrescentar em vez de texto.",
    inputSchema: {
      type: "object",
      properties: {
        id,
        titulo: { type: "string", description: '"" tira o título' },
        texto: { type: "string", description: "Substitui o texto inteiro" },
        acrescentar: { type: "string", description: "Entra numa linha nova no fim do texto" },
        fixar: { type: "boolean", description: "true fixa no topo, false tira" },
      },
      required: ["id"],
    },
  },
  {
    name: "excluir_lembrete",
    description: "Exclui um lembrete. O app não tem como trazer de volta: use só quando a pessoa pedir para excluir.",
    inputSchema: { type: "object", properties: { id }, required: ["id"] },
  },
];

const str = (v, n) => {
  if (typeof v !== "string") throw new Error(`${n} precisa ser um texto`);
  return v;
};
const bool = (v, n) => {
  if (typeof v !== "boolean") throw new Error(`${n} precisa ser true ou false`);
  return v;
};
const low = (s) => String(s || "").toLowerCase();

function fmt(n, full) {
  const x = String(n.x || ""), cut = !full && x.length > CUT;
  const body = cut ? x.slice(0, CUT) + `… (cortado, ${x.length} letras no total; passe o id para ler inteiro)` : x;
  return `[${n.id}] ${n.t || "(sem título)"}` + (n.pin ? " · fixado" : "") + (n.priv ? " · privado" : "") +
    (body ? "\n    " + body.replace(/\n/g, "\n    ") : "");
}

async function rows(sb, ctx) {
  const { data, error } = await sb.from("items").select("id,owner,priv,data,updated_at")
    .eq("household", ctx.hh).eq("kind", "note").eq("deleted", false);
  if (error) throw new Error(error.message);
  return (data || []).filter((r) => !r.priv || r.owner === ctx.user);
}

async function one(sb, ctx, nid) {
  const r = (await rows(sb, ctx)).find((x) => x.id === nid);
  if (!r) throw new Error(`Lembrete ${nid} não encontrado`);
  return { r, n: { ...r.data, id: r.id } };
}

// Só grava se ninguém mudou o lembrete desde a leitura, para não apagar uma edição feita no celular
async function put(sb, ctx, r, v) {
  const { data, error } = await sb.from("items").update({ ...v, updated_at: new Date().toISOString() })
    .eq("household", ctx.hh).eq("id", r.id).eq("kind", "note").eq("updated_at", r.updated_at).select("id");
  if (error) throw new Error(error.message);
  if (!data?.length) throw new Error("O lembrete mudou no app neste instante. Liste de novo e repita.");
}

// Responde às ferramentas de lembrete; null quando o nome não é de nenhuma delas
export async function callNote(sb, ctx, uid, name, a) {
  if (name === "listar_lembretes") {
    if (a.id) return fmt((await one(sb, ctx, a.id)).n, true);
    const q = low(a.busca).trim();
    const L = (await rows(sb, ctx)).map((r) => ({ ...r.data, id: r.id }))
      .filter((n) => !q || low(`${n.t || ""} ${n.x || ""}`).includes(q))
      .sort((x, y) => (y.pin ? 1 : 0) - (x.pin ? 1 : 0) || String(y.up).localeCompare(String(x.up)));
    if (!L.length) return "Nenhum lembrete encontrado.";
    return `${L.length} lembrete(s)${L.length > MAX ? `, mostrando ${MAX}; use busca para achar os outros` : ""}:\n` +
      L.slice(0, MAX).map((n) => fmt(n)).join("\n");
  }

  if (name === "adicionar_lembrete") {
    const t = str(a.titulo ?? "", "titulo").trim(), x = str(a.texto ?? "", "texto").trimEnd();
    if (!t && !x.trim()) throw new Error("Informe o texto ou o título");
    const n = { id: uid(), t, x, pin: bool(a.fixar ?? false, "fixar"), priv: false, c: ctx.slot, up: new Date().toISOString() };
    const { error } = await sb.from("items").insert({ household: ctx.hh, id: n.id, kind: "note", owner: ctx.user, priv: false, data: n });
    if (error) throw new Error(error.message);
    return "Lembrete guardado:\n" + fmt(n, true);
  }

  if (name === "editar_lembrete") {
    const { r, n } = await one(sb, ctx, a.id);
    if (a.texto !== undefined && a.acrescentar !== undefined) throw new Error("Use texto ou acrescentar, não os dois");
    const antes = JSON.stringify(n);
    if (a.titulo !== undefined) n.t = str(a.titulo, "titulo").trim();
    if (a.texto !== undefined) n.x = str(a.texto, "texto").trimEnd();
    if (a.acrescentar !== undefined) n.x = [n.x, str(a.acrescentar, "acrescentar").trimEnd()].filter(Boolean).join("\n");
    if (a.fixar !== undefined) n.pin = bool(a.fixar, "fixar");
    if (JSON.stringify(n) === antes) return "Nada para alterar.";
    if (!n.t && !String(n.x || "").trim()) throw new Error("O lembrete ficaria vazio. Para apagar, use excluir_lembrete.");
    n.up = new Date().toISOString();
    await put(sb, ctx, r, { data: n });
    return "Lembrete atualizado:\n" + fmt(n, true);
  }

  if (name === "excluir_lembrete") {
    const { r, n } = await one(sb, ctx, a.id);
    await put(sb, ctx, r, { deleted: true });
    return "Lembrete excluído:\n" + fmt(n, true);
  }

  return null;
}
