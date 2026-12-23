import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, test } from "node:test";
import { ACTIONS, Problem, applyPatch } from "../actions.js";
import { Engine, addDays, dayOf, emptyData, isOut, receive, rule } from "../public/kit.js";
import { createLastro } from "../server.js";
import { Store } from "../store.js";
import { FILE, example } from "../tools/exemplo.js";
import { makeView } from "../view.js";

const golden = JSON.parse(readFileSync(new URL("./golden.json", import.meta.url)));
const demo = () => structuredClone(golden.cases[0].data), TODAY = golden.cases[0].today;
const dir = mkdtempSync(join(tmpdir(), "lastro-app-"));
let app, root, key;

async function call(method, path, body) {
  const r = await fetch(root + path, { method, headers: { "content-type": "application/json", "x-lastro": "1", ...(key && { authorization: `Bearer ${key}` }) }, body: body && JSON.stringify(body) });
  return { status: r.status, body: await r.json() };
}
const change = async (body) => (await call("POST", "/api/app/mudar", body)).body;
const ask = async (question, args) => (await call("POST", "/api/app/perguntar", { question, args })).body;

before(async () => {
  app = createLastro({ dir, secret: "x".repeat(40), code: "ABC-123", secure: false });
  await new Promise((r) => app.listen(0, "127.0.0.1", r));
  root = `http://127.0.0.1:${app.address().port}`;
  await call("POST", "/api/criar", { code: "abc-123", password: "uma senha comprida" });
  assert.equal((await call("GET", "/api/app")).status, 401);
  key = (await call("POST", "/api/entrar", { password: "uma senha comprida", device: "iPhone" })).body.token;
});
after(async () => { await new Promise((r) => { app.close(r); app.closeAllConnections(); }); rmSync(dir, { recursive: true }); });

// MARK: As contas

test("a leitura diz o mesmo que as contas da web", () => {
  for (const { data, today } of golden.cases) {
    const v = makeView(data, today), e = new Engine(data, today), c = v.cycles[v.now].key;
    assert.equal(c, e.current.key);
    assert.deepEqual(v.safe, e.safe);
    assert.equal(v.balance, e.balance);
    assert.deepEqual(v.questions, e.questions.map((t) => t.id));
    for (const o of [0, 1, 2]) assert.deepEqual(v.months[e.cycle(o).key].forecast, e.forecast(e.cycle(o)));
    for (const b of data.bills) assert.equal(v.months[c].bills[b.id].state, e.state(b, e.current).kind);
    assert.deepEqual(v.alerts, e.alerts);
    assert.equal(v.advice.length, e.advice.length);
  }
});

test("a leitura não leva nulo: o app não espera por ele", () => {
  const nulls = (x, path) => (x === null ? [path] : typeof x === "object" ? Object.entries(x).flatMap(([k, v]) => nulls(v, `${path}.${k}`)) : []);
  for (const { data, today } of golden.cases) assert.deepEqual(nulls(JSON.parse(JSON.stringify(makeView(data, today))), "view"), []);
});

/** Os aparelhos com um app antigo contam com estes campos. Pode acrescentar, nunca tirar. */
test("nenhum campo some da leitura", () => {
  const v = makeView(golden.cases[3].data, golden.cases[3].today), month = v.months[v.cycles[v.now].key], has = (o, keys) => { for (const k of keys.split(" ")) assert.ok(k in o, k); };
  has(v, "today now withData daysToNext cycles months safe balance limitsTotal limitsActive flexAverage averages suggested questions understood nextMonthsText pending lastPaid raised tabs due drift unclaimed invoices unlinked alerts advice paydays reminders news pay");
  has(v.pay, "now waiting soon loose later paid");
  has([...v.pay.now, ...v.pay.later.flatMap((g) => g.list), ...v.pay.soon][0], "bill month amount note ready waits withAmount");
  has(v.cycles[0], "key start end year month received");
  has(month, "income received flexSpent forecast spent sent pix lines balances bills incomes");
  has(month.forecast, "income bills limits extras left");
  has(month.lines[0], "category spent reference isLimit over progress");
  has(Object.values(month.bills)[0], "state amount listed");
  has(Object.values(month.incomes)[0], "amount payday received");
  has(v.safe, "perDay reason openBills");
  has(v.tabs.bia, "items sent total left from months difference");
  has(v.tabs.bia.items[0], "id done left");
  has(Object.values(v.invoices)[0], "closes due purchases total committed");
  has(Object.values(v.due)[0], "cycle amount gap");
  has(v.unclaimed[0], "pattern list total");
  has(v.reminders[0], "id title body at");
});

