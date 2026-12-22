import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, test } from "node:test";
import { createLastro } from "../server.js";

const demo = () => structuredClone(JSON.parse(readFileSync(new URL("../../Packages/LastroKit/Tests/LastroKitTests/golden.json", import.meta.url))).cases[0].data);
const secret = "x".repeat(40), dir = mkdtempSync(join(tmpdir(), "lastro-")), PASS = "uma senha comprida";
let app, root, cookie = "", token = "";

/** Um Meu Pluggy de mentira, com uma conta e um cartão. */
const today = new Date().toISOString().slice(0, 10);
const bank = { tx: [{ id: "p1", description: "IFD*CANTINA", amount: -50.5, type: "DEBIT", date: `${today}T00:00:00.000Z` }], down: false };
async function fetcher(url, init) {
  const u = new URL(url), ok = (b) => new Response(JSON.stringify(b));
  if (bank.down) throw new Error("sem rede");
  if (u.pathname === "/auth") return JSON.parse(init.body).clientSecret === "certo" ? ok({ apiKey: "k" }) : new Response("{}", { status: 401 });
  if (u.pathname === "/items/banco-1") return ok({ id: "banco-1", status: "UPDATED", connector: { name: "Itaú" }, lastUpdatedAt: new Date().toISOString() });
  if (u.pathname === "/accounts") return ok({ results: [{ id: "a1", type: "BANK", name: "Conta", balance: 100.1 }, { id: "a2", type: "CREDIT", name: "Platinum", number: "1234", balance: 5 }] });
  if (u.pathname === "/v2/transactions") return u.searchParams.get("accountId") === "a1" ? ok({ results: bank.tx, next: null }) : ok({ results: [], next: null });
  return new Response("{}", { status: 404 });
}

async function start() {
  app = createLastro({ dir, secret, code: "ABC-123", secure: false, fetcher });
  await new Promise((r) => app.listen(0, "127.0.0.1", r));
  root = `http://127.0.0.1:${app.address().port}`;
}
const stop = () => new Promise((r) => { app.close(r); app.closeAllConnections(); });
async function call(method, path, body, headers = { cookie, "x-lastro": "1" }) {
  const r = await fetch(root + path, { method, headers: { "content-type": "application/json", ...headers }, body: body && JSON.stringify(body) });
  const set = r.headers.get("set-cookie");
  if (set) cookie = set.split(";")[0];
  return { status: r.status, body: await r.json() };
}

before(start);
after(async () => { await stop(); rmSync(dir, { recursive: true }); });

test("sem entrar não dá para ver nada", async () => {
  for (const [m, p] of [["GET", "/api/dados"], ["PUT", "/api/dados"], ["GET", "/api/estado"], ["POST", "/api/sync"], ["DELETE", "/api/tudo"], ["POST", "/api/aviso"], ["GET", "/api/aparelhos"]]) {
    assert.equal((await call(m, p)).status, 401, p);
  }
});

test("cria a senha uma vez só, com o código", async () => {
  assert.deepEqual((await call("GET", "/api/inicio")).body, { ready: false, code: true, signedIn: false });
  assert.equal((await call("POST", "/api/criar", { code: "errado", password: PASS })).status, 401);
  assert.equal((await call("POST", "/api/criar", { code: "abc-123", password: "curta" })).status, 400);
  assert.equal((await call("POST", "/api/criar", { code: "abc-123", password: PASS })).status, 200);
  assert.equal((await call("POST", "/api/criar", { code: "abc-123", password: "outra senha longa" })).status, 401);
  assert.deepEqual((await call("GET", "/api/inicio")).body, { ready: true, code: false, signedIn: true });
});

test("outro site não consegue mandar pedidos com o cookie", async () => {
  assert.equal((await call("POST", "/api/sair", {}, { cookie })).status, 403);
});

test("guarda, devolve e junta versões", async () => {
  const d = demo();
  assert.equal((await call("PUT", "/api/dados", { base: 0, data: { x: 1, transactions: "nada" } })).status, 400);
  assert.equal((await call("PUT", "/api/dados", { base: 0, data: d })).body.rev, 1);
  assert.deepEqual((await call("GET", "/api/dados")).body, { rev: 1, data: d });
  assert.deepEqual((await call("GET", "/api/dados?rev=1")).body, { rev: 1 });
  const a = demo(), b = demo();
  a.settings.name = "A";
  b.bills[0].amount = 7;
  assert.deepEqual((await call("PUT", "/api/dados", { base: 1, data: a })).body, { rev: 2 });
  const r = (await call("PUT", "/api/dados", { base: 1, data: b })).body;
  assert.equal(r.rev, 3);
  assert.equal(r.data.settings.name, "A");
  assert.equal(r.data.bills[0].amount, 7);
});

