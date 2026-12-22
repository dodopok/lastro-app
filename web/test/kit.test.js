import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import * as k from "../public/kit.js";

const golden = JSON.parse(readFileSync(new URL("../../Packages/LastroKit/Tests/LastroKitTests/golden.json", import.meta.url)));

export function snapshot(d, today) {
  const e = new k.Engine(d, today), out = [], add = (a, b) => out.push(`${a}=${b}`);
  for (const c of e.cycles) add("mes", `${c.key} ${c.start} ${c.end} ${c.received}`);
  add("saldo", e.balance);
  add("hoje", `${e.safe.perDay} ${e.safe.reason} ${e.safe.openBills} ${e.daysToNext}`);
  add("base", e.averageBase.map((c) => c.key));
  for (const c of e.withData) {
    add(`dias ${c.key}`, e.balances(c));
    add(`resumo ${c.key}`, `${e.flexSpent(c)} ${e.received(c)} ${e.open(c).map((b) => b.id)}`);
    for (const l of e.lines(c)) add(`linha ${c.key}`, `${l.category} ${l.spent} ${l.reference} ${l.isLimit}`);
  }
  for (const o of [0, 1, 2, 3]) {
    const c = e.cycle(o), f = e.forecast(c);
    add(`previsao ${c.key}`, `${f.income} ${f.bills} ${f.limits} ${f.extras} ${f.left}`);
    for (const i of d.incomes) add(`paga ${c.key}`, `${i.id} ${e.payday(i, c)} ${e.receivedFrom(i, c)}`);
  }
  for (const c of d.cards) {
    const i = e.invoice(c);
    if (i) add(`fatura ${c.id}`, `${i.closes} ${i.due} ${i.total} ${e.committed(c)}`);
  }
  for (const [v, n] of [[20_000, 1], [150_000, 3], [900_000, 12], [2_500_000, 10]]) {
    const p = e.canBuy(v, n);
    add(`compra ${v}x${n}`, `${p.verdict} ${p.installment} ${p.months.map((m) => m.with)}`);
  }
  for (const b of d.bills.filter((x) => x.items?.length)) {
    const t = e.tab(b);
    add(`parcelas ${b.id}`, `${t.left} ${t.end ?? "-"} ${t.from} ${t.total} ${t.difference} ${t.items.map((x) => x.done)} ${t.months.map((m) => m.amount)}`);
  }
  for (const o of [0, 1, 2, 3]) {
    const c = e.cycle(o);
    add(`paga com ${c.key}`, e.bills(c).map((b) => `${b.id}:${e.payer(b, c)?.id ?? "-"}`));
  }
  for (const o of [-1, 0, 1, 2]) {
    const c = e.cycle(o);
    add(`vence ${c.key}`, d.bills.map((b) => { const s = e.state(b, c); return `${b.id}:${e.dueDate(b, c) ?? "-"}:${s.kind === "paid" ? `paid ${s.amount} ${s.day ?? "-"}` : s.kind}`; }));
  }
  add("ficou", e.carried ? `${e.carried.cycle.key} ${e.carried.bills.map((b) => b.id)}` : "-");
  add("sem dono", e.unclaimed.map((u) => `${u.pattern} ${u.list.length} ${u.total}`));
  add("cai", d.incomes.map((i) => { const x = e.due(i); return `${i.id}:${x.cycle.key}:${x.amount}:${x.gap}`; }));
  add("mudou", d.incomes.map((i) => e.drift(i) ?? 0));
  for (const a of e.alerts) add("alerta", `${a.id} | ${a.title} | ${a.body}`);
  for (const a of e.advice) add("conselho", `${a.title} | ${a.body} | ${a.impact}`);
  add("cabe", [0, 1, 2, 3].map((o) => { const l = e.fitLimits(e.cycle(o)); return l ? k.FLEXIBLE.map((c) => l[c]).join(",") : "-"; }).join(" "));
  add("perguntas", `${e.questions.length} ${e.understood}`);
  return out;
}

