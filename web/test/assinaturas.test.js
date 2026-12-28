import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";
import vm from "node:vm";
import { shortName, subId, subscriptions } from "../public/assinaturas.js";
import { makeScript } from "../public/gmail-script.js";
import { Engine, emptyData, ingest, rule, stamp } from "../public/kit.js";
import { outlook, rhythm, week } from "../public/previsao.js";
import { addReceipts, readReceipt } from "../recibos.js";
import { createLastro } from "../server.js";
import { google } from "./google.js";

// Todos os e-mails daqui são inventados.

const APPLE = "no_reply@email.apple.com", PASS = "mx.google.com; dkim=pass; dmarc=pass (p=REJECT)";
const mail = ({ from, subject, html, at = "2027-01-05T17:00:00Z", auth = PASS }) => ({ internalDate: String(Date.parse(at)), payload: { mimeType: "text/html", headers: [{ name: "From", value: `Loja <${from}>` }, { name: "Subject", value: subject }, { name: "Authentication-Results", value: auth }], body: { data: Buffer.from(html).toString("base64url") } } });
const item = (app, plan, renews, price) => `<table><tr><td><img></td><td><p>${app}</p><p>${plan}<br/></p><p>Renova‑se em ${renews}<br/></p></td><td><p>R$&nbsp;${price}<br/></p></td></tr></table>`;
const receipt = (items, day = "5 de janeiro de 2027") => `<style>a{b:c}</style><div><h1>Recibo</h1></div><p>${day}</p><div><p>ID do pedido:</p><p>ABC123</p></div><div><p>Conta Apple:</p><p>ana@exemplo.com</p></div>${items}<h2>Cobrança</h2><p>Ana</p><p>01000-000</p><p>Mastercard •••• 1111 (Apple Pay)</p><p>R$ 99,99</p>`;

function run(messages) {
  const sent = [], ctx = vm.createContext({ console: { log() {} }, Date,
    Gmail: { Users: { Messages: { list: (_, o) => (o.q.startsWith("from:no_reply") ? { messages: messages.map((_, i) => ({ id: `msg${i}` })) } : {}), get: (_, id) => messages[Number(id.slice(3))] } } },
    ...google().api, Utilities: { sleep() {}, base64DecodeWebSafe: (s) => [...Buffer.from(s, "base64url")], newBlob: (b) => ({ getDataAsString: (c) => new TextDecoder(c).decode(Uint8Array.from(b)) }) },
    UrlFetchApp: { fetch(_, o) { sent.push(JSON.parse(o.payload)); return { getResponseCode: () => 200, getContentText: () => "{}" }; } } });
  vm.runInContext(makeScript({ url: "https://l.exemplo/api/fatura", token: "t", senders: [], receipts: true }), ctx);
  vm.runInContext("varrer({ dias: 400, busca: 0, antes: 0 }, false)", ctx);
  return JSON.parse(JSON.stringify(sent.flatMap((x) => x.recibos)));
}
const pick = (r) => [r.evento, r.nome, r.valor, r.moeda, r.renova ?? null, r.periodo ?? null, r.cartao];

test("o script lê recibo da Apple, com um ou mais itens", () => {
  const got = run([mail({ from: APPLE, subject: "Seu recibo da Apple.", html: receipt(item("Violão Fácil: Aulas", "Violão Pro</p><p>Mensal (mensal)", "5 de fevereiro de 2027", "19,90") + item("Nuvem Boa", "Plano Anual", "5 de janeiro de 2028", "1.249,90")) })]);
  assert.deepEqual(got.map(pick), [["cobrada", "Violão Fácil: Aulas", "19,90", "BRL", "2027-02-05", "mes", "1111"], ["cobrada", "Nuvem Boa", "1.249,90", "BRL", "2028-01-05", "ano", "1111"]]);
  assert.equal(got[0].dia, "2027-01-05");
  assert.equal(new Set(got.map((x) => x.id)).size, 2);
  assert.ok(!JSON.stringify(got).includes("exemplo.com"));
});

