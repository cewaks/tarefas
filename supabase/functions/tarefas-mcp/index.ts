// Servidor MCP (Streamable HTTP, sem estado) para o app Tarefas.
// Deploy: supabase functions deploy tarefas-mcp --no-verify-jwt
// URL para o Claude: https://<projeto>.supabase.co/functions/v1/tarefas-mcp?token=<seu token>
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.7";
import { callNote, NOTE_TOOLS } from "./lembretes.mjs";
import { callRot, ROT_TOOLS } from "./rotinas.mjs";
import { callSub, fmtSubs, newSubs, SUB_TOOLS } from "./subtarefas.mjs";
import { fmtTempos } from "./tempos.mjs";

const sb = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

const TZ = "America/Sao_Paulo";
// O app marca a rotina na data do celular, que fica em Israel
const TZ_ROT = "Asia/Jerusalem";
const PROTOCOL = "2025-06-18";
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, content-type, mcp-protocol-version, mcp-session-id",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
};

// ---------- utilidades (mesmo formato do index.html) ----------
const uid = () => Math.random().toString(36).slice(2, 9);
const dayIn = (timeZone: string) => new Intl.DateTimeFormat("en-CA", { timeZone }).format(new Date());
const td = () => dayIn(TZ);
const addm = (s: string, n: number) => {
  const d = new Date(s + "T12:00:00Z");
  d.setUTCMonth(d.getUTCMonth() + n);
  return d.toISOString().slice(0, 10);
};
// deno-lint-ignore no-explicit-any
type Task = Record<string, any>;
const mk = (o: Task): Task => ({
  id: uid(), t: "", st: "fazer", pri: 1, pr: 0, pd: "", due: "", tm: "", who: "eu", priv: false, c: "eu",
  next: "", wn: "", ph: "", ch: "", subs: [], nt: "", log: [], min: 0, foc: false, rec: "",
  per: 0, ant: 14, lt: false, rm: [], up: td(), ...o,
});
const lg = (t: Task, m: string) => { t.log.push({ d: td(), m }); t.up = td(); };

const ST = ["fazer", "aguardando", "ideia", "feito"];
// Prioridade de 1 (urgente) a 5 (tudo bem se não der), 0 = sem prioridade. Campo pr.
// Tarefas antigas sem pr: alta (pri 2) = 2, baixa (pri 0) = 4, normal = sem prioridade.
const prv = (t: Task) => t.pr !== undefined ? (+t.pr || 0) : t.pri === 2 ? 2 : t.pri === 0 ? 4 : 0;
const LEGACY: Record<string, number> = { alta: 2, normal: 0, baixa: 4 };
function checkPri(v: unknown) {
  if (v === "" || v === null) return 0;
  if (typeof v === "string" && v.trim().toLowerCase() in LEGACY) return LEGACY[v.trim().toLowerCase()];
  const n = Number(v);
  if (!Number.isInteger(n) || n < 0 || n > 5) throw new Error("Prioridade vai de 1 (urgente) a 5 (tudo bem se não der), ou 0 para tirar");
  return n;
}
// Período do dia: m (manhã), t (tarde), n (noite)
const PD: Record<string, string> = { manha: "m", "manhã": "m", tarde: "t", noite: "n" };
const PD_TXT: Record<string, string> = { m: "manhã", t: "tarde", n: "noite" };
function checkPd(v?: string) {
  if (!v) return "";
  const k = PD[v.trim().toLowerCase()];
  if (!k) throw new Error('Período: use "manha", "tarde", "noite" ou "" para tirar');
  return k;
}

async function sha256(s: string) {
  const b = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");
}

type Ctx = { user: string; hh: string; slot: string; names: Record<string, string> };

async function auth(req: Request): Promise<Ctx | null> {
  const url = new URL(req.url);
  const h = req.headers.get("authorization") || "";
  const tok = url.searchParams.get("token") || (h.startsWith("Bearer tf_") ? h.slice(7) : "");
  if (!tok.startsWith("tf_")) return null;
  const { data: t } = await sb.from("api_tokens").select("user_id").eq("hash", await sha256(tok)).maybeSingle();
  if (!t) return null;
  const { data: m } = await sb.from("members").select("household,slot").eq("user_id", t.user_id).maybeSingle();
  if (!m) return null;
  const { data: all } = await sb.from("members").select("slot,name").eq("household", m.household);
  const names: Record<string, string> = { eu: "Eu", ela: "Esposa", nos: "Nós" };
  (all || []).forEach((x) => { if (x.name) names[x.slot] = x.name; });
  return { user: t.user_id, hh: m.household, slot: m.slot, names };
}