test("abre sem nenhum dado", () => {
  const v = makeView(emptyData(), TODAY);
  assert.equal(v.safe.perDay, 0);
  assert.ok(v.cycles.length > v.now + 1);
});

test("as horas saem sem milésimos, como o iPhone lê", () => {
  for (const { data, today } of golden.cases) for (const r of makeView(data, today).reminders) for (const at of r.at) assert.match(at, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
});

test("o exemplo do app está em dia", () => {
  assert.equal(readFileSync(FILE, "utf8"), example(), "Rode node tools/exemplo.js");
});

// MARK: Mudanças de campo

test("muda só o que veio e guarda o que o app não conhece", () => {
  const d = demo();
  d.bills[0].novidade = 1;
  applyPatch(d, [
    { path: ["bills", d.bills[0].id, "amount"], value: 5 }, { path: ["bills", d.bills[0].id, "marks", "2027-01"], value: "paid" },
    { path: ["bills", "luz"] }, { path: ["cards"], add: { id: "novo", name: "Novo", matchers: [] } }, { path: ["limits", "mercado"], value: 100 },
    { path: ["bills", "apagada", "amount"], value: 9 },
  ]);
  assert.deepEqual([d.bills[0].amount, d.bills[0].marks["2027-01"], d.bills[0].novidade], [5, "paid", 1]);
  assert.ok(!d.bills.some((b) => b.id === "luz") && !d.bills.some((b) => b.id === "apagada"));
  assert.equal(d.cards.at(-1).id, "novo");
  assert.equal(d.limits.mercado, 100);
});

test("recusa caminho estranho", () => {
  for (const p of [null, [{ path: [] }], [{ path: ["__proto__", "x"], value: 1 }], [{ path: ["bills"], add: { name: "sem id" } }], [{ path: [1], value: 1 }]]) assert.throws(() => applyPatch(demo(), p), Problem);
  assert.equal({}.x, undefined);
});

test("extrato entra pela conta ou pelo cartão, e arquivo do Lastro troca tudo", () => {
  const d = demo(), csv = "data;descricao;valor\n20/12/2026;LOJA NOVA;-10,00\n";
  assert.deepEqual(ACTIONS.importar(d, { text: csv }), { added: 1 });
  assert.deepEqual(ACTIONS.importar(d, { text: csv }), { added: 0 });
  assert.throws(() => ACTIONS.importar(d, { text: "nada" }), Problem);
  assert.throws(() => ACTIONS.trocar(d, { text: csv }), Problem);
  ACTIONS.trocar(d, { text: JSON.stringify(demo()), start: true });
  assert.equal(d.settings.onboarded, false);
  assert.equal(d.transactions.length, demo().transactions.length);
});

// MARK: Pelo servidor

test("começa vazio, muda e devolve as contas novas", async () => {
  const empty = (await call("GET", "/api/app")).body;
  assert.equal(empty.rev, 0);
  assert.equal(empty.data.settings.onboarded, false);
  assert.deepEqual(empty.banks, { on: false, error: null });
  const r = await change({ action: "trocar", args: { text: JSON.stringify(demo()) } });
  assert.deepEqual([r.before, r.rev], [0, 1]);
  assert.ok(r.view.months && r.mark !== empty.mark);
  const same = (await call("GET", `/api/app?marca=${encodeURIComponent(r.mark)}`)).body;
  assert.deepEqual(Object.keys(same).sort(), ["banks", "mark"]);
});

test("mudança que estragaria os dados não entra", async () => {
  const was = (await call("GET", "/api/app")).body.rev;
  for (const patch of [[{ path: ["transactions"], value: "nada" }], [{ path: ["bills"], value: 3 }]]) assert.ok((await call("POST", "/api/app/mudar", { patch })).status >= 400);
  assert.equal((await call("POST", "/api/app/mudar", { action: "toString" })).status, 400);
  assert.equal((await call("GET", "/api/app")).body.rev, was);
});

test("desfaz só aquela mudança", async () => {
  const one = await change({ patch: [{ path: ["bills", "luz", "amount"], value: 1 }] });
  await change({ patch: [{ path: ["bills", "agua", "amount"], value: 2 }] });
  const r = (await call("POST", "/api/app/desfazer", { before: one.before, after: one.rev })).body, amount = (id) => r.data.bills.find((b) => b.id === id).amount;
  assert.deepEqual([amount("luz"), amount("agua")], [demo().bills.find((b) => b.id === "luz").amount, 2]);
  assert.equal((await call("POST", "/api/app/desfazer", { before: 900, after: 901 })).status, 410);
});

test("responde, recebe e reconhece com as regras do servidor", async () => {
  const q = (await call("GET", "/api/app")).body, id = q.view.questions[0];
  const r = await change({ action: "responder", args: { id, category: "lazer", remember: false } });
  assert.ok(!r.view.questions.includes(id));
  const got = await change({ action: "recebi", args: { amount: 12_345, name: "Venda", day: dayOf(new Date()) } });
  assert.equal(got.data.transactions.filter((t) => t.amount === 12_345).length, 1);
  assert.equal((await ask("recebi", { amount: 12_345, day: dayOf(new Date()) })).noted.same, true);
  const income = { id: "x", name: "Venda", amount: 0, rule: { day: { _0: 5 } }, matchers: ["NINGUEM"], tolerance: 0, enabled: true, extras: {}, variable: true };
  assert.ok((await change({ patch: [{ path: ["incomes"], add: income }], action: "reconhecer", args: { id: "x" } })).data.incomes.some((i) => i.id === "x"));
});

test("perguntas não gravam nada", async () => {
  const was = (await call("GET", "/api/app")).body.rev;
  const p = await ask("comprar", { amount: 90_000, times: 3 });
  assert.equal(p.installment, 30_000);
  assert.equal(typeof p.months[0].cycle, "string");
  assert.equal((await ask("aviso", { text: "Compra aprovada no débito: R$ 72,57 em IFD*CANTINA DA PRACA" })).notice.category, "delivery");
  assert.deepEqual(await ask("aviso", { text: "Seu código é 1234" }), { notice: null });
  assert.equal((await ask("compras", { text: "Geladeira 3/10 249,90", month: "2027-01" })).items[0].count, 10);
  assert.equal((await ask("arquivo", { text: JSON.stringify(demo()) })).kind, "lastro");
  assert.equal((await call("POST", "/api/app/perguntar", { question: "comprar", args: { amount: "x", times: 1 } })).status, 400);
  assert.equal((await call("GET", "/api/app")).body.rev, was);
});

test("o mesmo aviso mandado duas vezes vale uma, no dia em que chegou", async () => {
  const yesterday = new Date(Date.now() - 86_400_000), body = { id: "aviso-de-teste-1", quando: yesterday.toISOString(), texto: "Compra aprovada: R$ 43,21 em LOJA DA ESQUINA" };
  assert.deepEqual((await call("POST", "/api/aviso", body)).body, { anotado: true });
  assert.deepEqual((await call("POST", "/api/aviso", body)).body, { anotado: false });
  const buy = { id: "aviso-de-teste-2", quando: "2001-01-01T00:00:00Z", valor: "R$ 9,87", loja: "Banca" };
  await call("POST", "/api/aviso", buy);
  await call("POST", "/api/aviso", buy);
  const { data } = (await call("GET", "/api/app")).body, days = (v) => data.transactions.filter((t) => t.amount === v).map((t) => t.day);
  assert.deepEqual(days(-4321), [addDays(dayOf(new Date()), -1)]);
  assert.deepEqual(days(-987), [dayOf(new Date())]);
});

test("a tela de pagar chega pronta, e pagar anota a saída", async () => {
  const d = demo(), today = dayOf(new Date()), id = "conta-pix";
  d.bills.push({ id, name: "Bia", category: "familia", amount: 5000, matchers: ["BIA"], marks: {}, pix: "bia@exemplo.com" });
  const { rev } = (await call("GET", "/api/app")).body;
  assert.equal((await call("PUT", "/api/dados", { base: rev, data: d })).status, 200);
  const find = (v) => [...v.pay.now, ...v.pay.later.flatMap((g) => g.list)].find((x) => x.bill === id), x = find((await call("GET", "/api/app")).body.view);
  assert.ok(x.ready && x.withAmount && x.code.includes("540550.00"));
  const other = (await ask("pix", { code: x.code, amount: 7000 })).code;
  assert.ok(other.includes("540570.00") && other.includes("bia@exemplo.com") && other.includes("BIA"));
  assert.equal((await ask("pix", { code: "nada", amount: 7000 })).code, null);
  assert.deepEqual((await ask("chave", { text: "bia@exemplo.com" })).options.map((o) => o.kind), ["chave"]);
  assert.deepEqual((await ask("chave", { text: "nada" })).options, []);
  assert.ok((await change({ action: "pagar", args: { billId: id, month: x.month, amount: -1, day: today } })).error);
  const r = await change({ action: "pagar", args: { billId: id, month: x.month, amount: 7000, day: today } });
  assert.equal(find(r.view), undefined);
  assert.equal(r.view.pay.paid.find((p) => p.bill === id).amount, 7000);
});

test("a fatura do e-mail entra na leitura com o código dela, e avisa uma vez", () => {
  const d = demo(), e = new Engine(d, TODAY), b = e.open(e.next)[0], due = addDays(e.next.start, 5);
  const f = { id: "f1", billId: b.id, amount: 11840, due, sent: TODAY, code: "12345678901234567890123456789012345678901234567", payee: "Empresa" };
  const v = makeView(d, TODAY, { invoices: [f, { ...f, id: "f2", billId: undefined }], mail: {} });
  assert.equal(v.pay.loose, 1);
  assert.equal(v.news.filter((n) => n.key.endsWith("fatura-f1")).length, 1);
  assert.equal(v.news.filter((n) => n.key.endsWith("fatura-f2")).length, 0);
  const x = v.pay.soon.find((p) => p.bill === b.id);
  assert.deepEqual([x.amount, x.code, x.kind, x.withAmount], [f.amount, f.code, "boleto", false]);
});

test("a marca que o app manda vira a saída do dinheiro", async () => {
  const d = demo(), id = "conta-marca";
  d.bills.push({ id, name: "Bia", category: "familia", amount: 5000, matchers: ["BIA"], marks: {} });
  const { rev } = (await call("GET", "/api/app")).body;
  await call("PUT", "/api/dados", { base: rev, data: d });
  const was = (await call("GET", "/api/app")).body.view, month = was.cycles[was.now].key;
  const r = await change({ patch: [{ path: ["bills", id, "marks", month], value: "paid" }] });
  assert.equal(r.view.balance, was.balance - 5000);
  assert.equal(r.view.months[month].bills[id].state, "paid");
  const back = (await call("POST", "/api/app/desfazer", { before: r.before, after: r.rev })).body;
  assert.deepEqual([back.view.balance, back.view.months[month].bills[id].state], [was.balance, "open"]);
});

test("acerta uma vez o que foi marcado antes de a marca descontar", () => {
  const place = mkdtempSync(join(tmpdir(), "lastro-marcas-")), secret = "y".repeat(40), today = dayOf(new Date()), now = Date.now();
  const d = emptyData(), bill = (id) => ({ id, name: id, category: "casa", amount: 5000, matchers: [], marks: {} });
  d.incomes = [{ id: "a", name: "Salário", amount: 900_000, rule: rule.day(Number(today.slice(8))), matchers: ["LOJA"], tolerance: 20, enabled: true, extras: {} }];
  d.settings.anchorIncomeId = "a";
  d.accounts = [{ id: "c", name: "Conta", kind: "conta", balance: 1000, balanceAt: new Date(now - 3 * 86_400_000).toISOString() }];
  d.bills = [bill("antiga"), bill("nova")];
  const store = new Store(place, secret), save = (ago) => store.save(d, new Date(now - ago));
  receive(d, { amount: 900_000, incomeId: "a", day: today, at: new Date(now - 4000) });
  const { key } = new Engine(d, today).current, salary = d.transactions;
  d.transactions = [];
  d.bills[0].marks[key] = "paid";
  save(5000);
  d.transactions = salary;
  save(4000);
  d.bills[1].marks[key] = "paid";
  save(3000);
  store.close();
  for (let i = 0; i < 2; i += 1) createLastro({ dir: place, secret, code: "ABC-123", secure: false }).emit("close");
  const after = new Store(place, secret), { data, rev } = after.latest();
  after.close();
  assert.equal(rev, 4);
  assert.deepEqual(data.transactions.filter(isOut).map((t) => [t.billId, t.amount, t.day]), [["nova", -5000, today]]);
  assert.deepEqual(data.bills.map((b) => b.marks[key]), ["paid", undefined]);
  rmSync(place, { recursive: true });
});