/** O Gmail com relógio e limite de mentira: 6.000 pontos por minuto, 6 minutos por volta. */
function slowGmail(count, { greedy = 0, offline = 0 } = {}) {
  const g = google(), T0 = Date.parse("2027-01-10T12:00:00Z"), sent = [], logs = [], spent = [], every = 6 * 3600;
  let now = T0, extra = greedy, down = offline, over = 0, began = 0, longest = 0;
  const inbox = Array.from({ length: count }, (_, i) => mail({ from: APPLE, subject: "Seu recibo da Apple.", html: receipt(item(`Serviço ${i}`, "Mensal", "5 de fevereiro de 2027", "9,90")), at: new Date(T0 - (i + 1) * every * 1000).toISOString() }));
  const charge = (n) => {
    now += 100;
    const used = spent.filter(([t]) => t > now - 60_000).reduce((a, [, x]) => a + x, 0);
    if (extra > 0 || used + n > 6000) { extra -= 1; over += 1; throw new Error("GoogleJsonResponseException: Falha na chamada de API para gmail.users.messages.get com o erro: Quota exceeded for quota metric 'Total Query Cost' and limit 'Units per minute per user'"); }
    spent.push([now, n]);
  };
  class Clock extends Date { static now() { return now; } }
  const list = (_, o) => {
    charge(5);
    if (!o.q.startsWith("from:no_reply")) return {};
    const before = Number(/before:(\d+)/.exec(o.q)?.[1] ?? Infinity), hits = inbox.map((m, i) => ({ id: `msg${i}`, at: Number(m.internalDate) / 1000 })).filter((x) => x.at < before), from = Number(o.pageToken ?? 0);
    return { messages: hits.slice(from, from + 100).map(({ id }) => ({ id })), nextPageToken: from + 100 < hits.length ? String(from + 100) : undefined };
  };
  const run = (name) => {
    now += 60_000;
    began = now;
    const ctx = vm.createContext({ console: { log: (x) => logs.push(x) }, Date: Clock, Gmail: { Users: { Messages: { list, get: (_, id) => { charge(60); return inbox[Number(id.slice(3))]; } } } }, ...g.api,
      Utilities: { sleep(ms) { now += ms; }, base64DecodeWebSafe: (s) => [...Buffer.from(s, "base64url")], newBlob: (b) => ({ getDataAsString: (c) => new TextDecoder(c).decode(Uint8Array.from(b)) }) },
      UrlFetchApp: { fetch(_, o) { now += 300; if (down > 0) { down -= 1; if (down % 2) return { getResponseCode: () => 502, getContentText: () => "" }; throw new Error("Exception: Endereço não disponível"); } sent.push(JSON.parse(o.payload)); return { getResponseCode: () => 200, getContentText: () => "{}" }; } } });
    vm.runInContext(makeScript({ url: "https://l.exemplo/api/fatura", token: "t", senders: [], receipts: true }), ctx);
    vm.runInContext(`${name}()`, ctx);
    longest = Math.max(longest, now - began);
  };
  return { run, logs, g, ids: () => new Set(sent.flatMap((x) => x.recibos ?? []).filter((x) => x.id).map((x) => x.id)), get over() { return over; }, get longest() { return longest; } };
}

test("o script respeita o limite do Gmail e continua os recibos antigos de onde parou", () => {
  const s = slowGmail(900);
  s.run("ligar");
  assert.equal(s.over, 0);
  assert.deepEqual(s.g.triggers.map((t) => t.getHandlerFunction()).sort(), ["continuar", "procurar"]);
  assert.ok(s.ids().size > 200 && s.ids().size < 900);
  let turns = 0;
  while (s.g.triggers.some((t) => t.getHandlerFunction() === "continuar") && turns < 10) { s.run("continuar"); turns += 1; }
  assert.equal(s.ids().size, 900);
  assert.ok(turns <= 4, `voltas: ${turns}`);
  assert.ok(s.longest < 330_000, `volta mais longa: ${s.longest}`);
  assert.deepEqual([s.g.triggers.length, s.g.props.size], [1, 0]);
  assert.match(s.logs.at(-1), /Já li todos/);
});

