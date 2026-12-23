// Pagar as contas: o Pix copia e cola, a marca de pago e a ordem das contas.
import assert from "node:assert/strict";
import { test } from "node:test";
import * as k from "../public/kit.js";
import { crc16, makeCode, readCode, readKey, readPix, toCopy } from "../public/pix.js";

const EVP = "123e4567-e12b-12d1-a456-426655440000";

test("monta o mesmo código do manual do Banco Central", () => {
  assert.equal(crc16("123456789"), "29B1");
  // Exemplo do manual, com nome e chave inventados por ele.
  const manual = "00020126580014br.gov.bcb.pix0136123e4567-e12b-12d1-a456-4266554400005204000053039865802BR5913Fulano de Tal6008BRASILIA62070503***63041D3D";
  assert.deepEqual(readCode(manual), { key: EVP, url: null, amount: null, name: "Fulano de Tal" });
  assert.equal(makeCode({ key: EVP, name: "Fulano de Tal", city: "BRASILIA" }).length, manual.length);
});

test("o valor do mês entra no código, e o que for trocado no caminho não passa", () => {
  const code = makeCode({ key: "ana@exemplo.com", name: "Aula da Conceição & filhas do bairro", amount: 297_939 });
  assert.deepEqual(readCode(code), { key: "ana@exemplo.com", url: null, amount: 297_939, name: "AULA DA CONCEICAO FILHAS" });
  assert.equal(readCode(code.replace("2979.39", "2979.93")), null);
  assert.equal(readCode(code.slice(0, -1)), null);
  // Código fixo sem valor ganha o valor do mês. O da fatura vai como veio.
  assert.equal(readCode(toCopy(makeCode({ key: EVP, name: "Bia" }), { name: "x", amount: 5_000 }).text).amount, 5_000);
  const field = (id, v) => id + String(v.length).padStart(2, "0") + v;
  const open = `000201${field("26", field("00", "br.gov.bcb.pix") + field("25", "pix.exemplo.com/qr/v2/1"))}52040000530398654041.005802BR5905LOJAS6009SAO PAULO62070503***6304`, bill = open + crc16(open);
  assert.equal(readPix(bill).kind, "fatura");
  assert.deepEqual(toCopy(bill, { name: "x", amount: 5_000 }), { kind: "fatura", text: bill, withAmount: false });
});

test("reconhece cada tipo de chave", () => {
  const key = (s) => readKey(s)?.key;
  assert.equal(key("111.444.777-35"), "11144477735");
  assert.equal(key("11144477735"), "11144477735");
  assert.equal(key("(11) 98765-4321"), "+5511987654321");
  assert.equal(key("+55 11 98765-4321"), "+5511987654321");
  assert.equal(key("Ana@Exemplo.com"), "ana@exemplo.com");
  assert.equal(key("11.222.333/0001-81"), "11222333000181");
  assert.equal(key(EVP.toUpperCase()), EVP);
  for (const s of ["", "123", "ana", "111.444.777-36", "+1 202 555 0100"]) assert.equal(readKey(s), null, s);
});

test("onze números que servem de CPF e de celular viram pergunta, e a resposta fica", () => {
  // Procura um número que passa nos dois.
  let n = 11_987_650_000;
  while (readKey(String(n))?.kind !== "duvida") n += 1;
  const { options } = readKey(String(n));
  assert.deepEqual(options.map((o) => o.kind), ["cpf", "celular"]);
  assert.equal(toCopy(String(n), { name: "x", amount: 1 }), null);
  assert.deepEqual(options.map((o) => readPix(o.save).key), [String(n), `+55${n}`]);
});

// MARK: Marcar como paga

