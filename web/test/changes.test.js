// O que muda com o tempo: aumento, troca de emprego, entradas que variam e compras em parcelas.
import assert from "node:assert/strict";
import { test } from "node:test";
import * as k from "../public/kit.js";

const TODAY = "2026-12-21";
const income = (id, name, amount, more = {}) => ({ id, name, amount, rule: k.rule.fromEnd(2), matchers: [name.toUpperCase()], tolerance: 20, enabled: true, extras: {}, ...more });
const bill = (id, name, amount, more = {}) => ({ id, name, category: "dividas", amount, matchers: [name.toUpperCase()], marks: {}, incomeId: "a", ...more });
const entry = (day, amount, raw, more = {}) => ({ day, amount, raw, source: "banco", providerId: `${day}${amount}${raw}`, createdAt: `${day}T12:00:00Z`, ...more });
function make(edit = () => {}) {
  const d = k.emptyData();
  d.settings.ownMatchers = ["ANA SOUZA LIMA"];
  d.settings.anchorIncomeId = "a";
  d.incomes = [income("a", "Loja Azul", 1_000_000), income("b", "Loja Verde", 500_000, { rule: k.rule.businessDay(1) })];
  d.bills = [bill("casa", "Imobiliaria", 200_000, { category: "casa" }), bill("bia", "Bia Prado", 50_000)];
  edit(d);
  return d;
}
const engine = (d, today = TODAY) => new k.Engine(d, today);

test("aumento vale do mês escolhido em diante e não mexe no passado", () => {
  const e = engine(make((d) => { d.incomes[1].changes = { "2027-02": 600_000 }; }));
  assert.deepEqual([0, 1, 2, 3].map((n) => e.income(e.cycle(n))), [1_500_000, 1_500_000, 1_600_000, 1_600_000]);
});

test("quem entra no lugar abre o mês e paga as contas de quem saiu", () => {
  const d = make((x) => {
    x.incomes[0].until = "2027-01";
    x.incomes.push(income("c", "Loja Rosa", 1_200_000, { from: "2027-02", replaces: "a", rule: k.rule.businessDay(5) }));
  }), e = engine(d);
  assert.deepEqual([1, 2].map((n) => e.payer(d.bills[0], e.cycle(n)).id), ["a", "c"]);
  assert.equal(e.cycle(2).key, "2027-02");
  assert.equal(e.cycle(2).start, "2027-02-05");
  assert.equal(e.cycle(1).end, "2027-02-04");
  assert.equal(e.income(e.cycle(2)), 1_700_000);
});

test("sem ninguém no lugar, a conta fica sem salário e a maior entrada abre o mês", () => {
  const d = make((x) => { x.incomes[0].until = "2026-12"; }), e = engine(d);
  assert.equal(e.payer(d.bills[0], e.next), null);
  assert.equal(e.next.start, "2027-01-04");
  assert.equal(e.income(e.next), 500_000);
});

test("entrada que varia só conta depois que cai, e reconhece o que já tinha caído", () => {
  const d = make();
  k.ingest(d, [entry("2026-12-03", 36_500, "TED RECEBIDA PAGADOR DE APPS"), entry("2026-11-13", 147_100, "TED RECEBIDA PAGADOR DE APPS")]);
  assert.deepEqual(engine(d).unclaimed.map((u) => [u.list.length, u.total]), [[2, 183_600]]);
  const i = income("v", "Meu app", 0, { variable: true, tolerance: 0, matchers: ["PAGADOR DE APPS"] });
  d.incomes.push(i);
  k.claim(d, i);
  const e = engine(d);
  assert.deepEqual([e.incomeAmount(i, e.current), e.incomeAmount(i, e.next)], [36_500, 0]);
  assert.equal(e.unclaimed.length, 0);
});

test("salário com valor novo vira pergunta, e a resposta vale daqui pra frente ou só agora", () => {
  for (const [how, next] of [["always", 1_300_000], ["once", 1_000_000]]) {
    const d = make();
    k.ingest(d, [entry("2026-11-27", 1_300_000, "PIX RECEBIDO LOJA AZUL")]);
    const t = d.transactions[0];
    assert.equal(t.question.incomeChange.incomeId, "a");
    k.answer(d, t.id, { incomeId: "a", change: how });
    const e = engine(d);
    assert.equal(e.incomeAmount(d.incomes[0], e.current), 1_300_000);
    assert.equal(e.incomeAmount(d.incomes[0], e.next), next);
    assert.equal(d.transactions[0].question, undefined);
  }
});