test("quando o Gmail recusa por limite, o script espera e tenta de novo", () => {
  const s = slowGmail(30, { greedy: 3 });
  s.run("ligar");
  assert.equal(s.over, 3);
  assert.equal(s.ids().size, 30);
  const stuck = slowGmail(30, { greedy: 1000 });
  assert.doesNotThrow(() => stuck.run("ligar"));
  assert.ok(stuck.g.props.has("recibos") && stuck.longest < 330_000);
});

test("quando o Lastro não responde por instantes, o script tenta de novo", () => {
  const s = slowGmail(30, { offline: 3 });
  assert.doesNotThrow(() => s.run("ligar"));
  assert.equal(s.ids().size, 30);
  const gone = slowGmail(30, { offline: 1000 });
  assert.throws(() => gone.run("ligar"), /não disponível|não respondeu/);
});

test("o script lê confirmação, cobrança recusada e Google Play", () => {
  const confirm = "<h1>Assinatura confirmada</h1><p>Olá, Ana,</p><tr><td>App</td><td>Violão Fácil: Aulas</td></tr><tr><td>Assinatura</td><td>Violão Pro</td></tr><tr><td>Oferta de assinatura</td><td>R$ 4,90 por 1 mês, a partir de 05/01/2027</td></tr><tr><td>Preço de renovação</td><td>R$ 19,90/mês, a partir de 05/02/2027</td></tr>";
  const problem = "<table><tr><td>Problema na cobrança</td></tr><tr><td>Nuvem Boa</td></tr><tr><td>Plano 1 TB</td></tr><tr><td>R$ 12,90/mês</td></tr><tr><td><br>Problema na cobrança</td></tr></table><p>Olá, Ana,</p>";
  const google = "<div>Data do pedido: 2 de jan. de 2027 10:00:00 BRT</div><table><tr><td>Item</td><td>Preço</td></tr></table><table><tr><td><span>Mapa Total (Mapa)</span> (de Mapa LLC)</td><td>R$ 23,90/mês</td></tr><tr><td>Forma de pagamento:</td><td>Visa-2222</td></tr></table>";
  assert.deepEqual(run([
    mail({ from: APPLE, subject: "Sua assinatura foi confirmada", html: confirm }), mail({ from: APPLE, subject: "Problema na cobrança", html: problem }), mail({ from: "googleplay-noreply@google.com", subject: "Seu recibo de pedido do Google Play", html: google }),
  ]).map(pick), [["confirmada", "Violão Fácil: Aulas", "19,90", "BRL", "2027-02-05", "mes", ""], ["recusada", "Nuvem Boa", "12,90", "BRL", null, "mes", ""], ["cobrada", "Mapa Total (Mapa)", "23,90", "BRL", null, "mes", "2222"]]);
});

