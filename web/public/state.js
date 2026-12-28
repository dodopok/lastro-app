// O estado da página: os dados, as contas prontas e a conversa com o servidor.
import { subscriptions } from "./assinaturas.js";
import { payList } from "./pagar.js";
import { FLEXIBLE, CATEGORIES, Engine, dayOf, emptyData, mergeData, readData, round } from "./kit.js";

export const S = {
  /** "abrindo", "criar", "entrar" ou "dentro" */
  phase: "abrindo",
  data: emptyData(), engine: null, rev: 0,
  /** O que o servidor sabe do Meu Pluggy e dos avisos. */
  server: { pluggy: null, notices: false },
  saving: false, offline: false, syncing: false, toast: null, sheet: null,
};

let draw = () => {};
export const onDraw = (f) => { draw = f; };
export const redraw = () => draw();

// MARK: Pedidos

export class ApiError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

export async function api(method, path, body) {
  let r;
  try {
    r = await fetch(path, { method, headers: { "x-lastro": "1", ...(body && { "content-type": "application/json" }) }, body: body && JSON.stringify(body) });
  } catch {
    throw new ApiError(0, "Sem conexão. Tente de novo.");
  }
  const out = await r.json().catch(() => ({}));
  if (r.ok) return out;
  if (r.status === 401 && S.phase === "dentro" && out.error === "Entre de novo.") {
    S.phase = "entrar";
    redraw();
  }
  throw new ApiError(r.status, out.error ?? "Algo deu errado. Tente de novo.");
}

// MARK: Dados

/** A última versão que o servidor confirmou. Quando é a mesma que `S.data`, não há nada por gravar. */
let clean = S.data;
export const isDirty = () => S.data !== clean;

function use(data) {
  S.data = data;
  S.engine = new Engine(data, dayOf(new Date()));
}
use(S.data);

/** O dia pode virar com a página aberta. */
export function freshDay() {
  if (S.engine.today !== dayOf(new Date())) {
    use(S.data);
    redraw();
  }
}

export async function start() {
  const s = await api("GET", "/api/inicio");
  if (s.signedIn) await enter();
  else S.phase = s.code ? "criar" : "entrar";
  S.canCreate = s.code;
  S.ready = s.ready;
  redraw();
}

/** Depois da senha: busca tudo e mostra. */
export async function enter() {
  S.server = await api("GET", "/api/estado");
  // Se a sessão caiu com algo por gravar, isso vai primeiro.
  if (isDirty()) push(); else await pull();
  S.phase = "dentro";
  redraw();
}

export async function pull() {
  if (S.saving || isDirty()) return;
  const r = await api("GET", `/api/dados?rev=${S.rev}`);
  if (S.saving || isDirty() || r.rev === S.rev && S.rev > 0) return;
  S.rev = r.rev;
  use(readData(r.data) ?? emptyData());
  clean = S.data;
  redraw();
}

/** O que há para pagar, já com as faturas que chegaram por e-mail. */
export const payables = () => payList(S.engine, { invoices: S.server?.invoices, mail: S.server?.mail });

/** As assinaturas: recibos do e-mail, o que se repete no banco e o que foi anotado. */
export const subs = () => subscriptions(S.engine, S.server?.book);

/** Muda a lista de assinaturas no servidor. */
export async function bookChange(body) {
  try {
    S.server = await api("POST", "/api/assinaturas", body);
    redraw();
    return true;
  } catch (e) {
    say(e.message);
    return false;
  }
}

export async function refresh() {
  if (S.phase !== "dentro") return;
  freshDay();
  try {
    if (isDirty()) return void push();
    await pull();
    S.server = await api("GET", "/api/estado");
    S.offline = false;
  } catch (e) {
    S.offline = e.status === 0;
  }
  redraw();
}

let waiting = null, failed = false;
function saveSoon(ms = 350) {
  clearTimeout(waiting);
  waiting = setTimeout(push, ms);
}