test("dizer que não é o salário solta o lançamento", () => {
  const d = make();
  k.ingest(d, [entry("2026-11-27", 1_300_000, "PIX RECEBIDO LOJA AZUL")]);
  k.answer(d, d.transactions[0].id, { category: "renda" });
  assert.equal(d.transactions[0].incomeId, undefined);
});

test("uma regra com o próprio nome não esconde o salário nem as transferências", () => {
  const d = make((x) => {
    x.incomes[0].matchers = ["ANA SOUZA LIMA & CIA"];
    x.rules = [{ id: "r", pattern: "ANA", incoming: true, category: "renda", text: "Ana: Entradas" }];
  });
  k.ingest(d, [entry("2026-12-29", 1_000_000, "PIX RECEBIDO ANA SOUZA LIMA & CIA LTDA"), entry("2026-12-15", 30_000, "PIX RECEBIDO ANA SOUZA LIMA")]);
  assert.equal(d.rules.length, 0);
  assert.deepEqual(d.transactions.map((t) => [t.category, t.incomeId]), [["renda", "a"], ["proprias", undefined]]);
  k.recategorize(d, d.transactions[1].id, "renda", true);
  assert.equal(d.rules.length, 0);
});

test("estorno do arquivo que o banco repete com outra data conta uma vez só", () => {
  const d = make();
  k.ingest(d, [entry("2026-11-28", -10_595, "COMPRA DÉBITO IFD*CANTINA S.A."), entry("2026-11-30", 10_595, "ESTORNO DE COMPRA DÉBITO IFD*CANTINA S.A.", { source: "arquivo", providerId: undefined })]);
  k.ingest(d, [entry("2026-11-28", 10_595, "Estorno de compra débito Ifd*cantina S.a.")]);
  k.ingest(d, []);
  assert.equal(d.transactions.length, 2);
  assert.ok(d.transactions.every((t) => t.source === "banco" && d.transactions.some((x) => x.id === t.refundPairId)));
});

test("lê uma lista de compras colada", () => {
  const list = k.parseItems("Geladeira 3/10 249,90\nMonitor parcela 5 de 6 R$ 1.150,10\nStreaming todo mês 21,90\nJantar 320,00\nsem valor", "2027-01");
  assert.deepEqual(list.map((x) => [x.title, x.amount, x.count, x.first]), [["Geladeira", 24_990, 10, "2026-11"], ["Monitor", 115_010, 6, "2026-09"], ["Streaming", 2190, undefined, "2027-01"], ["Jantar", 32_000, 1, "2027-01"]]);
});

test("a dívida anda sozinha: parcelas, quanto falta e o que foi mandado a menos", () => {
  const d = make((x) => {
    Object.assign(x.bills[1], { items: [{ id: "g", title: "Geladeira", amount: 20_000, count: 3, first: "2026-12" }, { id: "s", title: "Streaming", amount: 2000, first: "2026-12" }], itemsFrom: "2026-12" });
  }), b = d.bills[1];
  k.ingest(d, [entry("2026-11-27", 1_000_000, "PIX RECEBIDO LOJA AZUL")]);
  assert.deepEqual([engine(d).tab(b).left, engine(d).tab(b).from], [60_000, "2026-12"]);
  k.ingest(d, [entry("2026-12-01", -20_000, "PIX ENVIADO BIA PRADO")]);
  const e = engine(d), t = e.tab(b);
  assert.deepEqual([t.left, t.end, t.from, t.total, t.difference], [40_000, "2027-02", "2027-01", 20_000, -2000]);
  assert.deepEqual(t.months.map((m) => m.amount), [22_000, 22_000, 2000, 2000, 2000, 2000]);
  assert.equal(e.billAmount(b, e.cycle(3)), 2000);
});

test("dívida sem nada no mês some das contas", () => {
  const d = make((x) => { x.bills[1].items = [{ id: "g", title: "Mesa", amount: 9000, count: 1, first: "2027-01" }]; }), e = engine(d);
  assert.deepEqual([0, 1, 2].map((n) => e.bills(e.cycle(n)).length), [1, 2, 1]);
  assert.deepEqual(e.open(e.current).map((b) => b.id), ["casa"]);
});