test("o script lê a Stripe, em inglês e em português, e deixa compra avulsa de fora", () => {
  const paid = (more, lines) => `<td>Receipt from Barco Corp</td><td>$41.30</td><td>Paid on January 9, 2027</td><td>with <img> - 3333</td>${lines}<td>Amount paid $41.30</td>${more}`, s = "invoice+statements+acct_1@stripe.com";
  const got = run([
    mail({ from: s, subject: "Your receipt from Barco Corp #2961-8888", html: paid("<p>Charged R$236,50 using 1 USD = 5.7264 BRL</p>", "<td>Dec 9, 2026–Jan 9, 2027</td><td>Uso</td><td>Jan 9–Feb 9, 2027</td>") }),
    mail({ from: "invoice+statements@vela.exemplo", subject: "Seu recibo de Vela Inc. nº #1", html: "<p>US$ 120,00</p><p>Pago em 9 de janeiro de 2027</p><p>com - 3333</p><p>9 de jan. de 2027 – 9 de jan. de 2028</p>" }),
    mail({ from: s, subject: "Your receipt from Barco Corp #2", html: paid("", "<td>Créditos</td>") }),
    mail({ from: "failed-payments+acct_1@stripe.com", subject: "R$59.97 payment to Remo Technologies, LLC was unsuccessful again", html: "<p>Não deu</p>" }),
    mail({ from: "failed-payments@vela.exemplo", subject: "$80.10 payment to Vela Inc. was unsuccessful", html: "<p>We were unable to charge your Visa ending in 4444 for your subscription.</p>" }),
    mail({ from: s, subject: "Your receipt from Barco Corp #3", html: paid("", "<td>Jan 9–Feb 9, 2027</td>"), auth: "mx.google.com; dmarc=fail" }),
  ]);
  assert.deepEqual(got.map(pick), [["cobrada", "Barco Corp", "41.30", "USD", "2027-02-09", "mes", "3333"], ["cobrada", "Vela Inc.", "120,00", "USD", "2028-01-09", "ano", "3333"], ["recusada", "Remo Technologies, LLC", "59.97", "BRL", null, null, ""], ["recusada", "Vela Inc.", "80.10", "USD", null, null, "4444"]]);
  assert.deepEqual([got[0].dia, got[0].reais], ["2027-01-09", "236,50"]);
});

// MARK: A lista

const NOW = new Date("2027-01-12T15:00:00Z");
const r = (nome, valor, dia, more = {}) => ({ id: `${nome}-${dia}`.replace(/\W/g, "-"), de: "apple", evento: "cobrada", nome, valor, moeda: "BRL", dia, data: `${dia}T15:00:00Z`, periodo: "mes", cartao: "1111", ...more });
const bookOf = (list, more = {}) => { const b = { receipts: [], manual: [], off: {}, rate: null, ...more }; addReceipts(b, list, NOW); return b; };
function home() {
  const d = emptyData();
  Object.assign(d.settings, { onboarded: true, anchorIncomeId: "a" });
  const income = (id, name, day, amount) => ({ id, name, amount, rule: rule.day(day), matchers: [name.toUpperCase()], tolerance: 20, enabled: true, extras: {} });
  d.incomes = [income("a", "Loja", 1, 500000), income("b", "Bico", 20, 100000)];
  const bill = (id, more) => ({ id, name: id, category: "casa", amount: 30000, matchers: [id.toUpperCase()], marks: {}, incomeId: "a", ...more });
  d.bills = [bill("aluguel", { dueDay: 15 }), bill("faxina", { incomeId: "b" })];
  d.limits = { mercado: 60000, servicos: 5000 };
  d.accounts = [{ id: "c", name: "Conta", kind: "conta", balance: 300000, balanceAt: stamp(NOW) }];
  ingest(d, [{ day: "2027-01-01", amount: 500000, raw: "PIX RECEBIDO LOJA", source: "banco", providerId: "1" }, { day: "2027-01-06", amount: -24000, raw: "SUPERMERCADO BOM", source: "banco", providerId: "2" }]);
  return d;
}
const see = (list, more, d = home()) => subscriptions(new Engine(d, "2027-01-12"), bookOf(list, more));

test("recibo incompleto não entra, e o mesmo não entra duas vezes", () => {
  assert.equal(readReceipt(r("Som", "10,00", "2027-01-05"), NOW).amount, 1000);
  for (const bad of [{ nome: "" }, { valor: "x" }, { de: "outro" }, { evento: "?" }, { moeda: "EUR" }, { data: "" }, { id: "<b>" }]) assert.equal(readReceipt(r("Som", "10,00", "2027-01-05", bad), NOW), null, JSON.stringify(bad));
  const b = bookOf([r("Som", "10,00", "2027-01-05"), r("Som", "10,00", "2027-01-05")]);
  assert.equal(b.receipts.length, 1);
  assert.equal(addReceipts(b, [r("Som", "10,00", "2027-01-05"), null, 3], NOW), 0);
});