// "eu" | "parceiro" | "nos" (ou o nome da pessoa) -> slot do app
function whoSlot(ctx: Ctx, v?: string) {
  if (!v) return ctx.slot;
  const l = v.trim().toLowerCase();
  const other = ctx.slot === "eu" ? "ela" : "eu";
  if (["nos", "nós", "ambos", "casal", "juntos"].includes(l)) return "nos";
  if (["eu", "mim", "me"].includes(l)) return ctx.slot;
  if (["parceiro", "parceira", "esposa", "marido", "outro", "outra"].includes(l)) return other;
  for (const s of ["eu", "ela"]) if (ctx.names[s]?.toLowerCase() === l) return s;
  throw new Error(`Responsável desconhecido: "${v}". Use eu, parceiro, nos ou o nome (${ctx.names.eu}, ${ctx.names.ela}).`);
}

function checkDate(d?: string) {
  if (d && !/^\d{4}-\d{2}-\d{2}$/.test(d)) throw new Error("Use datas no formato AAAA-MM-DD");
  return d || "";
}
function checkTime(t?: string) {
  if (t && !/^\d{2}:\d{2}$/.test(t)) throw new Error("Use horário no formato HH:MM");
  return t || "";
}

async function visible(ctx: Ctx) {
  const { data, error } = await sb.from("items").select("id,owner,priv,data,created_at,updated_at")
    .eq("household", ctx.hh).eq("kind", "task").eq("deleted", false);
  if (error) throw new Error(error.message);
  return (data || []).filter((r) => !r.priv || r.owner === ctx.user);
}

async function getTask(ctx: Ctx, id: string) {
  const { data } = await sb.from("items").select("id,owner,priv,data")
    .eq("household", ctx.hh).eq("id", id).eq("kind", "task").eq("deleted", false).maybeSingle();
  if (!data || (data.priv && data.owner !== ctx.user)) throw new Error(`Tarefa ${id} não encontrada`);
  return { ...data.data, id: data.id } as Task;
}

async function save(ctx: Ctx, t: Task) {
  const { error } = await sb.from("items").update({ data: t, priv: !!t.priv, updated_at: new Date().toISOString() })
    .eq("household", ctx.hh).eq("id", t.id);
  if (error) throw new Error(error.message);
}

async function insert(ctx: Ctx, t: Task) {
  const { error } = await sb.from("items").insert({
    household: ctx.hh, id: t.id, kind: "task", owner: ctx.user, priv: !!t.priv, data: t,
  });
  if (error) throw new Error(error.message);
}

const fmt = (ctx: Ctx, t: Task) =>
  `[${t.id}] ${t.t} — ${t.st}` +
  (t.due ? ` · prazo ${t.due}${t.tm ? " " + t.tm : ""}` : "") +
  (t.pd ? ` · ${PD_TXT[t.pd] ?? t.pd}` : "") +
  (prv(t) ? ` · prioridade ${prv(t)}` : "") +
  ` · ${ctx.names[t.who] || t.who}` +
  (t.priv ? " · privada" : "") +
  (t.subs?.length ? ` · subtarefas ${t.subs.filter((s: Task) => s.d).length}/${t.subs.length}` : "") +
  fmtSubs(t.subs) +
  (t.nt ? `\n    notas: ${String(t.nt).replace(/\n/g, " / ")}` : "");