const TODAY = "2026-12-29";
const income = (id, name, amount, rule) => ({ id, name, amount, rule, matchers: [name.toUpperCase()], tolerance: 20, enabled: true, extras: {} });
const bill = (id, name, amount, more = {}) => ({ id, name, category: "casa", amount, matchers: [name.toUpperCase()], marks: {}, incomeId: "a", ...more });
const bank = (day, amount, raw) => ({ day, amount, raw, source: "banco", providerId: `${day}${amount}${raw}`, createdAt: `${day}T12:00:00Z` });
function make() {
  const d = k.emptyData();
  d.settings.anchorIncomeId = "a";
  d.incomes = [income("a", "Loja Azul", 1_000_000, k.rule.fromEnd(2)), income("b", "Loja Verde", 500_000, k.rule.businessDay(1))];
  d.bills = [bill("casa", "Imobiliaria", 200_000), bill("bia", "Bia Prado", 50_000, { category: "dividas" }), bill("gas", "Gas", 5_000, { incomeId: "b" }), bill("ana", "Ana", 20_000, { matchers: [] })];
  d.accounts = [{ id: "c", name: "Conta", kind: "conta", balance: 1_000_000, balanceAt: "2026-12-29T09:00:00Z" }];
  k.ingest(d, [bank(TODAY, 1_000_000, "PIX RECEBIDO LOJA AZUL")]);
  return d;
}
const engine = (d, day = TODAY) => new k.Engine(d, day), at = new Date("2026-12-29T15:00:00Z");
const pay = (d, billId, amount) => k.pay(d, { billId, month: engine(d).current.key, amount, day: TODAY, at });

test("mostra as contas do salário que caiu e separa as que esperam o outro", () => {
  const { now, later, paid } = k.toPay(engine(make()));
  assert.deepEqual(now.map((x) => x.b.id), ["casa", "bia", "ana"]);
  assert.deepEqual(later.map((g) => [g.income.id, g.day, g.list.map((x) => x.b.id)]), [["b", "2027-01-04", ["gas"]]]);
  assert.equal(paid.length, 0);
});

test("marcar como paga desconta do saldo na hora e não muda o que pode gastar", () => {
  const d = make(), { balance, safe } = engine(d);
  pay(d, "casa", 200_000);
  const e = engine(d);
  assert.equal(e.balance, balance - 200_000);
  assert.equal(e.safe.perDay, safe.perDay);
  assert.deepEqual(k.toPay(e).now.map((x) => x.b.id), ["bia", "ana"]);
  assert.deepEqual(k.toPay(e).paid.map((x) => [x.b.id, x.amount]), [["casa", 200_000]]);
});

test("quando o banco mostra, junta em vez de repetir", () => {
  const d = make();
  pay(d, "casa", 200_000);
  pay(d, "bia", 50_000);
  pay(d, "ana", 20_000);
  // Valor um pouco diferente, com o nome da conta, e um Pix sem nome conhecido de valor igual.
  k.ingest(d, [bank("2026-12-30", -201_050, "PIX ENVIADO IMOBILIARIA"), bank("2026-12-29", -50_000, "PIX ENVIADO BIA PRADO"), bank("2026-12-29", -20_000, "PIX ENVIADO MARIA LIMA")]);
  const out = d.transactions.filter(k.isOut);
  assert.equal(out.length, 3);
  assert.deepEqual(out.map((t) => [t.billId, t.amount, t.source]).sort(), [["ana", -20_000, "banco"], ["bia", -50_000, "banco"], ["casa", -201_050, "banco"]]);
});

test("uma compra de valor igual não vira o pagamento da conta", () => {
  const d = make();
  pay(d, "ana", 20_000);
  k.ingest(d, [bank("2026-12-29", -20_000, "PIX QR CODE IFOOD.COM")]);
  assert.equal(d.transactions.filter(k.isOut).length, 2);
});

test("o aviso do banco que chegou antes é aproveitado", () => {
  const d = make();
  k.registerNotice(d, "Pix enviado de R$ 200,00 para MARIA LIMA", at);
  assert.ok(d.transactions.some((t) => t.question));
  pay(d, "ana", 20_000);
  const out = d.transactions.filter(k.isOut);
  assert.deepEqual([out.length, out[0].billId, out[0].question], [1, "ana", undefined]);
});

