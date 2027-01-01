// Rotinas do app (o "Dia a dia"): o que se repete. No banco são items com kind 'rot':
// t nome; k 'w' (dias da semana em d, 0 = domingo) ou 'm' (dia m do mês); pd período; tms horários de aviso;
// n vezes por dia; cnt { data: vezes feitas }; log datas em que ficou feita. As contas são as mesmas do index.html.
// Em .mjs, sem nada do Deno, para o npm test conseguir rodar.
const DS = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"], PD = { m: "manhã", t: "tarde", n: "noite" };
const VOLTA = 6; // quantos dias para trás dá para ver e marcar

const dia = { type: "string", description: `Data AAAA-MM-DD, até ${VOLTA} dias atrás. Padrão: hoje` };
export const ROT_TOOLS = [
  {
    name: "listar_rotinas",
    annotations: { readOnlyHint: true }, // só lê: deixa o widget atualizar sozinho
    description: 'Lista as rotinas do dia (o "Dia a dia" do app: remédio, hábitos, o que se repete), com ☑ feita ou ☐ não feita, período e horários. Rotinas são separadas das tarefas e não aparecem em listar_tarefas.',
    inputSchema: {
      type: "object",
      properties: { dia, todas: { type: "boolean", description: "true mostra também as que não caem nesse dia" } },
    },
  },
  {
    name: "marcar_rotinas",
    annotations: { readOnlyHint: false, destructiveHint: false }, // grava, mas não apaga nada
    description: "Marca uma ou mais rotinas como feitas no dia, ou desmarca com feita=false. A rotina volta sozinha no próximo dia dela.",
    inputSchema: {
      type: "object",
      properties: {
        ids: { type: "array", items: { type: "string" }, minItems: 1, description: "ids de listar_rotinas" },
        feita: { type: "boolean", description: "Padrão: true. false volta para não feita" },
        vezes: { type: "integer", minimum: 0, description: "Só para rotina de várias vezes por dia: total já feito no dia. Sem isso, marca todas as vezes" },
        dia,
      },
      required: ["ids"],
    },
  },
  {
    name: "editar_rotina",
    annotations: { readOnlyHint: false, destructiveHint: false },
    description: "Muda os horários de aviso ou o período de uma rotina. Vale para todos os dias dela, não só para hoje.",
    inputSchema: {
      type: "object",
      properties: {
        id: { type: "string", description: "id de listar_rotinas" },
        horarios: { type: "array", items: { type: "string" }, description: "HH:MM. Substitui todos os horários da rotina; [] tira os avisos" },
        periodo: { type: "string", enum: ["manha", "tarde", "noite", ""], description: 'Período do dia. Sem isso, acompanha o primeiro horário novo. "" tira o período' },
      },
      required: ["id"],
    },
  },
];

const wd = (d) => new Date(d + "T12:00:00Z").getUTCDay();
const add = (d, n) => new Date(Date.parse(d + "T12:00:00Z") + n * 864e5).toISOString().slice(0, 10);
const diff = (a, b) => Math.round((Date.parse(a) - Date.parse(b)) / 864e5);
export function cai(r, d) {
  if (r.k === "w") return (r.d || []).includes(wd(d));
  const [y, m, x] = d.split("-").map(Number);
  return x === Math.min(+r.m, new Date(Date.UTC(y, m, 0)).getUTCDate());
}
const vz = (r) => Math.max(1, +r.n || 1);
const fez = (r, d) => (r.log || []).includes(d) ? vz(r) : Math.min(vz(r) - 1, +(r.cnt || {})[d] || 0);
const tms = (r) => r.tms || [];
const perH = (h) => h < "12:00" ? "m" : h < "18:00" ? "t" : "n";
const per = (r) => r.pd || (tms(r).length ? perH(tms(r)[0]) : "");
const quando = (r) => r.k === "w" ? ((r.d || []).length === 7 ? "todo dia" : [...(r.d || [])].sort().map((i) => DS[i]).join(", ")) : `dia ${r.m} do mês`;
const linha = (r, d) =>
  (cai(r, d) ? (fez(r, d) >= vz(r) ? "☑ " : "☐ ") : "") + `[${r.id}] ${r.t}` +
  (per(r) ? ` · ${PD[per(r)]}` : "") + (tms(r).length ? ` · ${tms(r).join(", ")}` : "") +
  (vz(r) > 1 && cai(r, d) ? ` · ${fez(r, d)}/${vz(r)} vezes` : "") + ` · ${quando(r)}` + (r.priv ? " · privada" : "");

function checkDia(v, hoje) {
  if (!v) return hoje;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(v) || isNaN(Date.parse(v)) || add(v, 0) !== v) throw new Error("Use datas no formato AAAA-MM-DD");
  if (v > hoje || diff(hoje, v) > VOLTA) throw new Error(`O dia vai de ${add(hoje, -VOLTA)} a ${hoje} (hoje)`);
  return v;
}