test("o mesmo serviço junta, mesmo com nome diferente", () => {
  assert.equal(subId("Violão Fácil: Aulas"), subId("Violão Fácil Pro"));
  assert.equal(subId("Remo Technologies, LLC"), "remo");
  assert.equal(subId("Premium"), "premium");
  assert.equal(shortName("Mapa - Rotas e ruas"), "Mapa");
});

test("cada mês diz o que já saiu e o que ainda sai", () => {
  const s = see([r("Som", "10,00", "2027-01-05", { renova: "2027-02-05" }), r("Som", "9,00", "2026-12-05"), r("Filme", "30,00", "2026-12-31", { renova: "2027-01-31" }), r("Site", "100,00", "2026-03-20", { periodo: "ano" })]);
  const [dec, jan, feb] = s.months.slice(s.now - 1, s.now + 2);
  assert.deepEqual([dec.label, dec.total, jan.label, jan.total, feb.label, feb.total], ["Saiu em dezembro", 3900, "Ainda sai em janeiro", 3000, "Sai em fevereiro", 4000]);
  assert.deepEqual(jan.items.map((x) => [x.sub, x.day, x.state]), [["som", "2027-01-05", "cobrada"], ["filme", "2027-01-31", "prevista"]]);
  // Dia 31 vira 28 em fevereiro e volta a ser 31 em março.
  assert.deepEqual([1, 2].map((n) => s.months[s.now + n].items.find((x) => x.sub === "filme").day), ["2027-02-28", "2027-03-31"]);
  assert.deepEqual([s.perMonth, s.perYear, s.yearly], [4000, 58000, ["site"]]);
  assert.equal(s.list.find((x) => x.id === "som").note, "Subiu");
  assert.equal(s.limitText, null ?? "Seu limite de serviços é R$ 50.");
  assert.equal(s.nextText, "A próxima é Filme, em 31/01.");
});

test("cobrança recusada sai da soma, e o pagamento depois resolve", () => {
  const fail = (day, more) => r("Remo", "59,97", day, { evento: "recusada", de: "stripe", cartao: "", ...more });
  let s = see([fail("2027-01-08"), fail("2027-01-10")]);
  assert.deepEqual([s.failed, s.perMonth], [[{ sub: "remo", off: false, text: "R$ 59,97, desde 8/01" }], 0]);
  s = see([fail("2027-01-08"), r("Remo", "59,97", "2027-01-11", { renova: "2027-02-08", de: "stripe" })]);
  assert.deepEqual([s.failed, s.perMonth, s.list[0].next], [[], 5997, "2027-02-08"]);
  // Aviso antes da renovação: continua no calendário, com o alerta.
  s = see([r("Remo", "59,97", "2026-12-20", { renova: "2027-01-20" }), fail("2027-01-10")]);
  assert.deepEqual([s.failed, s.list[0].note, s.left], [[], "Cartão com problema", 5997]);
  assert.equal(see([fail("2026-10-01")]).failed.length, 0);
  // Pagou atrasado o mês que já acabava, e a cobrança seguinte falhou com outro valor.
  s = see([r("Vela", "20,00", "2026-12-20", { renova: "2027-01-03", de: "stripe" }), r("Vela", "80,10", "2027-01-08", { evento: "recusada", de: "stripe", cartao: "4444" })]);
  assert.deepEqual([s.failed.map((f) => f.text), s.perMonth], [["R$ 80,10, desde 8/01"], 0]);
});

test("preço novo da confirmação vale antes do primeiro recibo dele", () => {
  const s = see([r("Som", "4,90", "2027-01-05"), r("Som", "19,90", "2027-01-05", { id: "conf", evento: "confirmada", renova: "2027-02-05" })]);
  assert.deepEqual([s.perMonth, s.months[s.now + 1].total, s.list[0].note], [1990, 1990, "Subiu"]);
});