export function replay(d) {
  const x = { ...structuredClone(d), transactions: [] };
  k.ingest(x, d.transactions.map((t) => ({ providerId: t.providerId, accountId: t.accountId, cardId: t.cardId, day: t.day, amount: t.amount, raw: t.raw,
    source: t.source, installment: t.installment, installments: t.installments, createdAt: t.createdAt })));
  const by = new Map(x.transactions.map((t) => [t.id, t]));
  const lines = x.transactions.map((t) => {
    const kind = k.questionKind(t), q = !kind || kind === "split" ? "-" : kind === "bill" ? `bill:${t.question.bill.billId}` : kind;
    return [t.providerId ?? "-", t.day, t.amount, t.title, t.category, t.billId ?? "-", t.incomeId ?? "-", k.labelKey(t.label) ?? "-", q, by.get(t.refundPairId)?.providerId ?? "-"].join("|");
  });
  return [lines, x.transactions.filter((t) => t.question).length];
}

for (const c of golden.cases) {
  test(`mesmas contas do Swift em ${c.today}`, () => assert.deepEqual(snapshot(c.data, c.today), c.lines));
  test(`entende igual ao Swift em ${c.today}`, () => {
    const [lines, questions] = replay(c.data);
    assert.deepEqual(lines.sort(), [...c.understood].sort());
    assert.equal(questions, c.questions);
  });
}

test("lê avisos e nomes igual ao Swift", () => {
  for (const [text, want] of Object.entries(golden.notices)) {
    const n = k.parseNotice(text), sign = n && ["pixRecebido", "estorno"].includes(n.kind) ? 1 : -1;
    assert.equal(n ? `${n.kind} ${sign * n.amount} ${n.party} ${n.cardHint ?? "-"}` : "nada", want, text);
  }
  for (const [raw, want] of Object.entries(golden.names)) {
    const h = k.identify(raw);
    assert.equal(`${h.title} ${h.category ?? "-"}`, want, raw);
  }
});

test("dinheiro digitado", () => {
  assert.deepEqual(["1.234,5", "96", ",5", "12,345", "abc", "1,2,3"].map(k.parseMoney), [123450, 9600, 50, 1234, null, null]);
  assert.deepEqual(["R$ 12,50", "12.50", "BRL 1,234.50", "1.234", "x"].map(k.parseLoose), [1250, 1250, 123450, 123400, null]);
});

test("extrato em OFX e CSV", () => {
  const ofx = "<STMTTRN><DTPOSTED>20261221120000<TRNAMT>-72.57<FITID>A1<MEMO>IFD*CANTINA</STMTTRN><LEDGERBAL><BALAMT>1234,56</LEDGERBAL>";
  assert.deepEqual(k.parseOFX(ofx), [{ providerId: "ofx-A1-2026-12-21--7257", day: "2026-12-21", amount: -7257, source: "arquivo", raw: "IFD*CANTINA" }]);
  assert.equal(k.ofxBalance(ofx), 123456);
  assert.deepEqual(k.parseCSV('Data;Descrição;Valor\n21/12/2026;"Padaria; centro";-1.012,30\nlixo'), [{ day: "2026-12-21", amount: -101230, raw: "Padaria; centro", source: "arquivo" }]);
});

// MARK: Juntar

const base = () => structuredClone(golden.cases[0].data);
const at = (d, over) => ({ id: k.newId(), title: "X", raw: "COMPRA X", category: "compras", ignored: false, edited: false, createdAt: k.dayAt(d, 9), day: d, ...over });

test("junta mudanças de dois aparelhos", () => {
  const b = base(), phone = base(), web = base();
  phone.bills[0].amount = 111;
  web.bills[0].name = "Aluguel novo";
  web.bills.splice(3, 1);
  phone.limits.lazer = 5000;
  web.settings.name = "Outro";
  const m = k.mergeData(b, phone, web);
  assert.equal(m.bills[0].amount, 111);
  assert.equal(m.bills[0].name, "Aluguel novo");
  assert.equal(m.bills.length, b.bills.length - 1);
  assert.equal(m.limits.lazer, 5000);
  assert.equal(m.settings.name, "Outro");
});

test("quem mexeu ganha de quem apagou", () => {
  const b = base(), phone = base(), web = base();
  phone.bills = phone.bills.slice(1);
  web.bills[0].amount = 1;
  assert.equal(k.mergeData(b, phone, web).bills.find((x) => x.id === b.bills[0].id).amount, 1);
});