test("a conta que ficou do mês passado é paga no mês dela", () => {
  // O salário previsto pro dia 29 caiu no dia 23, antes do vencimento do dia 26.
  const d = make(), day = "2026-12-23";
  d.transactions = [];
  k.ingest(d, [bank(day, 1_000_000, "PIX RECEBIDO LOJA AZUL")]);
  d.bills = [bill("casa", "Imobiliaria", 200_000, { dueDay: 26 })];
  const [first] = k.toPay(engine(d, day)).now;
  assert.equal(first.cycle.key, "2026-12");
  k.pay(d, { billId: "casa", month: "2026-12", amount: 200_000, day, at });
  const { now } = k.toPay(engine(d, day));
  assert.deepEqual(now.map((x) => x.cycle.key), ["2027-01"]);
});

/** O salário do dia 29 caiu no dia 23, com uma parcela atrasada e outra que vence no dia 24. */
function early() {
  const d = make(), day = "2026-12-23", loan = (id, amount, dueDay) => bill(id, id, amount, { category: "dividas", matchers: [], dueDay, itemsFrom: "2026-12", items: [{ id: `${id}-1`, title: "Parcela", amount, count: 10, first: "2026-10" }] });
  d.transactions = [];
  d.bills = [loan("sete", 30_000, 7), loan("vinte", 40_000, 24)];
  d.accounts[0] = { ...d.accounts[0], balance: 5_000, balanceAt: "2026-12-21T20:00:00Z" };
  k.receive(d, { amount: 1_000_000, incomeId: "a", day, at: new Date("2026-12-23T12:00:00Z") });
  return { d, day, at: new Date("2026-12-23T13:00:00Z") };
}

test("já paguei, na tela Hoje, sai do salário que acabou de cair", () => {
  const { d, day, at: when } = early(), was = { balance: engine(d, day).balance, safe: engine(d, day).safe };
  assert.deepEqual(engine(d, day).alerts.filter((a) => a.billId).map((a) => [a.billId, a.month]), [["sete", "2026-12"], ["vinte", "2026-12"]]);
  for (const id of ["sete", "vinte"]) k.markPaid(d, id, "2026-12", { day, at: when });
  const e = engine(d, day);
  assert.equal(e.balance, was.balance - 70_000);
  assert.equal(e.safe.perDay, was.safe.perDay);
  assert.equal(e.transactions(e.current).filter(k.isOut).length, 2);
  assert.equal(e.carried, null);
  assert.deepEqual(e.open(e.current).map((b) => b.id), ["sete", "vinte"]);
  // O banco mostra depois, sem o nome da conta: junta, e não desconta de novo.
  k.ingest(d, [bank("2026-12-23", -30_000, "PIX ENVIADO BANCO EXEMPLO"), bank("2026-12-24", -40_000, "PAGAMENTO DE BOLETO EXEMPLO")]);
  assert.deepEqual(d.transactions.filter(k.isOut).map((t) => [t.billId, t.amount, t.source]).sort(), [["sete", -30_000, "banco"], ["vinte", -40_000, "banco"]]);
});

test("marcar de novo não desconta duas vezes, e desmarcar devolve", () => {
  const { d, day, at: when } = early(), { balance } = engine(d, day);
  k.markPaid(d, "sete", "2026-12", { day, at: when });
  k.markPaid(d, "sete", "2026-12", { day, at: when });
  assert.equal(engine(d, day).balance, balance - 30_000);
  k.unmarkPaid(d, "sete", "2026-12", day);
  assert.equal(engine(d, day).balance, balance);
  assert.deepEqual(engine(d, day).carried.bills.map((b) => b.id), ["sete", "vinte"]);
  // Mês que ainda não chegou fica só com a marca.
  k.markPaid(d, "sete", "2027-02", { day, at: when });
  assert.equal(engine(d, day).balance, balance);
  assert.equal(d.bills[0].marks["2027-02"], "paid");
});