// Só grava se ninguém mudou a rotina desde a leitura, para não apagar o que foi feito no celular. Devolve o erro, ou ""
async function grava(sb, ctx, row, data) {
  const u = await sb.from("items").update({ data, updated_at: new Date().toISOString() })
    .eq("household", ctx.hh).eq("id", row.id).eq("kind", "rot").eq("updated_at", row.updated_at).select("id");
  return u.error?.message || (u.data?.length ? "" : "mudou no app neste instante");
}

// Responde às ferramentas de rotina; null quando o nome não é de nenhuma delas. hoje: data AAAA-MM-DD
export async function callRot(sb, ctx, hoje, name, a) {
  if (!ROT_TOOLS.some((x) => x.name === name)) return null;
  const d = checkDia(a.dia, hoje);
  const { data, error } = await sb.from("items").select("id,owner,priv,data,updated_at")
    .eq("household", ctx.hh).eq("kind", "rot").eq("deleted", false);
  if (error) throw new Error(error.message);
  const L = (data || []).filter((r) => !r.priv || r.owner === ctx.user)
    .map((row) => ({ row, r: { ...row.data, id: row.id, priv: !!row.priv } }));

  if (name === "listar_rotinas") {
    const ord = ({ r }) => "mtn".indexOf(per(r) || "x") + 1 || 9;
    const S = [...L].sort((x, y) => ord(x) - ord(y) || (tms(x.r)[0] || "99").localeCompare(tms(y.r)[0] || "99") || String(x.r.t).localeCompare(String(y.r.t)));
    const no = S.filter(({ r }) => cai(r, d)), fora = S.filter(({ r }) => !cai(r, d));
    const txt = (l) => l.map(({ r }) => "\n" + linha(r, d)).join("");
    return `Rotinas de ${d === hoje ? "hoje, " : ""}${DS[wd(d)]} ${d}: ` +
      (no.length ? `${no.filter(({ r }) => fez(r, d) >= vz(r)).length} de ${no.length} feitas` + txt(no) : "nenhuma") +
      (a.todas && fora.length ? "\nOutros dias:" + txt(fora) : "");
  }

  if (name === "editar_rotina") {
    const x = L.find((l) => l.r.id === a.id);
    if (!x) throw new Error(`Rotina ${a.id} não encontrada`);
    if (a.horarios === undefined && a.periodo === undefined) throw new Error("Informe horarios ou periodo");
    const nova = { ...x.row.data };
    if (a.horarios !== undefined) {
      if (!Array.isArray(a.horarios) || a.horarios.some((h) => !/^([01]\d|2[0-3]):[0-5]\d$/.test(h))) throw new Error("Use horários no formato HH:MM, numa lista");
      nova.tms = [...new Set(a.horarios)].sort();
      if (nova.pd && nova.tms.length) nova.pd = perH(nova.tms[0]);
    }
    if (a.periodo !== undefined) {
      const k = { manha: "m", "manhã": "m", tarde: "t", noite: "n", "": "" }[a.periodo];
      if (k === undefined) throw new Error('Período: use "manha", "tarde", "noite" ou "" para tirar');
      nova.pd = k;
    }
    const e = await grava(sb, ctx, x.row, nova);
    if (e) throw new Error(`Não gravou "${x.r.t}": ${e}. Liste de novo e repita.`);
    return "Rotina atualizada, para todos os dias dela:\n" + linha({ ...x.r, ...nova }, d);
  }

  const feita = a.feita ?? true;
  if (typeof feita !== "boolean") throw new Error("feita precisa ser true ou false");
  if (!Array.isArray(a.ids) || !a.ids.length) throw new Error("Informe em ids a lista de rotinas");
  // Confere todas antes de mudar alguma
  const M = [...new Set(a.ids)].map((id) => {
    const x = L.find((l) => l.r.id === id);
    if (!x) throw new Error(`Rotina ${id} não encontrada`);
    if (!cai(x.r, d)) throw new Error(`"${x.r.t}" não cai em ${d} (${quando(x.r)})`);
    if (a.vezes !== undefined && (!feita || !Number.isInteger(a.vezes) || a.vezes < 0 || a.vezes > vz(x.r))) throw new Error(`vezes de "${x.r.t}" vai de 0 a ${vz(x.r)}, sem feita=false`);
    return x;
  });
  const out = [], falhas = [];
  for (const { row, r } of M) {
    const n = vz(r), c = a.vezes ?? (feita ? n : 0);
    if (fez(r, d) !== c) {
      const nova = { ...row.data, log: (row.data.log || []).filter((x) => x !== d) };
      if (c >= n) nova.log = [...nova.log, d].sort().slice(-400);
      if (n > 1) nova.cnt = { ...Object.fromEntries(Object.entries(r.cnt || {}).filter(([k]) => diff(hoje, k) < 7)), [d]: c };
      const e = await grava(sb, ctx, row, nova);
      if (e) { falhas.push(`"${r.t}": ${e}`); continue; }
      Object.assign(r, nova);
    }
    out.push("\n" + linha(r, d));
  }
  const res = out.length ? `Rotinas de ${d}:` + out.join("") : "";
  if (falhas.length) throw new Error(`Não gravou ${falhas.join("; ")}. Liste de novo e repita.` + (res ? "\n" + res : ""));
  return res;
}