test("dólar usa o real do recibo, a cotação, ou avisa que não sabe", () => {
  const usd = (day, more) => r("Barco", "20,00", day, { moeda: "USD", de: "stripe", ...more });
  assert.equal(see([usd("2027-01-02", { reais: "115,00" })]).perMonth, 11500);
  assert.equal(see([usd("2027-01-02")], { rate: { value: 5, day: "2027-01-12" } }).perMonth, 10350);
  const s = see([usd("2027-01-02")]);
  assert.deepEqual([s.perMonth, s.unknown, s.list[0].original, s.list[0].amount], [0, 1, "US$ 20,00", null]);
});

test("não uso mais tira do futuro, e uma cobrança nova traz de volta", () => {
  const list = [r("Som", "10,00", "2027-01-05"), r("Som", "10,00", "2026-12-05")];
  let s = see(list, { off: { som: "2027-01-06" } });
  assert.deepEqual([s.perMonth, s.list[0].state, s.months[s.now].items.length, s.months[s.now + 1].items.length], [0, "fora", 1, 0]);
  s = see(list, { off: { som: "2026-12-20" } });
  assert.deepEqual([s.perMonth, s.list[0].note], [1000, "Cobraram de novo"]);
});

test("o que se repete no banco entra sem repetir o recibo, e o anotado à mão também", () => {
  const d = home(), tx = (day, amount, raw, id) => ({ day, amount: -amount, raw, source: "banco", providerId: id });
  ingest(d, [tx("2026-12-09", 5000, "OPENAI", "3"), tx("2027-01-08", 5000, "OPENAI", "4"), tx("2027-01-06", 1000, "APPLE.COM/BILL", "5"), tx("2027-01-03", 700, "GOOGLE CLOUD", "6")]);
  const s = see([r("Som", "10,00", "2027-01-05")], { manual: [{ id: "m1", name: "Clube", amount: 2500, day: 31, since: "2026-12-01" }] }, d);
  assert.deepEqual(s.list.map((x) => x.id).sort(), ["clube", "openai", "som"]);
  assert.equal(s.list.find((x) => x.id === "openai").next, "2027-02-08");
  assert.deepEqual(s.months.slice(s.now - 1, s.now + 3).map((m) => m.items.find((x) => x.sub === "clube").day), ["2026-12-31", "2027-01-31", "2027-02-28", "2027-03-31"]);
  assert.equal(subscriptions(new Engine(home(), "2027-01-12")), null);
});

test("o nome que a pessoa dá vale no lugar do que veio na cobrança", () => {
  const d = home();
  ingest(d, ["2026-12-08", "2027-01-08"].map((day, i) => ({ day, amount: -1234, raw: "PIX AUTOMATICO EBANX", source: "banco", providerId: `e${i}` })));
  for (const t of d.transactions) if (t.amount === -1234) Object.assign(t, { category: "servicos", title: "EBANX" });
  const id = "ebanx 1234", one = (names) => see([], { names }, d).list.find((x) => x.id === id);
  assert.equal(one({}).name, "EBANX");
  const got = one({ [id]: "Spotify Duo" });
  assert.deepEqual([got.name, got.letter, got.color, got.facts.find((f) => f.name === "Nome na cobrança").value], ["Spotify Duo", "S", "#1a7f43", "EBANX"]);
});

// MARK: Hoje

