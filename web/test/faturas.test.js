import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";
import vm from "node:vm";
import { addInvoice, linkInvoice, readInvoice, useInvoice } from "../faturas.js";
import { MANIFEST, makeScript } from "../public/gmail-script.js";
import { Engine, addDays, dayOf, emptyData, ingest, pay, rule, stamp } from "../public/kit.js";
import { payList } from "../public/pagar.js";
import { crc16 } from "../public/pix.js";
import { notesFor } from "../push.js";
import { createLastro } from "../server.js";
import { google } from "./google.js";

const f = (id, v) => id + String(v.length).padStart(2, "0") + v;
const code = (n, name = "TELEFONIA EXEMPLO") => { const s = f("00", "01") + f("26", f("00", "br.gov.bcb.pix") + f("25", `pix.exemplo.com.br/qr/v2/${n}`)) + f("52", "0000") + f("53", "986") + f("54", "0.00") + f("58", "BR") + f("59", name) + f("60", "SAO PAULO") + f("62", f("05", "***")) + "6304"; return s + crc16(s); };
const FROM = "contas@telefonia.exemplo.com";
const mail = (n, more = {}) => ({ de: FROM, data: "2027-01-01T12:00:00.000Z", conferido: true, codigo: code(n), conta: "1000200030", valor: "118,40", vencimento: "10/01/2027", ...more });
const NOW = new Date("2027-01-02T15:00:00Z");

test("só aceita fatura com código inteiro, valor e vencimento", () => {
  const x = readInvoice(mail("a"), NOW);
  assert.deepEqual([x.amount, x.due, x.sent, x.payee, x.doubt], [11840, "2027-01-10", "2027-01-01", "TELEFONIA EXEMPLO", undefined]);
  for (const bad of [{ codigo: code("a").replace("exemplo", "exempla") }, { codigo: "joao@exemplo.com" }, { valor: "" }, { vencimento: "31/02/2027" }, { de: "" }]) assert.equal(readInvoice(mail("a", bad), NOW), null, JSON.stringify(bad));
});

test("liga sozinha só quando remetente, número e recebedor são os de antes", () => {
  const list = [], links = {}, one = addInvoice(list, links, readInvoice(mail("a"), NOW));
  assert.equal(one.billId, undefined);
  linkInvoice(list, one, "net");
  links[`${FROM}|1000200030`] = "net";
  const add = (n, more) => addInvoice(list, links, readInvoice(mail(n, more), NOW));
  assert.equal(add("a"), null);
  assert.equal(add("b", { vencimento: "10/02/2027" }).billId, "net");
  assert.equal(add("c", { conta: "999888777" }).billId, undefined);
  assert.equal(add("d", { conferido: false, vencimento: "10/03/2027" }).doubt, "remetente");
  const other = add("e", { codigo: code("e", "GOLPE LTDA"), vencimento: "10/03/2027" });
  assert.deepEqual([other.billId, other.doubt, other.was], [undefined, "recebedor", "TELEFONIA EXEMPLO"]);
  assert.equal(add("g", { vencimento: "10/02/2027" }).billId, "net");
  assert.equal(list.filter((x) => x.due === "2027-02-10").length, 1);
});

/** Salário no dia 23, e a internet que costuma vir por e-mail. */
function home() {
  const d = emptyData(), bill = (id, more) => ({ id, name: id, category: "casa", amount: 10000, matchers: [id.toUpperCase()], marks: {}, incomeId: "a", ...more });
  Object.assign(d.settings, { onboarded: true, anchorIncomeId: "a" });
  d.incomes = [{ id: "a", name: "Loja", amount: 500000, rule: rule.day(23), matchers: ["LOJA"], tolerance: 20, enabled: true, extras: {} }];
  d.bills = [bill("net"), bill("bia", { pix: "bia@exemplo.com" })];
  d.accounts = [{ id: "c", name: "Conta", kind: "conta", balance: 500000, balanceAt: stamp(NOW) }];
  ingest(d, [{ day: "2026-12-23", amount: 500000, raw: "PIX RECEBIDO LOJA", source: "banco", providerId: "1" }]);
  return d;
}