/** Grava uma vez por vez. O que mudar no meio vai na volta seguinte. */
async function push() {
  if (S.saving) return;
  S.saving = true;
  try {
    while (isDirty()) {
      const sent = S.data, r = await api("PUT", "/api/dados", { base: S.rev, data: sent });
      S.rev = r.rev;
      const saved = r.data ? readData(r.data) : sent;
      if (r.data) use(S.data === sent ? saved : mergeData(sent, S.data, saved));
      clean = saved;
    }
    S.offline = failed = false;
  } catch (e) {
    S.offline = e.status === 0;
    if (!S.offline && e.status !== 401 && !failed) say(e.message);
    failed = true;
    if (e.status !== 401) saveSoon(8000);
  } finally {
    S.saving = false;
    redraw();
  }
}

/** Muda os dados, refaz as contas e grava. Com texto, mostra o aviso com Desfazer. */
export function change(message, body, { undo = true } = {}) {
  const before = S.data, d = structuredClone(before);
  body(d);
  if (JSON.stringify(d) !== JSON.stringify(before)) {
    use(d);
    saveSoon();
  }
  if (message) say(message, undo ? () => {
    // Desfaz só esta mudança e guarda o que chegou depois dela.
    use(S.data === d ? before : mergeData(d, before, S.data));
    saveSoon();
  } : null);
  redraw();
}

let toastTimer = null, toastId = 0;
export function say(text, undo = null) {
  clearTimeout(toastTimer);
  S.toast = { text, undo, id: toastId += 1 };
  toastTimer = setTimeout(hideToast, undo ? 6000 : 3600);
  redraw();
}
export function hideToast() {
  clearTimeout(toastTimer);
  S.toast = null;
  redraw();
}

// MARK: Nomes e atalhos

export const partnerName = () => S.data.partner?.name ?? "Casal";
export const catName = (c) => (c === "parceiro" ? partnerName() : CATEGORIES[c]);
export const incomeOf = (id) => S.data.incomes.find((i) => i.id === id);
export const cardOf = (id) => S.data.cards.find((c) => c.id === id);
export const billOf = (id) => S.data.bills.find((b) => b.id === id);
export const anchor = () => incomeOf(S.data.settings.anchorIncomeId) ?? S.data.incomes[0];
export const allowance = () => billOf(S.data.partner?.allowanceBillId);
export const limit = (c) => S.data.limits[c] ?? 0;

/** Limite escolhido no meio do mês só passa a valer no próximo, para não começar estourado. */
export function setLimits(body) {
  const had = S.engine.limitsActive, from = S.engine.next.start;
  change(null, (d) => {
    body(d.limits);
    if (!had) d.settings.limitsFrom ??= from;
  });
}
export const suggested = (factor) => Object.fromEntries(FLEXIBLE.map((c) => [c, round((S.engine.average(c) * factor) / 5000) * 5000]));

// MARK: Navegação

/** "#/extrato/delivery/2026-12" vira ["extrato", "delivery", "2026-12"]. */
export const route = () => {
  const r = location.hash.replace(/^#\/?/, "").split("/").filter(Boolean).map(decodeURIComponent);
  return r.length ? r : ["hoje"];
};
export const go = (path) => { location.hash = `#/${path}`; };
export function swap(path) {
  history.replaceState(null, "", `#/${path}`);
  redraw();
}
let depth = 0;
export const walked = () => { depth += 1; };
export function back(fallback = "hoje") {
  if (depth > 0) {
    depth -= 2;
    history.back();
  } else swap(fallback);
}
export const openSheet = (kind, id = null) => {
  S.sheet = { kind, id };
  redraw();
};
export const closeSheet = () => {
  S.sheet = null;
  redraw();
};

export function copy(text, message) {
  navigator.clipboard.writeText(text).then(() => say(message), () => say("Não consegui copiar. Selecione o texto e copie."));
}