test("a curva junta contas, entradas e o ritmo até o próximo salário", () => {
  const e = new Engine(home(), "2027-01-12"), o = outlook(e), day = (d) => o.days.find((x) => x.day === d);
  assert.equal(o.pace, 2000);
  assert.deepEqual([o.days[o.now].day, o.days[o.now].balance, o.days.at(-1).day, o.days.length], ["2027-01-12", 300000, "2027-01-31", 31]);
  assert.equal(day("2027-01-14").balance, 296000);
  assert.equal(day("2027-01-15").balance, 264000);
  assert.deepEqual([day("2027-01-20").note, day("2027-01-20").mark], ["Cai Bico, R$ 1.000. Sai faxina, R$ 300.", "entrada"]);
  assert.equal(o.end, 300000 - 30000 + 100000 - 30000 - 19 * 2000);
  assert.equal(o.days.at(-1).balance, o.end);
  assert.equal(o.insight, "Gastando R$ 20 por dia, como até agora, você chega no dia 1º com R$ 3.020.");
  assert.equal(o.whatIf[0].end, o.end - 20000);
  const last = outlook(new Engine(home(), "2027-01-31"));
  assert.equal(last.days.length - 1, last.now);
  const x = home(); x.accounts = [];
  assert.equal(outlook(new Engine(x, "2027-01-12")), null);
});

test("compras de uma semana cara não viram o ritmo do mês inteiro", () => {
  const d = home();
  ingest(d, [{ day: "2026-12-01", amount: 500000, raw: "PIX RECEBIDO LOJA", source: "banco", providerId: "3" }, { day: "2026-12-10", amount: -62000, raw: "SUPERMERCADO BOM", source: "banco", providerId: "4" },
    { day: "2027-01-07", amount: -240000, raw: "SUPERMERCADO BOM", source: "banco", providerId: "5" }]);
  const o = outlook(new Engine(d, "2027-01-12"));
  assert.equal(o.pace, 2000);
  assert.match(o.insight, /^Com seu gasto de costume, R\$ 20 por dia, você chega/);
});
test("o ritmo compara com a altura do mês, e a semana mostra cada dia", () => {
  const e = new Engine(home(), "2027-01-12"), k = rhythm(e);
  assert.deepEqual([k.spent, k.limit, k.ahead, k.strong], [24000, 65000, 1161, "R$ 12 abaixo"]);
  const w = week(e, see([r("Som", "10,00", "2026-12-14")]));
  assert.deepEqual(w.map((x) => x.items.map((i) => [i.name, i.amount])), [[], [], [["Som", -1000]], [["aluguel", -30000]], [], [], []]);
  assert.deepEqual([w[0].label, w[3].number], ["hoje", 15]);
});

// MARK: Servidor

const dir = mkdtempSync(join(tmpdir(), "lastro-s-"));
after(() => rmSync(dir, { recursive: true }));