test("a conta espera a fatura, usa a do mês e não oferece a que já foi paga", () => {
  const d = home(), old = { ...readInvoice(mail("a", { vencimento: "10/12/2026", data: "2026-12-01T12:00:00Z" }), NOW), billId: "net" }, on = { mail: {} };
  const see = (invoices, day = "2027-01-02", o = on) => { const p = payList(new Engine(d, day), { invoices, ...o }); return [p.now.map((x) => x.b.id), p.waiting.map((x) => x.b.id), p]; };
  assert.deepEqual(see([old]).slice(0, 2), [["bia"], ["net"]]);
  assert.deepEqual(see([old], "2027-01-02", { mail: null }).slice(0, 2), [["net", "bia"], []]);
  const fresh = { ...readInvoice(mail("b"), NOW), billId: "net" }, [now, , p] = see([fresh, old]);
  assert.deepEqual(now, ["net", "bia"]);
  assert.deepEqual([p.now[0].amount, p.now[0].pix], [11840, fresh.code]);
  useInvoice(d, [old, fresh], "net");
  assert.equal(d.bills[0].amount, 11840);
  assert.ok(notesFor(new Engine(d, "2027-01-02"), 10, [fresh, old]).some((n) => n.key === `fatura-${fresh.id}`));
  pay(d, { billId: "net", month: new Engine(d, "2027-01-02").current.key, amount: 11840, day: "2027-01-02" });
  assert.deepEqual(see([fresh, old])[0], ["bia"]);
  assert.ok(!notesFor(new Engine(d, "2027-01-02"), 10, [fresh, old]).some((n) => n.key.startsWith("fatura")));
  // No salário seguinte, a mesma fatura não volta, mesmo que vença depois dele.
  ingest(d, [{ day: "2027-01-08", amount: 500000, raw: "PIX RECEBIDO LOJA", source: "banco", providerId: "2" }]);
  const next = payList(new Engine(d, "2027-01-24"), { invoices: [{ ...fresh, due: "2027-01-28" }], ...on });
  assert.ok(![...next.now, ...next.soon].some((x) => x.invoice));
});

// MARK: O script

const HTML = (c, n = "&uacute;") => `<html><head><style>a{b:c}</style></head><body><td>N${n}mero da fatura: <b>1000200030</b></td><td>Data de vencimento:&nbsp;<b>10/01/2027</b></td><td>Valor da fatura: R$&nbsp;<b>118,40</b></td><p>Pix Copia e Cola<br>${c}</p><p>C&oacute;digo de barras 812345678901234567890123456789012345678901234567</p></body></html>`;
const message = ({ html = HTML(code("a")), from = `Telefonia <${FROM}>`, auth = ["mx.google.com; dkim=pass; dmarc=pass (p=REJECT)"], asBytes = false, charset = "UTF-8" } = {}) => {
  const raw = Buffer.from(html, charset === "UTF-8" ? "utf8" : "latin1");
  return { internalDate: String(Date.parse("2027-01-01T12:00:00Z")), payload: { mimeType: "multipart/mixed", headers: [{ name: "From", value: from }, ...auth.map((value) => ({ name: "Authentication-Results", value }))],
    parts: [{ mimeType: "text/html", headers: [{ name: "Content-Type", value: `text/html; charset="${charset}"` }], body: { data: asBytes ? [...raw] : raw.toString("base64url") } }, { mimeType: "application/pdf", body: { attachmentId: "x" } }] } };
};
function script(messages, answer = () => [200, { nova: true }]) {
  const sent = [], triggers = [], asked = [], ctx = vm.createContext({ console: { log() {} },
    Gmail: { Users: { Messages: { list: (_, o) => { asked.push(o.q); return messages.length ? { messages: messages.map((_, i) => ({ id: String(i) })) } : {}; }, get: (_, id) => messages[Number(id)] } } },
    ...google().api, Utilities: { sleep() {}, base64DecodeWebSafe: (s) => [...Buffer.from(s, "base64url")], newBlob: (b) => ({ getDataAsString: (c) => new TextDecoder(c).decode(Uint8Array.from(b)) }) },
    UrlFetchApp: { fetch(url, o) { sent.push({ url, auth: o.headers.Authorization, body: JSON.parse(o.payload) }); const [status, body] = answer(sent.length); return { getResponseCode: () => status, getContentText: () => JSON.stringify(body) }; } },
    ScriptApp: { getProjectTriggers: () => [...triggers], deleteTrigger: (t) => triggers.splice(triggers.indexOf(t), 1), newTrigger: (name) => ({ timeBased: () => ({ everyHours: () => ({ create: () => triggers.push({ getHandlerFunction: () => name }) }) }) }) } });
  vm.runInContext(makeScript({ url: "https://lastro.exemplo/api/fatura", token: "chave", senders: [FROM] }), ctx);
  return { run: (name) => vm.runInContext(`${name}()`, ctx), sent, triggers, asked };
}

