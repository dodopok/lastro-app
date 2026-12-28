// O servidor do Lastro: entrega a versão web, guarda os dados e lê o Meu Pluggy algumas vezes por dia. Sem dependências.
import { createHash, randomBytes, scrypt, timingSafeEqual } from "node:crypto";
import { readdirSync, readFileSync } from "node:fs";
import { createServer } from "node:http";
import { extname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { gzipSync } from "node:zlib";
import { emptyBook, subId } from "./public/assinaturas.js";
import { Engine, dayOf, emptyData, markPaid, mergeData, newId, parseLoose, parseMoney, readData, registerNotice, registerPurchase } from "./public/kit.js";
import { ACTIONS, Problem, QUESTIONS, applyPatch, payMarked } from "./actions.js";
import { accountKey, addInvoice, linkInvoice, readInvoice, useInvoice } from "./faturas.js";
import { PluggyClient, PluggyError, syncBanks } from "./pluggy.js";
import { bundle, deliver, makeKeys, notesFor, readSubscription } from "./push.js";
import { addReceipts } from "./recibos.js";
import { Store } from "./store.js";
import { makeView } from "./view.js";

const slow = promisify(scrypt);
const MAX_BODY = 12 * 1024 * 1024;
const SYNC_EVERY = 6 * 3_600_000;
const HOUR = new Intl.DateTimeFormat("en-GB", { timeZone: "America/Sao_Paulo", hour: "2-digit", hourCycle: "h23" });
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".svg": "image/svg+xml",
  ".png": "image/png", ".ttf": "font/ttf", ".webmanifest": "application/manifest+json", ".txt": "text/plain; charset=utf-8" };
const HEADERS = {
  "content-security-policy": "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; font-src 'self'; connect-src 'self'; manifest-src 'self'; worker-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'",
  "strict-transport-security": "max-age=31536000", "x-content-type-options": "nosniff", "referrer-policy": "no-referrer", "x-robots-tag": "noindex, nofollow",
  "cross-origin-opener-policy": "same-origin", "permissions-policy": "camera=(), microphone=(), geolocation=()",
};

class Refusal extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

const digest = (s) => createHash("sha256").update(String(s)).digest();
const equal = (a, b) => timingSafeEqual(digest(a), digest(b));

/** Segura quem fica tentando senha. Cinco erros por endereço, trinta no total, a cada quinze minutos. */
class Gate {
  constructor() { this.fails = []; }
  check(ip) {
    this.fails = this.fails.filter((f) => Date.now() - f.at < 900_000);
    if (this.fails.length >= 30 || this.fails.filter((f) => f.ip === ip).length >= 5) throw new Refusal(429, "Muitas tentativas. Espere 15 minutos.");
  }
  fail(ip) { this.fails.push({ ip, at: Date.now() }); }
  clear(ip) { this.fails = this.fails.filter((f) => f.ip !== ip); }
}

function loadFiles(dir, base = "") {
  const out = new Map();
  for (const f of readdirSync(dir, { withFileTypes: true })) {
    const path = `${base}/${f.name}`;
    if (f.isDirectory()) for (const [k, v] of loadFiles(join(dir, f.name), path)) out.set(k, v);
    else {
      const body = readFileSync(join(dir, f.name)), type = TYPES[extname(f.name)] ?? "application/octet-stream";
      out.set(path, { body, type, etag: `"${digest(body).toString("base64url").slice(0, 22)}"`, gzip: /text|json|svg|ttf/.test(type) ? gzipSync(body) : null });
    }
  }
  return out;
}