// ---------- ferramentas ----------
const responsavel = {
  type: "string",
  description: 'Quem faz: "eu" (quem está conectado), "parceiro", "nos" (os dois) ou o nome da pessoa',
};
const prioridade = {
  type: "integer", minimum: 0, maximum: 5,
  description: "1 = urgente de fazer ... 5 = tudo bem se não der. 0 tira a prioridade.",
};
const periodo = {
  type: "string", enum: ["manha", "tarde", "noite", ""],
  description: 'Período do dia. "" tira o período.',
};
const TOOLS = [
  {
    name: "adicionar_tarefa",
    annotations: { readOnlyHint: false, destructiveHint: false }, // grava, mas não apaga nada
    description: "Cria uma tarefa no app Tarefas da casa. Aparece na hora no celular dos dois (exceto se privada).",
    inputSchema: {
      type: "object",
      properties: {
        titulo: { type: "string" },
        prazo: { type: "string", description: "Data AAAA-MM-DD (opcional)" },
        hora: { type: "string", description: "HH:MM (opcional)" },
        periodo,
        prioridade,
        responsavel,
        status: { type: "string", enum: ["fazer", "aguardando", "ideia"], description: "Padrão: fazer" },
        privada: { type: "boolean", description: "Só quem está conectado vê" },
        notas: { type: "string" },
        subtarefas: { type: "array", items: { type: "string" } },
      },
      required: ["titulo"],
    },
  },
  {
    name: "listar_tarefas",
    annotations: { readOnlyHint: true }, // só lê: deixa o widget atualizar sozinho
    description: "Lista tarefas da casa (por padrão as não concluídas). Mostra o id, o período e a prioridade (1 urgente a 5) de cada uma, com as subtarefas: ☑ feita, ☐ não feita, e quando foi criada e atualizada (hora de Israel).",
    inputSchema: {
      type: "object",
      properties: {
        status: { type: "string", enum: [...ST, "abertas", "todas"], description: "Padrão: abertas" },
        busca: { type: "string", description: "Texto para procurar no título, nas notas e nas subtarefas" },
        responsavel,
        ate: { type: "string", description: "Só com prazo até esta data AAAA-MM-DD" },
      },
    },
  },
  {
    name: "concluir_tarefa",
    annotations: { readOnlyHint: false, destructiveHint: false },
    description: "Marca uma tarefa como feita (use o id de listar_tarefas). Tarefas periódicas ganham a próxima ocorrência.",
    inputSchema: { type: "object", properties: { id: { type: "string" } }, required: ["id"] },
  },
  {
    name: "editar_tarefa",
    description: "Altera campos de uma tarefa existente. Envie só o que muda. Para marcar, mudar ou excluir subtarefas existentes, use as ferramentas de subtarefa.",
    inputSchema: {
      type: "object",
      properties: {
        id: { type: "string" },
        titulo: { type: "string" },
        prazo: { type: "string", description: 'AAAA-MM-DD, ou "" para remover' },
        hora: { type: "string", description: 'HH:MM, ou "" para remover' },
        periodo,
        prioridade,
        responsavel,
        status: { type: "string", enum: ST },
        notas: { type: "string", description: "Substitui as notas" },
        adicionar_subtarefas: { type: "array", items: { type: "string" }, description: "Entram no fim da lista de subtarefas" },
      },
      required: ["id"],
    },
  },
];

// deno-lint-ignore no-explicit-any
async function callTool(ctx: Ctx, name: string, a: any): Promise<string> {
  if (name === "adicionar_tarefa") {
    if (!a.titulo?.trim()) throw new Error("Informe o título");
    if (a.status && !["fazer", "aguardando", "ideia"].includes(a.status)) throw new Error("Status inválido");
    const st = a.status || "fazer";
    const t = mk({
      t: a.titulo.trim(), c: ctx.slot, who: whoSlot(ctx, a.responsavel), st,
      due: st === "ideia" ? "" : checkDate(a.prazo), tm: checkTime(a.hora),
      pd: st === "ideia" ? "" : checkPd(a.periodo),
      pr: a.prioridade !== undefined ? checkPri(a.prioridade) : 0, priv: !!a.privada,
      nt: a.notas || "", subs: newSubs(a.subtarefas || []),
    });
    if (t.priv && t.who !== ctx.slot) t.priv = false; // o app não permite tarefa privada para o outro
    lg(t, "Criada pelo Claude");
    await insert(ctx, t);
    return "Tarefa criada:\n" + fmt(ctx, t);
  }

  if (name === "listar_tarefas") {
    const f = a?.status || "abertas";
    const who = a?.responsavel ? whoSlot(ctx, a.responsavel) : "";
    const q = (a?.busca || "").toLowerCase();
    const ate = checkDate(a?.ate);
    const pk = (t: Task) => prv(t) || 9;
    const rows = await visible(ctx), quando = new Map(rows.map((r) => [r.id, fmtTempos(r, TZ_ROT)]));
    const ts = rows.map((r) => ({ ...r.data, id: r.id } as Task))
      .filter((t) => !t.lt)
      .filter((t) => f === "todas" || (f === "abertas" ? t.st !== "feito" : t.st === f))
      .filter((t) => !who || t.who === who)
      .filter((t) => !q || `${t.t} ${t.nt} ${(t.subs || []).map((s: Task) => s.t).join(" ")}`.toLowerCase().includes(q))
      .filter((t) => !ate || (t.due && t.due <= ate))
      .sort((x, y) => (x.due || "9999").localeCompare(y.due || "9999") || (pk(x) - pk(y)));
    if (!ts.length) return "Nenhuma tarefa encontrada.";
    return `Hoje é ${td()}. ${ts.length} tarefa(s):\n` + ts.slice(0, 100).map((t) => fmt(ctx, t) + quando.get(t.id)).join("\n");
  }

  if (name === "concluir_tarefa") {
    const t = await getTask(ctx, a.id);
    if (t.st === "feito") return "Essa tarefa já estava concluída.";
    t.st = "feito"; t.foc = false;
    lg(t, "Concluída pelo Claude");
    await save(ctx, t);
    let extra = "";
    if (t.per) {
      const n = mk({
        ...t, id: uid(), st: "fazer", lt: true, log: [], subs: (t.subs || []).map((s: Task) => ({ t: s.t, d: 0 })),
        due: addm(td(), t.per), up: td(), foc: false,
      });
      await insert(ctx, n);
      extra = `\nPróxima ocorrência criada para ${n.due}.`;
    }
    return "Concluída: " + t.t + extra;
  }

  if (name === "editar_tarefa") {
    const t = await getTask(ctx, a.id);
    const ch: string[] = [];
    if (a.titulo !== undefined) { t.t = a.titulo; ch.push("título"); }
    if (a.prazo !== undefined) { t.due = checkDate(a.prazo); ch.push("prazo"); }
    if (a.hora !== undefined) { t.tm = checkTime(a.hora); ch.push("hora"); }
    if (a.periodo !== undefined) { t.pd = checkPd(a.periodo); ch.push("período"); }
    if (a.prioridade !== undefined) { t.pr = checkPri(a.prioridade); ch.push("prioridade"); }
    if (a.responsavel !== undefined) { t.who = whoSlot(ctx, a.responsavel); if (t.who !== t.c) t.priv = false; ch.push("responsável"); }
    if (a.status !== undefined) { if (!ST.includes(a.status)) throw new Error("Status inválido"); t.st = a.status; ch.push("status"); }
    if (a.notas !== undefined) { t.nt = a.notas; ch.push("notas"); }
    if (a.adicionar_subtarefas?.length) {
      t.subs = [...(t.subs || []), ...newSubs(a.adicionar_subtarefas)];
      ch.push("subtarefas");
    }
    if (!ch.length) return "Nada para alterar.";
    lg(t, "Editada pelo Claude: " + ch.join(", "));
    await save(ctx, t);
    return "Tarefa atualizada:\n" + fmt(ctx, t);
  }

  const sub = await callSub(sb, ctx, lg, name, a);
  if (sub !== null) return sub;

  const rot = await callRot(sb, ctx, dayIn(TZ_ROT), name, a);
  if (rot !== null) return rot;

  const nota = await callNote(sb, ctx, uid, name, a);
  if (nota !== null) return nota;

  throw new Error("Ferramenta desconhecida: " + name);
}