test("o script lê a fatura e manda só a cobrança", () => {
  const accented = HTML(code("a"), "ú");
  for (const m of [message(), message({ asBytes: true }), message({ html: accented }), message({ html: accented, charset: "ISO-8859-1" })]) {
    const s = script([m]);
    s.run("ligar");
    assert.deepEqual(s.sent[0].body, { de: FROM, data: "2027-01-01T12:00:00.000Z", conferido: true, codigo: code("a"), conta: "1000200030", valor: "118,40", vencimento: "10/01/2027" });
    assert.ok(readInvoice(s.sent[0].body, NOW));
    assert.deepEqual(s.sent[1].body, { fim: true, lidos: 1, falhas: 0, recibos: false });
    assert.equal(s.sent[0].auth, "Bearer chave");
  }
});

test("o script entende barra, vírgula e asterisco escritos como número", () => {
  const coded = HTML(code("a").replace(/[/*]/g, (c) => `&#${c.charCodeAt(0)};`)).replace("10/01/2027", "10&#47;01&#47;2027").replace("118,40", "118&#44;40"), s = script([message({ html: coded })]);
  s.run("procurar");
  assert.deepEqual([s.sent[0].body.codigo, s.sent[0].body.valor, s.sent[0].body.vencimento], [code("a"), "118,40", "10/01/2027"]);
});

test("o script desconfia de quem não é o remetente e liga um gatilho só", () => {
  const fake = [message({ from: `"${FROM}" <golpe@exemplo.net>` }), message({ auth: ["mx.google.com; dmarc=fail"] })], s = script(fake);
  s.run("ligar");
  s.run("ligar");
  assert.equal(s.triggers.length, 1);
  assert.ok(s.sent.every((x) => x.body.fim));
  assert.match(s.asked[0], /^from:contas@telefonia\.exemplo\.com newer_than:35d$/);
  s.run("desligar");
  assert.equal(s.triggers.length, 0);
  const forged = script([message({ auth: ["outro.exemplo; dmarc=pass", "mx.google.com; dmarc=pass"] })]);
  forged.run("procurar");
  assert.equal(forged.sent[0].body.conferido, false);
  assert.throws(() => script([message()], () => [401, {}]).run("procurar"), /chave/);
});

test("sem Pix, o script usa o código de barras; sem nada, conta como falha", () => {
  const s = script([message({ html: HTML("") }), message({ html: "<p>Sua fatura chegou. Veja no site.</p>" })]);
  s.run("procurar");
  assert.equal(s.sent[0].body.codigo, "812345678901234567890123456789012345678901234567");
  assert.deepEqual(s.sent[1].body, { fim: true, lidos: 2, falhas: 1, recibos: false });
  assert.ok(!/gmail\.(modify|send)|mail\.google\.com/.test(MANIFEST));
});

// MARK: Servidor

const dir = mkdtempSync(join(tmpdir(), "lastro-f-"));
after(() => rmSync(dir, { recursive: true }));

test("a chave das faturas só manda fatura, e ligar uma vez basta", async () => {
  const app = createLastro({ dir, secret: "x".repeat(40), code: "A", secure: false });
  await new Promise((r) => app.listen(0, "127.0.0.1", r));
  let cookie = "";
  const call = async (method, path, body, headers = { cookie, "x-lastro": "1" }) => {
    const r = await fetch(`http://127.0.0.1:${app.address().port}${path}`, { method, headers: { "content-type": "application/json", ...headers }, body: body && JSON.stringify(body) });
    cookie = r.headers.get("set-cookie")?.split(";")[0] ?? cookie;
    return { status: r.status, body: await r.json() };
  };
  try {
    await call("POST", "/api/criar", { code: "A", password: "uma senha comprida" });
    await call("PUT", "/api/dados", { base: 0, data: home() });
    const { token } = (await call("POST", "/api/chave-faturas")).body, bot = { authorization: `Bearer ${token}` };
    for (const [m, p] of [["GET", "/api/dados"], ["GET", "/api/estado"], ["POST", "/api/aviso"], ["GET", "/api/app"], ["POST", "/api/fatura/ligar"]]) assert.equal((await call(m, p, m === "POST" ? {} : undefined, bot)).status, 401, p);
    assert.equal((await call("POST", "/api/fatura", mail("a"))).status, 401);
    const due = (n) => addDays(dayOf(new Date()), n).split("-").reverse().join("/"), send = (n, days) => call("POST", "/api/fatura", mail(n, { vencimento: due(days), data: new Date().toISOString() }), bot);
    assert.deepEqual((await send("a", 9)).body, { nova: true });
    assert.deepEqual((await send("a", 9)).body, { nova: false });
    assert.equal((await call("POST", "/api/fatura", {}, bot)).status, 400);
    await call("POST", "/api/fatura", { fim: true, lidos: 1, falhas: 0 }, bot);
    let s = (await call("GET", "/api/estado")).body;
    assert.equal(s.mail.read, 1);
    assert.equal(s.invoices.length, 1);
    assert.equal((await call("POST", "/api/fatura/ligar", { id: s.invoices[0].id, billId: "naoexiste" })).status, 409);
    s = (await call("POST", "/api/fatura/ligar", { id: s.invoices[0].id, billId: "net" })).body;
    assert.equal(s.invoices[0].billId, "net");
    assert.equal((await call("GET", "/api/dados?rev=0")).body.data.bills[0].amount, 11840);
    await call("POST", "/api/fatura", mail("b", { vencimento: due(39), valor: "140,00" }), bot);
    s = (await call("GET", "/api/estado")).body;
    assert.equal(s.invoices[0].billId, "net");
    assert.equal((await call("GET", "/api/dados?rev=0")).body.data.bills[0].amount, 14000);
    assert.equal((await call("POST", "/api/fatura/ligar", { id: s.invoices[0].id, billId: null })).body.invoices.length, 1);
    assert.equal((await call("POST", "/api/fatura", mail("b", { vencimento: due(39) }), bot)).body.nova, false);
    assert.equal((await call("DELETE", "/api/chave-faturas")).body.mail, null);
    assert.equal((await send("c", 12)).status, 401);
    await call("DELETE", "/api/tudo", { password: "uma senha comprida" });
    assert.deepEqual((await call("GET", "/api/estado")).body.invoices, []);
  } finally {
    await new Promise((r) => { app.close(r); app.closeAllConnections(); });
  }
});
