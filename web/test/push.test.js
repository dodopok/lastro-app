import assert from "node:assert/strict";
import { createDecipheriv, createECDH, createPublicKey, hkdfSync, randomBytes, verify } from "node:crypto";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { Engine, addDays, dayOf } from "../public/kit.js";
import { bundle, deliver, makeKeys, notesFor, readSubscription } from "../push.js";
import { createLastro } from "../server.js";

const golden = JSON.parse(readFileSync(new URL("../../Packages/LastroKit/Tests/LastroKitTests/golden.json", import.meta.url)));
const demo = () => structuredClone(golden.cases[0].data), TODAY = golden.cases[0].today;

/** Um celular de mentira, que sabe abrir o que chega. */
function phone(host = "web.push.apple.com") {
  const keys = createECDH("prime256v1"), pub = keys.generateKeys(), auth = randomBytes(16);
  return {
    subscription: { endpoint: `https://${host}/abc`, keys: { p256dh: pub.toString("base64url"), auth: auth.toString("base64url") } },
    open(b) {
      const salt = b.subarray(0, 16), n = b[20], theirs = b.subarray(21, 21 + n), body = b.subarray(21 + n);
      const ikm = Buffer.from(hkdfSync("sha256", keys.computeSecret(theirs), auth, Buffer.concat([Buffer.from("WebPush: info\0"), pub, theirs]), 32));
      const part = (info, size) => Buffer.from(hkdfSync("sha256", ikm, salt, Buffer.from(`Content-Encoding: ${info}\0`), size));
      const d = createDecipheriv("aes-128-gcm", part("aes128gcm", 16), part("nonce", 12));
      d.setAuthTag(body.subarray(-16));
      const text = Buffer.concat([d.update(body.subarray(0, -16)), d.final()]);
      assert.equal(text.at(-1), 2);
      return JSON.parse(text.subarray(0, -1));
    },
  };
}

test("só aceita endereço de aviso conhecido", () => {
  assert.ok(readSubscription(phone().subscription));
  assert.ok(readSubscription(phone("fcm.googleapis.com").subscription));
  for (const host of ["exemplo.com", "push.apple.com.exemplo.com", "localhost", "169.254.169.254"]) assert.equal(readSubscription(phone(host).subscription), null, host);
  assert.equal(readSubscription({ endpoint: "http://web.push.apple.com/a", keys: phone().subscription.keys }), null);
  assert.equal(readSubscription(null), null);
});

test("cifra para o aparelho e assina o pedido", async () => {
  const keys = makeKeys(), p = phone();
  let got;
  const r = await deliver(readSubscription(p.subscription), { key: "k", title: "Oi", body: "Tudo certo", to: "contas" }, { keys, site: "https://lastro.exemplo", fetcher: async (url, init) => { got = { url, init }; return new Response("", { status: 201 }); } });
  assert.equal(r, "ok");
  const { notification } = p.open(got.init.body);
  assert.deepEqual([notification.title, notification.navigate], ["Oi", "https://lastro.exemplo/#/contas"]);
  const [, token] = /^vapid t=([^,]+), k=/.exec(got.init.headers.authorization), [head, body, proof] = token.split(".");
  const { d, ...open } = keys.jwk;
  assert.ok(verify("sha256", Buffer.from(`${head}.${body}`), { key: createPublicKey({ key: open, format: "jwk" }), dsaEncoding: "ieee-p1363" }, Buffer.from(proof, "base64url")));
  assert.equal(JSON.parse(Buffer.from(body, "base64url")).aud, "https://web.push.apple.com");
});

test("avisa do vencimento, do atraso e do que não cabe, e nunca de madrugada", () => {
  const d = demo(), at = (n) => Number(addDays(TODAY, n).slice(8));
  d.bills = [{ id: "a", name: "Escola", category: "casa", amount: 90_000, matchers: [], marks: {}, dueDay: at(1) }, { id: "b", name: "Empréstimo", category: "dividas", amount: 9_000_000, matchers: [], marks: {}, dueDay: at(-3) }];
  const e = new Engine(d, TODAY), keys = notesFor(e, 10).map((n) => n.key);
  assert.deepEqual(e.alerts.slice(0, 3).map((a) => a.kind), ["late", "short", "due"]);
  assert.ok(keys.some((k) => k.startsWith("late-b")) && keys.some((k) => k.startsWith("short-")) && keys.some((k) => k.startsWith("due-a")));
  assert.deepEqual(notesFor(e, 3), []);
  const one = bundle(notesFor(e, 10));
  assert.match(one.title, /^Empréstimo: venceu/);
  assert.match(one.body, /^E mais: /);
  d.bills[1].marks[e.current.key] = "paid";
  assert.ok(!new Engine(d, TODAY).alerts.some((a) => a.kind === "late" || a.kind === "short"));
});

test("o servidor liga o aparelho, avisa uma vez e esquece quem sumiu", async () => {
  const dir = mkdtempSync(join(tmpdir(), "lastro-push-")), p = phone(), sent = [];
  let status = 201;
  const app = createLastro({ dir, secret: "x".repeat(40), code: "ABC-123", secure: false, fetcher: async (url, init) => { sent.push(p.open(init.body).notification.title); return new Response("", { status }); } });
  await new Promise((r) => app.listen(0, "127.0.0.1", r));
  const root = `http://127.0.0.1:${app.address().port}`;
  let cookie = "";
  const call = async (method, path, body) => {
    const r = await fetch(root + path, { method, headers: { "content-type": "application/json", "x-lastro": "1", cookie }, body: body && JSON.stringify(body) });
    if (r.headers.get("set-cookie")) cookie = r.headers.get("set-cookie").split(";")[0];
    return { status: r.status, body: await r.json() };
  };
  try {
    assert.equal((await call("POST", "/api/push", p)).status, 401);
    await call("POST", "/api/criar", { code: "ABC-123", password: "uma senha comprida" });
    // Dez da manhã em São Paulo, hoje.
    const now = new Date(`${dayOf(new Date())}T13:00:00Z`), d = demo();
    d.settings.onboarded = true;
    d.transactions = [];
    d.bills = [{ id: "a", name: "Escola", category: "casa", amount: 90_000, matchers: [], marks: {}, dueDay: Number(dayOf(now).slice(8)) }];
    await call("PUT", "/api/dados", { base: 0, data: d });
    assert.equal(await app.tell(now), 0);
    assert.equal((await call("POST", "/api/push", { subscription: { ...p.subscription, endpoint: "https://exemplo.com/a" } })).status, 400);
    assert.deepEqual((await call("POST", "/api/push", { subscription: p.subscription })).body, { on: true });
    assert.deepEqual(sent, ["Avisos ligados"]);
    assert.ok(await app.tell(now) > 0);
    assert.equal(await app.tell(now), 0);
    assert.equal(sent.length, 2);
    status = 410;
    const later = new Date(now.getTime() + 100 * 86_400_000);
    d.bills[0].dueDay = Number(dayOf(later).slice(8));
    await call("PUT", "/api/dados", { base: 1, data: d });
    await app.tell(later);
    assert.equal((await call("GET", "/api/push")).body.on, false);
  } finally {
    await new Promise((r) => { app.close(r); app.closeAllConnections(); });
    rmSync(dir, { recursive: true });
  }
});