test("recibos chegam pelo script, mudam pela tela e aparecem no app; as chaves do par trazem só cartão", async () => {
  const asked = [], reply = (o) => new Response(JSON.stringify(o)), bank = (who) => ({ [`/items/${who}`]: { id: who, connector: { name: `Banco ${who}` }, status: "UPDATED" },
    [`/accounts?itemId=${who}`]: { results: [{ id: `${who}-conta`, type: "BANK", name: "Conta", balance: who === "eu" ? 100 : 900 }, { id: `${who}-cartao`, type: "CREDIT", name: `Cartão ${who}`, number: "1111", balance: 0 }] } });
  const pages = { ...bank("eu"), ...bank("par") };
  const fetcher = async (url, o = {}) => {
    asked.push(url);
    if (url.includes("bcb.gov.br")) return reply([{ data: "12/01/2027", valor: "5.0000" }]);
    const path = url.replace("https://api.pluggy.ai", "");
    if (path === "/auth") return reply({ apiKey: JSON.parse(o.body).clientId });
    // Cada chave só enxerga o próprio banco.
    return pages[path] && path.includes(o.headers["x-api-key"]) ? reply(pages[path]) : new Response("{}", { status: 404 });
  };
  const app = createLastro({ dir, secret: "x".repeat(40), code: "A", secure: false, fetcher });
  await new Promise((ok) => app.listen(0, "127.0.0.1", ok));
  let cookie = "";
  const call = async (method, path, body, headers = { cookie, "x-lastro": "1" }) => {
    const x = await fetch(`http://127.0.0.1:${app.address().port}${path}`, { method, headers: { "content-type": "application/json", ...headers }, body: body && JSON.stringify(body) });
    cookie = x.headers.get("set-cookie")?.split(";")[0] ?? cookie;
    return { status: x.status, body: await x.json() };
  };
  try {
    await call("POST", "/api/criar", { code: "A", password: "uma senha comprida" });
    await call("PUT", "/api/dados", { base: 0, data: home() });
    const { token } = (await call("POST", "/api/chave-faturas")).body, bot = { authorization: `Bearer ${token}` };
    const now = new Date().toISOString(), one = { ...r("Barco", "20,00", now.slice(0, 10), { moeda: "USD", de: "stripe" }), data: now, dia: "" };
    assert.deepEqual((await call("POST", "/api/fatura", { recibos: [one, { nome: "x" }] }, bot)).body, { novos: 1 });
    assert.deepEqual((await call("POST", "/api/fatura", { recibos: [one] }, bot)).body, { novos: 0 });
    assert.equal((await call("POST", "/api/assinaturas", { acao: "parar", id: "barco" }, bot)).status, 401);
    await new Promise((ok) => setTimeout(ok, 20));
    let s = (await call("GET", "/api/estado")).body;
    assert.equal(s.book.rate.value, 5);
    assert.equal(asked.filter((u) => u.includes("bcb")).length, 1);
    assert.equal((await call("POST", "/api/assinaturas", { acao: "anotar", nome: "Clube", valor: "abc", dia: 3 })).status, 400);
    assert.equal((await call("POST", "/api/assinaturas", { acao: "anotar", nome: "Clube", valor: "25,00", dia: 3 })).body.book.manual[0].amount, 2500);
    const { token: phone } = (await call("POST", "/api/entrar", { password: "uma senha comprida", device: "iPhone" })).body, app1 = { authorization: `Bearer ${phone}` };
    const read = (await call("GET", "/api/app", undefined, app1)).body;
    assert.deepEqual(read.view.subs.list.map((x) => x.name).sort(), ["Barco", "Clube"]);
    assert.equal((await call("POST", "/api/assinaturas", { acao: "nomear", id: "barco", nome: " Barco  à vela " }, app1)).body.view.subs.list.find((x) => x.id === "barco").name, "Barco à vela");
    assert.deepEqual((await call("POST", "/api/assinaturas", { acao: "nomear", id: "barco", nome: "" })).body.book.names, {});
    const off = (await call("POST", "/api/assinaturas", { acao: "parar", id: "clube" }, app1)).body;
    assert.notEqual(off.mark, read.mark);
    assert.equal(off.view.subs.list.find((x) => x.id === "clube").state, "fora");
    assert.equal((await call("POST", "/api/assinaturas", { acao: "voltar", id: "clube" })).body.book.off.clube, undefined);

    const keys = (who, more) => call("POST", "/api/pluggy", { clientId: who, clientSecret: "s", items: [who], ...more });
    assert.equal((await keys("par", { par: true })).status, 409);
    await keys("eu");
    s = (await keys("par", { par: true })).body;
    assert.deepEqual([s.par, s.pluggy.items], [{ items: ["par"], clientId: "par" }, ["eu"]]);
    let d = (await call("GET", "/api/dados?rev=0")).body.data;
    assert.deepEqual(d.accounts.map((a) => a.id).sort(), ["eu-cartao", "eu-conta", "par-cartao"]);
    s = (await call("DELETE", "/api/pluggy?par=1")).body;
    assert.deepEqual([s.par, s.pluggy.clientId], [null, "eu"]);
    d = (await call("GET", "/api/dados?rev=0")).body.data;
    assert.deepEqual(d.items.map((i) => i.id), ["eu"]);
    await call("DELETE", "/api/tudo", { password: "uma senha comprida" });
    assert.deepEqual((await call("GET", "/api/estado")).body.book.receipts, []);
  } finally {
    await new Promise((ok) => { app.close(ok); app.closeAllConnections(); });
  }
});