// ---------- JSON-RPC / MCP ----------
// deno-lint-ignore no-explicit-any
async function handle(ctx: Ctx, msg: any) {
  const ok = (result: unknown) => ({ jsonrpc: "2.0", id: msg.id, result });
  const err = (code: number, message: string) => ({ jsonrpc: "2.0", id: msg.id, error: { code, message } });
  if (msg.id === undefined) return null; // notificação
  switch (msg.method) {
    case "initialize":
      return ok({
        protocolVersion: msg.params?.protocolVersion || PROTOCOL,
        capabilities: { tools: {} },
        serverInfo: { name: "tarefas", version: "1.6.0" },
        instructions: `Tarefas da casa de ${ctx.names.eu} e ${ctx.names.ela}. Você está conectado como ${ctx.names[ctx.slot]}. Datas em AAAA-MM-DD, fuso ${TZ}. Prioridade de 1 (urgente) a 5 (tudo bem se não der); período do dia: manhã, tarde ou noite. Subtarefas aparecem em listar_tarefas e são indicadas pelo texto. Rotinas (o Dia a dia do app) se repetem e ficam separadas das tarefas: use listar_rotinas, marcar_rotinas e editar_rotina; o dia delas segue o fuso ${TZ_ROT}. Lembretes são textos guardados para consultar, sem data, separados das tarefas: use as ferramentas de lembrete.`,
      });
    case "ping":
      return ok({});
    case "tools/list":
      return ok({ tools: [...TOOLS, ...SUB_TOOLS, ...ROT_TOOLS, ...NOTE_TOOLS] });
    case "tools/call":
      try {
        const text = await callTool(ctx, msg.params?.name, msg.params?.arguments || {});
        return ok({ content: [{ type: "text", text }] });
      } catch (e) {
        return ok({ content: [{ type: "text", text: "Erro: " + (e as Error).message }], isError: true });
      }
    default:
      return err(-32601, "Método não suportado: " + msg.method);
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "POST") return new Response("Method Not Allowed", { status: 405, headers: { ...CORS, Allow: "POST" } });
  const ctx = await auth(req);
  if (!ctx) return new Response(JSON.stringify({ error: "Token inválido. Gere um no app: 👤 > Conectar ao Claude." }), { status: 401, headers: { ...CORS, "Content-Type": "application/json" } });
  let body;
  try { body = await req.json(); } catch {
    return Response.json({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "JSON inválido" } }, { status: 400, headers: CORS });
  }
  const out = Array.isArray(body)
    ? (await Promise.all(body.map((m) => handle(ctx, m)))).filter(Boolean)
    : await handle(ctx, body);
  if (!out || (Array.isArray(out) && !out.length)) return new Response(null, { status: 202, headers: CORS });
  return Response.json(out, { headers: CORS });
});