test("nada legível no disco, e abre de novo depois de reiniciar", async () => {
  await stop();
  const raw = readFileSync(join(dir, "lastro.db"));
  assert.ok(!raw.includes("Aluguel") && !raw.includes("QUINTOANDAR") && !raw.includes(PASS));
  await start();
  assert.equal((await call("GET", "/api/dados")).body.rev, 3);
});

test("o app entra com senha e usa código próprio", async () => {
  const r = await call("POST", "/api/entrar", { password: PASS, device: "iPhone" });
  token = r.body.token;
  assert.equal((await call("GET", "/api/estado", undefined, { authorization: `Bearer ${token}` })).body.rev, 3);
});

test("o código do Atalhos só anota", async () => {
  const key = (await call("POST", "/api/chave-avisos")).body.token, h = { authorization: `Bearer ${key}` };
  assert.equal((await call("GET", "/api/dados", undefined, h)).status, 401);
  assert.deepEqual((await call("POST", "/api/aviso", { titulo: "Compra aprovada", texto: "R$ 12,34 em PADARIA ESTRELA" }, h)).body, { anotado: true });
  assert.deepEqual((await call("POST", "/api/aviso", { valor: "R$ 12,34", loja: "Padaria Estrela" }, h)).body, { anotado: false });
  assert.deepEqual((await call("POST", "/api/aviso", { texto: "Seu código é 1234" }, h)).body, { anotado: false });
  const d = (await call("GET", "/api/dados")).body.data;
  assert.equal(d.transactions.filter((t) => t.amount === -1234).length, 1);
  assert.equal(d.notices.length, 3);
});

test("liga o Meu Pluggy, lê e não repete", async () => {
  assert.equal((await call("POST", "/api/pluggy", { clientId: "id", clientSecret: "errado", items: ["banco-1"] })).status, 502);
  assert.equal((await call("GET", "/api/estado")).body.pluggy, null);
  const r = await call("POST", "/api/pluggy", { clientId: "id", clientSecret: "certo", items: ["banco-1"] });
  assert.equal(r.body.result.added, 1);
  assert.ok(!JSON.stringify(r.body).includes("certo"));
  assert.equal((await call("POST", "/api/sync")).body.result.added, 0);
  const d = (await call("GET", "/api/dados")).body.data;
  assert.equal(d.accounts.find((a) => a.id === "a1").balance, 10010);
  assert.ok(!d.accounts.some((a) => a.id === "conta"));
  assert.equal(d.transactions.find((t) => t.providerId === "p1").category, "delivery");
  bank.down = true;
  assert.equal((await call("POST", "/api/sync")).status, 502);
  assert.match((await call("GET", "/api/estado")).body.pluggy.error, /não respondeu/);
  bank.down = false;
});

test("trocar a senha derruba todo mundo", async () => {
  assert.equal((await call("POST", "/api/senha", { old: PASS, password: "nova senha longa" })).status, 200);
  assert.equal((await call("GET", "/api/estado", undefined, { authorization: `Bearer ${token}` })).status, 401);
  assert.equal((await call("GET", "/api/estado")).status, 200);
});

test("apagar tudo pede a senha", async () => {
  assert.equal((await call("DELETE", "/api/tudo", { password: "errada" })).status, 401);
  assert.equal((await call("DELETE", "/api/tudo", { password: "nova senha longa" })).status, 200);
  assert.deepEqual((await call("GET", "/api/dados")).body, { rev: 0, data: null });
});

test("cinco senhas erradas travam", async () => {
  for (let i = 0; i < 5; i += 1) assert.equal((await call("POST", "/api/entrar", { password: "x" })).status, 401);
  assert.equal((await call("POST", "/api/entrar", { password: "nova senha longa" })).status, 429);
});

test("entrega a página com as travas do navegador", async () => {
  const r = await fetch(`${root}/kit.js`);
  assert.equal(r.headers.get("content-type"), "text/javascript; charset=utf-8");
  assert.match(r.headers.get("content-security-policy"), /script-src 'self'/);
  assert.equal((await fetch(`${root}/../server.js`)).status, 404);
});