test("aviso no iPhone e leitura do banco no servidor viram um gasto só", () => {
  const b = base(), phone = base(), web = base();
  phone.transactions.unshift(at("2026-12-20", { amount: -4321, source: "aviso", category: "lazer", edited: true }));
  web.transactions.unshift(at("2026-12-21", { amount: -4321, source: "banco", providerId: "novo" }));
  const m = k.mergeData(b, phone, web), got = m.transactions.filter((t) => t.amount === -4321);
  assert.equal(got.length, 1);
  assert.deepEqual([got[0].category, got[0].source, got[0].providerId, got[0].day], ["lazer", "banco", "novo", "2026-12-21"]);
});

test("dois cafés iguais no mesmo aparelho continuam dois", () => {
  const b = base(), phone = base();
  phone.transactions.unshift(at("2026-12-21", { amount: -777, source: "manual" }), at("2026-12-21", { amount: -777, source: "manual" }));
  const web = base();
  web.settings.name = "Outro";
  assert.equal(k.mergeData(b, phone, web).transactions.filter((t) => t.amount === -777).length, 2);
});

// MARK: Recebi

const paid = () => ({ ...k.emptyData(), settings: { ...k.emptyData().settings, anchorIncomeId: "s" },
  accounts: [{ id: "c", name: "Conta", kind: "conta", balance: 10_000, balanceAt: k.dayAt("2026-12-28", 8) }],
  incomes: [{ id: "s", name: "Salário", amount: 500_000, rule: k.rule.fromEnd(2), matchers: ["AURORA"], tolerance: 15, enabled: true, extras: {} },
    { id: "b", name: "Bico", amount: 100_000, rule: k.rule.fromEnd(1), matchers: ["AURORA"], tolerance: 15, enabled: true, extras: {} }] });
const noon = new Date("2026-12-29T13:00:00Z"), bank = (providerId, day, amount, raw) => ({ providerId, day, amount, raw, source: "banco", createdAt: k.dayAt(day) });

test("recebi conta na hora e o banco corrige sem repetir", () => {
  const d = paid(), note = { amount: 500_000, incomeId: "s", day: "2026-12-29", at: noon };
  assert.ok(k.receive(d, note));
  assert.equal(k.receive(d, note), null);
  assert.equal(k.noted(d, { ...note, amount: 510_000 }).same, false);
  const e = new k.Engine(d, "2026-12-29");
  assert.deepEqual([e.balance, e.current.key, e.current.received], [510_000, "2027-01", true]);
  k.ingest(d, [bank("1", "2027-01-02", 512_345, "PIX RECEBIDO AURORA LTDA")]);
  assert.equal(d.transactions.length, 1);
  assert.deepEqual([d.transactions[0].amount, d.transactions[0].providerId, d.transactions[0].incomeId, k.isByHand(d.transactions[0])], [512_345, "1", "s", false]);
});

test("recebi e depois a notificação do mesmo dinheiro", () => {
  const d = paid();
  k.receive(d, { amount: 500_000, incomeId: "s", day: "2026-12-29", at: noon });
  k.registerNotice(d, "Pix recebido de R$ 5.012,34 de AURORA LTDA", new Date("2026-12-29T15:00:00Z"));
  k.ingest(d, [bank("1", "2026-12-29", 501_234, "PIX RECEBIDO AURORA LTDA")]);
  assert.deepEqual(d.transactions.map((t) => [t.amount, t.providerId]), [[501_234, "1"]]);
});

test("recebi num aparelho e o banco no outro", () => {
  const b = paid(), phone = paid(), web = paid();
  k.receive(phone, { amount: 500_000, incomeId: "s", day: "2026-12-29", at: noon });
  k.ingest(web, [bank("1", "2026-12-29", 501_234, "PIX RECEBIDO AURORA LTDA"), bank("2", "2026-12-29", 100_000, "PIX RECEBIDO AURORA LTDA")]);
  for (const m of [k.mergeData(b, phone, web), k.mergeData(b, web, phone)]) assert.deepEqual(m.transactions.map((t) => [t.amount, t.incomeId]).sort(), [[100_000, "b"], [501_234, "s"]]);
});