export function createLastro({ dir, secret, code, secure = true, fetcher = fetch }) {
  const store = new Store(dir, secret), gate = new Gate(), files = loadFiles(fileURLToPath(new URL("./public", import.meta.url)));
  let syncing = null;

  /** Abre a versão mais nova, muda e grava só se algo mudou. Não tem espera no meio, então ninguém passa na frente. */
  function change(body) {
    const { data } = store.latest(), d = data ?? emptyData(), before = JSON.stringify(d);
    body(d);
    if (JSON.stringify(d) !== before) store.save(d);
    return d;
  }

  /** Até 23/12/2026, "Já paguei" fora da tela de pagar só marcava a conta, e o dinheiro não saía do saldo.
   *  Acerta uma vez o que foi marcado depois do último salário, no dia em que a pessoa marcou. */
  function payOldMarks() {
    const { data } = store.latest();
    if (!data || store.get("marcas-pagas")) return;
    const e = new Engine(data, dayOf(new Date())), c = e.current, found = [];
    const left = !c.received ? [] : [e.before(c), c].filter(Boolean).flatMap((x) => data.bills.filter((b) => b.marks[x.key] === "paid" && !e.payments(b, x).length).map((b) => ({ billId: b.id, month: x.key })));
    const has = (d, x) => d.bills.find((b) => b.id === x.billId)?.marks[x.month] === "paid";
    let old = null;
    if (left.length) {
      for (const v of store.since(c.start)) {
        // Marca que já existia antes do salário fica como está: aquele dinheiro saiu do mês anterior.
        const paidNow = old && old.transactions.some((t) => t.incomeId && t.day === c.start);
        for (const x of left) if (paidNow && has(v.data, x) && !has(old, x)) x.at = v.at;
        old = v.data;
      }
      found.push(...left.filter((x) => x.at));
    }
    change((d) => { for (const x of found) markPaid(d, x.billId, x.month, { day: dayOf(new Date(x.at)), at: new Date(x.at) }); });
    store.set("marcas-pagas", { at: new Date().toISOString(), count: found.length });
  }

  function sync() {
    const keys = store.get("pluggy");
    if (!keys) throw new Refusal(409, "Ligue o Meu Pluggy primeiro.");
    const par = store.get("pluggy-par"), sources = [{ client: new PluggyClient(keys, fetcher), items: keys.items }];
    if (par) sources.push({ client: new PluggyClient(par, fetcher), items: par.items, cardsOnly: true });
    syncing ??= syncBanks({ sources, change })
      .then((r) => {
        store.set("sync", { at: new Date().toISOString(), error: r.error });
        return r;
      }, (e) => {
        store.set("sync", { at: new Date().toISOString(), error: e instanceof PluggyError ? e.message : "Algo deu errado ao ler os bancos." });
        throw e;
      })
      .finally(() => { syncing = null; });
    return syncing;
  }

  // MARK: Assinaturas

  const book = () => ({ ...emptyBook(), ...store.get("assinaturas") });

  /** Recibo em dólar sem o valor em reais usa a cotação do Banco Central, uma vez por dia. */
  async function readRate() {
    const b = book();
    if (!b.receipts.some((r) => r.currency === "USD") || b.rate?.day === dayOf(new Date())) return;
    try {
      const r = await fetcher("https://api.bcb.gov.br/dados/serie/bcdata.sgs.1/dados/ultimos/1?formato=json", { signal: AbortSignal.timeout(15_000) });
      const value = r.ok ? Number((await r.json())[0]?.valor) : 0;
      if (value > 1 && value < 100) store.set("assinaturas", { ...book(), rate: { value, day: dayOf(new Date()) } });
    } catch (e) { console.error("dólar:", e.message); }
  }

  /** As mudanças que a pessoa faz na lista. */
  function changeBook({ acao, id, nome, valor, dia }) {
    const b = book(), text = (x, max) => (typeof x === "string" ? x.replace(/\s+/g, " ").trim().slice(0, max) : "");
    if (acao === "anotar") {
      const amount = Number.isSafeInteger(valor) ? valor : parseMoney(text(valor, 20).replace("R$", "")), name = text(nome, 40);
      if (!name || !(amount > 0 && amount < 100_000_000) || !Number.isInteger(dia) || dia < 1 || dia > 31) throw new Refusal(400, "Preencha o nome, o valor e um dia de 1 a 31.");
      if (b.manual.length >= 100) throw new Refusal(400, "Você já anotou assinaturas demais.");
      b.manual = [...b.manual.filter((x) => subId(x.name) !== subId(name)), { id: newId(), name, amount, day: dia, since: dayOf(new Date()) }];
      delete b.off[subId(name)];
    } else if (acao === "apagar") b.manual = b.manual.filter((x) => x.id !== id);
    else if (acao === "parar" && text(id, 100)) b.off[text(id, 100)] = dayOf(new Date());
    else if (acao === "voltar") delete b.off[id];
    // Nome vazio volta ao que veio na cobrança.
    else if (acao === "nomear" && text(id, 100)) {
      if (text(nome, 40)) b.names[text(id, 100)] = text(nome, 40);
      else delete b.names[text(id, 100)];
    }
    else throw new Refusal(400, "Não entendi essa mudança.");
    store.set("assinaturas", b);
  }

  // MARK: Avisos no celular

  const pushKeys = () => {
    if (!store.get("push-keys")) store.set("push-keys", makeKeys());
    return store.get("push-keys");
  };
  const devices = () => {
    const live = new Set(store.sessions().map((s) => s.hash));
    return (store.get("push") ?? []).filter((p) => live.has(p.session));
  };
  let telling = null;

  /** Manda o que ainda não foi dito. Se nenhum aparelho recebeu, tenta de novo na próxima volta. */
  async function tell(now = new Date()) {
    const list = devices(), { data } = store.latest();
    if (!list.length || !data?.settings.onboarded) return 0;
    const told = store.get("told") ?? {}, day = dayOf(now), fresh = notesFor(new Engine(data, day), Number(HOUR.format(now)), invoices()).filter((n) => !told[n.key]);
    if (!fresh.length) return 0;
    const keys = pushKeys(), sent = await Promise.all(list.map((p) => deliver(p, bundle(fresh), { keys, site: p.site, fetcher })));
    const gone = new Set(list.filter((_, i) => sent[i] === "sumiu").map((p) => p.endpoint));
    if (gone.size) store.set("push", devices().filter((p) => !gone.has(p.endpoint)));
    if (!sent.includes("ok")) return 0;
    const old = dayOf(new Date(now - 100 * 86_400_000));
    store.set("told", { ...Object.fromEntries(Object.entries(told).filter(([, d]) => d >= old)), ...Object.fromEntries(fresh.map((n) => [n.key, day])) });
    return fresh.length;
  }
  const tellOnce = (now) => (telling ??= tell(now).finally(() => { telling = null; }));

  try { payOldMarks(); } catch (e) { console.error("marcas:", e.message); }

  const timer = setInterval(() => {
    tellOnce().catch((e) => console.error("avisos:", e.message));
    readRate();
    const last = store.get("sync");
    if (store.get("pluggy") && (!last || Date.now() - Date.parse(last.at) > SYNC_EVERY)) Promise.resolve().then(sync).catch((e) => console.error("sync:", e.message));
  }, 300_000);
  timer.unref();

  const invoices = () => (store.get("faturas") ?? []).filter((f) => !f.skip);
  const mailbox = () => ({ invoices: invoices(), mail: store.sessions().some((s) => s.kind === "fatura") ? store.get("faturas-script") ?? {} : null, book: book() });
  const status = () => {
    const keys = store.get("pluggy"), par = store.get("pluggy-par"), last = store.get("sync");
    return { rev: store.rev, pluggy: keys ? { items: keys.items, clientId: keys.clientId, at: last?.at ?? null, error: last?.error ?? null } : null, par: par ? { items: par.items, clientId: par.clientId } : null,
      notices: store.sessions().some((s) => s.kind === "aviso"),
      ...mailbox() };
  };

  // MARK: App do iPhone

  // Uma versão nova do servidor pode mudar a conta sem mudar os dados, então o código também faz parte da marca.
  const build = digest(["./public/kit.js", "./public/merchants.js", "./public/pagar.js", "./public/pix.js", "./public/previsao.js", "./public/assinaturas.js", "./view.js"].map((f) => readFileSync(new URL(f, import.meta.url), "utf8")).join("\0")).toString("base64url").slice(0, 10);
  const banks = () => ({ on: !!store.get("pluggy"), error: store.get("sync")?.error ?? null });

  /** Os dados e as contas prontas. Se o app já tem esta leitura, volta só a marca. */
  function reading(mark = null) {
    const today = dayOf(new Date()), post = mailbox();
    // As faturas ficam fora dos dados, então também fazem parte da marca.
    const now = `${store.rev}.${today}.${build}.${digest(JSON.stringify([post.invoices, !!post.mail, post.book])).toString("base64url").slice(0, 10)}`;
    if (mark === now) return { mark: now, banks: banks() };
    const { rev, data } = store.latest(), d = data ?? emptyData();
    return { mark: now, rev, data: d, view: makeView(d, today, post), banks: banks() };
  }

  /** Muda e confere: o que sai daqui precisa continuar abrindo. */
  function changeSafely(body) {
    const before = store.rev;
    let result;
    change((d) => {
      result = body(d);
      if (!readData(d)) throw new Problem("Não entendi essa mudança.");
      makeView(d, dayOf(new Date()), mailbox());
    });
    return { before, result: result ?? null, ...reading() };
  }

  /** A hora em que o aviso chegou no iPhone. Ele pode ter esperado a internet voltar. */
  function noticeTime(s) {
    const t = Date.parse(s ?? ""), now = Date.now();
    return t <= now + 300_000 && t > now - 60 * 86_400_000 ? new Date(t) : new Date();
  }

  async function hash(password, salt = randomBytes(16).toString("base64url")) {
    return { salt, key: (await slow(password.normalize("NFC"), salt, 32, { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 })).toString("base64url") };
  }

  async function checkPassword(password, ip) {
    gate.check(ip);
    const saved = store.get("password");
    if (!saved || typeof password !== "string" || password.length > 200 || !equal((await hash(password, saved.salt)).key, saved.key)) {
      gate.fail(ip);
      throw new Refusal(401, "Senha errada.");
    }
    gate.clear(ip);
  }

  /** O código de início vale uma vez. Trocar o código no servidor permite criar outra senha. */
  const codeOpen = () => !!code && store.get("code-used") !== digest(code).toString("hex");

  const routes = {
    "GET /api/inicio": { open: true, run: ({ session }) => ({ ready: !!store.get("password"), code: codeOpen(), signedIn: session?.kind === "web" }) },

    "POST /api/criar": { open: true, async run({ body, ip, sign }) {
      gate.check(ip);
      if (!codeOpen() || !equal(String(body.code ?? "").trim().toUpperCase(), code.toUpperCase())) {
        gate.fail(ip);
        throw new Refusal(401, "Esse código não vale. Confira se copiou inteiro.");
      }
      if (typeof body.password !== "string" || body.password.length < 10 || body.password.length > 200) throw new Refusal(400, "A senha precisa de pelo menos 10 caracteres.");
      store.set("password", await hash(body.password));
      store.set("code-used", digest(code).toString("hex"));
      store.dropAllSessions();
      return sign("web", "Navegador");
    } },

    "POST /api/entrar": { open: true, async run({ body, ip, sign }) {
      await checkPassword(body.password, ip);
      // O app do iPhone guarda o código nas Chaves. O navegador recebe um cookie que a página não lê.
      if (body.device) return { token: store.addSession("app", String(body.device).slice(0, 60)), ...status() };
      return sign("web", "Navegador");
    } },

    "POST /api/sair": { run({ session, clear }) {
      store.dropSession(session.hash);
      clear();
      return {};
    } },

    "GET /api/estado": { run: status },

    "GET /api/dados": { run({ query }) {
      const rev = store.rev;
      return Number(query.get("rev")) === rev && rev > 0 ? { rev } : store.latest();
    } },

    "PUT /api/dados": { run({ body }) {
      const mine = readData(body.data);
      if (!mine || !Number.isInteger(body.base)) throw new Refusal(400, "Esses dados não são do Lastro.");
      const now = store.latest();
      if (JSON.stringify(now.data) === JSON.stringify(mine)) return { rev: now.rev };
      if (body.base === now.rev || !now.data) return { rev: store.save(mine) };
      const merged = mergeData(store.at(body.base) ?? emptyData(), mine, now.data);
      return { rev: store.save(merged), data: merged };
    } },

    "GET /api/app": { run: ({ query }) => reading(query.get("marca")) },

    /** Mudanças de campo, uma ação, ou as duas de uma vez. */
    "POST /api/app/mudar": { run({ body }) {
      const { patch, action, args } = body;
      if (action !== undefined && !Object.hasOwn(ACTIONS, action)) throw new Refusal(400, "Esta versão da web ainda não sabe fazer isso.");
      return changeSafely((d) => {
        if (patch) applyPatch(d, patch);
        if (patch && action === undefined) payMarked(d, patch, dayOf(new Date()));
        return action === undefined ? null : ACTIONS[action](d, args ?? {});
      });
    } },

    /** Desfaz só aquela mudança e guarda o que chegou depois dela. */
    "POST /api/app/desfazer": { run({ body }) {
      const was = body.before === 0 ? emptyData() : store.at(body.before), then = store.at(body.after);
      if (!was || !then) throw new Refusal(410, "Já passou tempo demais pra desfazer.");
      return changeSafely((d) => {
        const merged = mergeData(then, was, structuredClone(d));
        for (const k of Object.keys(d)) delete d[k];
        Object.assign(d, merged);
      });
    } },

    "POST /api/app/perguntar": { run({ body }) {
      if (!Object.hasOwn(QUESTIONS, body.question)) throw new Refusal(400, "Esta versão da web ainda não sabe responder isso.");
      return QUESTIONS[body.question](store.latest().data ?? emptyData(), body.args ?? {}, dayOf(new Date()));
    } },

    // Com `par`, são as chaves da outra pessoa do casal: dela só entram os cartões.
    "POST /api/pluggy": { async run({ body }) {
      const place = body.par === true ? "pluggy-par" : "pluggy", old = store.get(place), text = (x) => String(x ?? "").trim();
      const items = (Array.isArray(body.items) ? body.items : []).map(text).filter(Boolean).slice(0, 30);
      // Dá para trocar só os bancos sem colar o segredo de novo.
      const keys = { clientId: text(body.clientId), clientSecret: text(body.clientSecret) || (old?.clientId === text(body.clientId) ? old.clientSecret : ""), items };
      if (!keys.clientId || !keys.clientSecret || !items.length) throw new Refusal(400, "Faltou preencher um dos códigos.");
      if (body.par === true && !store.get("pluggy")) throw new Refusal(409, "Ligue primeiro o seu Meu Pluggy.");
      const client = new PluggyClient(keys, fetcher);
      for (const id of items) await client.item(id);
      store.set(place, keys);
      return { result: await sync(), ...status() };
    } },

    "DELETE /api/pluggy": { run({ query }) {
      if (query.get("par")) {
        const gone = new Set(store.get("pluggy-par")?.items);
        store.set("pluggy-par", null);
        change((d) => {
          d.items = d.items.filter((i) => !gone.has(i.id));
          for (const a of d.accounts) if (gone.has(a.itemId)) delete a.itemId;
        });
        return status();
      }
      store.set("pluggy-par", null);
      store.set("pluggy", null);
      store.set("sync", null);
      change((d) => {
        d.items = [];
        for (const a of d.accounts) delete a.itemId;
      });
      return status();
    } },

    "POST /api/sync": { run: async () => ({ result: await sync(), ...status() }) },

    "GET /api/push": { kinds: ["web"], run: ({ session }) => ({ key: pushKeys().publicKey, on: devices().some((p) => p.session === session.hash) }) },
    "POST /api/push": { kinds: ["web"], async run({ body, session, host }) {
      const sub = readSubscription(body.subscription);
      if (!sub) throw new Refusal(400, "Este navegador não mandou um endereço de aviso que eu conheça.");
      const site = `${secure ? "https" : "http"}://${host}`;
      const r = await deliver(sub, { key: "ligado", title: "Avisos ligados", body: "Eu te chamo quando algo vencer ou o mês apertar.", to: "hoje" }, { keys: pushKeys(), site, fetcher });
      if (r !== "ok") throw new Refusal(502, "Não consegui mandar o aviso de teste. Tente de novo.");
      store.set("push", [...devices().filter((p) => p.session !== session.hash && p.endpoint !== sub.endpoint), { ...sub, site, session: session.hash }]);
      return { on: true };
    } },
    "DELETE /api/push": { kinds: ["web"], run({ session }) {
      store.set("push", devices().filter((p) => p.session !== session.hash));
      return { on: false };
    } },

    // Um código só para o Atalhos: serve para anotar gasto e para mais nada.
    "POST /api/chave-avisos": { run() {
      store.dropKind("aviso");
      return { token: store.addSession("aviso", "Atalhos") };
    } },
    "DELETE /api/chave-avisos": { run() {
      store.dropKind("aviso");
      return {};
    } },

    "POST /api/aviso": { kinds: ["aviso", "app", "web"], run({ body }) {
      const text = (x) => (typeof x === "string" ? x.trim().slice(0, 1000) : "");
      // O iPhone manda de novo quando não sabe se chegou. O código faz valer uma vez só.
      const at = noticeTime(body.quando), id = /^[\w-]{8,64}$/.test(body.id ?? "") ? body.id : null;
      let t = null;
      if (text(body.valor)) {
        const amount = parseLoose(text(body.valor));
        if (!amount) throw new Refusal(400, "Não entendi o valor da compra.");
        change((d) => { t = registerPurchase(d, amount, text(body.loja) || "Compra", text(body.cartao) || null, at, id); });
      } else {
        // Alguns bancos dizem "Compra aprovada" só no título.
        const notice = [text(body.titulo), text(body.texto)].filter(Boolean).join(": ");
        if (!notice) throw new Refusal(400, "Faltou o texto do aviso.");
        change((d) => { t = registerNotice(d, notice, at, id); });
      }
      return { anotado: !!t };
    } },

    // Um código só para o script do Gmail: serve para mandar fatura e para mais nada.
    "POST /api/chave-faturas": { run() {
      store.dropKind("fatura");
      store.set("faturas-script", null);
      return { token: store.addSession("fatura", "Gmail"), ...status() };
    } },
    "DELETE /api/chave-faturas": { run() {
      store.dropKind("fatura");
      return status();
    } },

    // Do navegador volta o estado. Do app, a leitura inteira.
    "POST /api/assinaturas": { run({ body, session }) {
      changeBook(body);
      return session.kind === "app" ? { ...reading() } : status();
    } },

    "POST /api/fatura": { kinds: ["fatura"], run({ body }) {
      // O script avisa quando termina uma volta, até sem fatura nova. É assim que a tela sabe que ele continua ligado.
      const count = (n) => (Number.isSafeInteger(n) && n >= 0 ? n : 0);
      if (body.fim === true) {
        store.set("faturas-script", { at: new Date().toISOString(), read: count(body.lidos), failed: count(body.falhas), receipts: body.recibos === true });
        return { nova: false };
      }
      if (Array.isArray(body.recibos)) {
        const b = book(), n = addReceipts(b, body.recibos);
        if (n) store.set("assinaturas", b);
        readRate();
        return { novos: n };
      }
      const f = readInvoice(body), list = store.get("faturas") ?? [];
      if (!f) throw new Refusal(400, "Não entendi esta fatura.");
      const added = addInvoice(list, store.get("faturas-contas") ?? {}, f);
      if (!added) return { nova: false };
      store.set("faturas", list);
      if (added.billId) change((d) => { useInvoice(d, list, added.billId); });
      return { nova: true };
    } },

    // Diz de que conta é a fatura, ou joga fora. As próximas do mesmo número já chegam ligadas.
    "POST /api/fatura/ligar": { run({ body }) {
      const list = store.get("faturas") ?? [], f = list.find((x) => x.id === body.id);
      if (!f) throw new Refusal(404, "Não achei esta fatura.");
      if (body.billId === null) f.skip = true;
      else {
        if (!store.latest().data?.bills.some((x) => x.id === body.billId)) throw new Refusal(409, "Essa conta ainda não foi gravada. Tente de novo.");
        linkInvoice(list, f, body.billId);
        if (f.number) store.set("faturas-contas", { ...store.get("faturas-contas"), [accountKey(f)]: body.billId });
        change((d) => { useInvoice(d, list, body.billId); });
      }
      store.set("faturas", list);
      return status();
    } },

    "GET /api/aparelhos": { run: ({ session }) => ({ list: store.sessions().map((s) => ({ id: s.hash.slice(0, 16), kind: s.kind, name: s.name, seen: s.seen, me: s.hash === session.hash })) }) },
    "DELETE /api/aparelhos": { run({ query }) {
      const s = store.sessions().find((x) => x.hash.slice(0, 16) === query.get("id"));
      if (s) store.dropSession(s.hash);
      return {};
    } },

    "POST /api/senha": { async run({ body, ip, sign }) {
      await checkPassword(body.old, ip);
      if (typeof body.password !== "string" || body.password.length < 10 || body.password.length > 200) throw new Refusal(400, "A senha precisa de pelo menos 10 caracteres.");
      store.set("password", await hash(body.password));
      store.dropAllSessions();
      return sign("web", "Navegador");
    } },

    "DELETE /api/tudo": { async run({ body, ip }) {
      await checkPassword(body.password, ip);
      store.erase();
      return {};
    } },
  };

  const COOKIE = secure ? "__Host-lastro" : "lastro";
  const cookie = (v, age) => `${COOKIE}=${v}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${age}${secure ? "; Secure" : ""}`;

  async function readBody(req) {
    const chunks = [];
    let size = 0;
    for await (const c of req) {
      size += c.length;
      if (size > MAX_BODY) throw new Refusal(413, "Arquivo grande demais.");
      chunks.push(c);
    }
    if (!size) return {};
    try {
      const b = JSON.parse(Buffer.concat(chunks));
      if (b && typeof b === "object") return b;
    } catch { /* cai no erro abaixo */ }
    throw new Refusal(400, "Não entendi o pedido.");
  }

  async function api(req, res, url) {
    const route = routes[`${req.method} ${url.pathname}`];
    if (!route) throw new Refusal(404, "Não existe.");
    const bearer = /^Bearer (.+)$/.exec(req.headers.authorization ?? "")?.[1];
    const fromCookie = (req.headers.cookie ?? "").split(/;\s*/).find((c) => c.startsWith(`${COOKIE}=`))?.slice(COOKIE.length + 1);
    // O cabeçalho próprio impede que outro site mande pedidos com o seu cookie.
    if (!bearer && req.method !== "GET" && req.headers["x-lastro"] !== "1") throw new Refusal(403, "Pedido recusado.");
    const session = store.session(bearer ?? fromCookie);
    if (!route.open && !(session && (route.kinds ?? ["web", "app"]).includes(session.kind))) throw new Refusal(401, "Entre de novo.");
    // O Railway põe o endereço de quem chamou neste cabeçalho.
    const ip = req.headers["x-real-ip"] ?? req.socket.remoteAddress;
    const out = await route.run({
      session, ip, host: req.headers.host, query: url.searchParams, body: await readBody(req),
      sign(kind, name) {
        res.setHeader("set-cookie", cookie(store.addSession(kind, name), 180 * 86_400));
        return status();
      },
      clear: () => res.setHeader("set-cookie", cookie("", 0)),
    });
    send(req, res, 200, Buffer.from(JSON.stringify(out)), "application/json", { "cache-control": "no-store" });
  }

  function send(req, res, code, body, type, headers = {}, gzip = body.length > 2000 ? gzipSync(body) : null) {
    const zip = gzip && /\bgzip\b/.test(req.headers["accept-encoding"] ?? "");
    res.writeHead(code, { "content-type": type, "content-length": (zip ? gzip : body).length, vary: "accept-encoding", ...(zip && { "content-encoding": "gzip" }), ...headers });
    res.end(req.method === "HEAD" ? undefined : zip ? gzip : body);
  }

  const http = createServer(async (req, res) => {
    for (const [k, v] of Object.entries(HEADERS)) res.setHeader(k, v);
    try {
      const url = new URL(req.url, "http://lastro");
      if (url.pathname === "/saude") return send(req, res, 200, Buffer.from("ok"), "text/plain");
      if (url.pathname.startsWith("/api/")) return await api(req, res, url);
      if (req.method !== "GET" && req.method !== "HEAD") throw new Refusal(405, "Não existe.");
      const f = files.get(url.pathname === "/" ? "/index.html" : url.pathname);
      if (!f) throw new Refusal(404, "Não existe.");
      if (req.headers["if-none-match"] === f.etag) return res.writeHead(304, { etag: f.etag }).end();
      return send(req, res, 200, f.body, f.type, { etag: f.etag, "cache-control": f.type === "font/ttf" ? "public, max-age=2592000" : "no-cache" }, f.gzip);
    } catch (e) {
      const known = e instanceof Refusal || e instanceof PluggyError || e instanceof Problem;
      if (!known) console.error(req.method, req.url?.split("?")[0], e.stack);
      if (res.headersSent) return res.destroy();
      return send(req, res, e instanceof Refusal ? e.status : e instanceof Problem ? 400 : known ? 502 : 500, Buffer.from(JSON.stringify({ error: known ? e.message : "Algo deu errado aqui. Tente de novo." })), "application/json");
    }
  });
  http.tell = tellOnce;
  http.on("close", () => {
    clearInterval(timer);
    store.close();
  });
  return http;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const { LASTRO_SECRET, LASTRO_CODE, DATA_DIR = "./dados", PORT = "3000", LASTRO_INSECURE } = process.env;
  const app = createLastro({ dir: DATA_DIR, secret: LASTRO_SECRET, code: LASTRO_CODE, secure: LASTRO_INSECURE !== "1" });
  app.listen(Number(PORT), () => console.log(`Lastro na porta ${PORT}`));
  for (const s of ["SIGTERM", "SIGINT"]) process.on(s, () => { app.close(() => process.exit(0)); app.closeIdleConnections(); });
}
