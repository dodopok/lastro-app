// Os avisos que chegam no celular: escolhe o que vale avisar, cifra e entrega (Web Push, RFC 8291 e 8292). Sem dependências.
import { createCipheriv, createECDH, createPrivateKey, generateKeyPairSync, hkdfSync, randomBytes, sign } from "node:crypto";
import { CATEGORIES, FLEXIBLE, brl, brl0, addDays, counts, long, sum, weekday } from "./public/kit.js";
import { isPaid } from "./public/pagar.js";

const b64 = (b) => Buffer.from(b).toString("base64url"), raw = (s) => Buffer.from(s, "base64url");
/** Os serviços de aviso da Apple, do Google, da Mozilla e da Microsoft. O servidor não escreve para nenhum outro endereço. */
const HOSTS = [/\.push\.apple\.com$/, /^fcm\.googleapis\.com$/, /\.push\.services\.mozilla\.com$/, /\.notify\.windows\.com$/];

export function makeKeys() {
  const jwk = generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ format: "jwk" });
  return { jwk, publicKey: b64(Buffer.concat([Buffer.from([4]), raw(jwk.x), raw(jwk.y)])) };
}

/** Confere o que o navegador mandou. Volta null se não for um endereço de aviso de verdade. */
export function readSubscription(s) {
  try {
    const u = new URL(s.endpoint), { p256dh, auth } = s.keys;
    if (u.protocol !== "https:" || u.port || s.endpoint.length > 1000 || !HOSTS.some((h) => h.test(u.hostname))) return null;
    return raw(p256dh).length === 65 && raw(p256dh)[0] === 4 && raw(auth).length === 16 ? { endpoint: u.href, p256dh, auth } : null;
  } catch { return null; }
}

/** Só o aparelho que pediu o aviso consegue abrir. */
export function seal(text, sub, salt = randomBytes(16)) {
  const me = createECDH("prime256v1"), mine = me.generateKeys(), theirs = raw(sub.p256dh);
  const ikm = Buffer.from(hkdfSync("sha256", me.computeSecret(theirs), raw(sub.auth), Buffer.concat([Buffer.from("WebPush: info\0"), theirs, mine]), 32));
  const part = (info, n) => Buffer.from(hkdfSync("sha256", ikm, salt, Buffer.from(`Content-Encoding: ${info}\0`), n));
  const c = createCipheriv("aes-128-gcm", part("aes128gcm", 16), part("nonce", 12)), size = Buffer.alloc(4);
  size.writeUInt32BE(4096);
  return Buffer.concat([salt, size, Buffer.from([mine.length]), mine, c.update(text), c.update(Buffer.from([2])), c.final(), c.getAuthTag()]);
}

const tokens = new Map();
function authorization(endpoint, keys, site) {
  const aud = new URL(endpoint).origin, name = `${aud} ${site} ${keys.publicKey}`, old = tokens.get(name);
  if (old && Date.now() - old.at < 6 * 3_600_000) return old.value;
  const body = [{ typ: "JWT", alg: "ES256" }, { aud, exp: Math.trunc(Date.now() / 1000) + 12 * 3600, sub: site }].map((x) => b64(JSON.stringify(x))).join(".");
  const proof = sign("sha256", Buffer.from(body), { key: createPrivateKey({ key: keys.jwk, format: "jwk" }), dsaEncoding: "ieee-p1363" });
  const value = `vapid t=${body}.${b64(proof)}, k=${keys.publicKey}`;
  tokens.set(name, { at: Date.now(), value });
  return value;
}

/** "ok", "sumiu" quando o aparelho desligou os avisos, ou "falhou". */
export async function deliver(sub, note, { keys, site, fetcher = fetch }) {
  // O Safari sabe mostrar este formato até sem a página instalada. Nos outros, o sw.js mostra.
  const text = JSON.stringify({ web_push: 8030, notification: { title: note.title, body: note.body, lang: "pt-BR", tag: note.key, navigate: `${site}/#/${note.to}` } });
  try {
    const r = await fetcher(sub.endpoint, { method: "POST", redirect: "error", signal: AbortSignal.timeout(15_000), body: seal(text, sub),
      headers: { authorization: authorization(sub.endpoint, keys, site), "content-encoding": "aes128gcm", "content-type": "application/octet-stream", ttl: "43200", urgency: "normal" } });
    if (r.ok) return "ok";
    if (r.status === 404 || r.status === 410) return "sumiu";
    console.error("aviso:", r.status, (await r.text()).slice(0, 200));
  } catch (e) { console.error("aviso:", e.message); }
  return "falhou";
}

// MARK: O que vale avisar

/** O que aconteceu de ontem para trás até completar sete dias. */
function week(e) {
  const from = addDays(e.today, -7), list = e.data.transactions.filter((t) => t.day >= from && t.day < e.today && FLEXIBLE.includes(t.category) && counts(t));
  const by = FLEXIBLE.map((c) => [c, sum(list.filter((t) => t.category === c), (t) => -t.amount)]).sort((a, b) => b[1] - a[1]), total = sum(by, (x) => x[1]);
  return { total, top: by[0] };
}

/** Cada aviso tem uma chave, e a mesma chave só toca uma vez. */
export function notesFor(e, hour, invoices = []) {
  const s = e.data.settings, out = [], add = (key, title, body, to) => out.push({ key, title, body, to });
  if (hour < 8 || hour >= 22) return out;
  for (const i of e.data.incomes) {
    const got = e.data.transactions.filter((t) => t.incomeId === i.id && !t.ignored && t.day === e.today);
    if (!got.length) continue;
    const mine = e.open(e.current).filter((b) => e.payer(b, e.current)?.id === i.id), owed = sum(mine, (b) => e.billAmount(b, e.current));
    add(`caiu-${i.id}-${e.today}`, `${i.name} caiu: ${brl0(sum(got, (t) => t.amount))}`, owed > 0 ? `Separe ${brl0(owed)} pras contas desta entrada antes de gastar. Toque pra pagar uma por uma.` : "Já entrou no plano do mês.", owed > 0 ? "pagar" : "hoje");
  }
  for (const f of invoices) {
    const b = e.data.bills.find((x) => x.id === f.billId);
    if (f.due < e.today || (b && isPaid(e, f))) continue;
    add(`fatura-${f.id}`, `Chegou a fatura: ${b?.name ?? (f.payee || f.from)}`, `São ${brl(f.amount)}, com vencimento em ${long(f.due)}. ${b ? "O código já está pronto pra copiar." : "Diga de que conta ela é."}`, b ? "pagar" : "faturas");
  }
  for (const a of e.alerts) {
    if (a.kind === "late") add(`${a.id}-${Math.trunc(-a.days / 7)}`, a.title, a.body, "hoje");
    if (a.kind === "short") add(a.id, a.title, a.body, "hoje");
    if (a.kind === "due" && a.days <= 1) add(`${a.id}-${a.days}`, a.title, a.body, "hoje");
    if (a.kind === "pace" && s.limitAlert) add(a.id, a.title, a.body, `extrato/${a.category}`);
  }
  if (s.limitAlert) {
    for (const l of e.lines(e.current)) {
      if (l.isLimit && l.reference > 0 && l.over > 0) add(`passou-${l.category}-${e.current.key}`, `${CATEGORIES[l.category]} passou do limite`, `Foram ${brl0(l.spent)} de ${brl0(l.reference)}. Dá pra compensar em outra categoria até ${long(e.next.start)}.`, `extrato/${l.category}`);
    }
  }
  if (s.reminder) {
    const n = e.questions.length;
    if (n > 0 && hour >= 20) add(`conferir-${e.today}`, n === 1 ? "1 coisa pra conferir" : `${n} coisas pra conferir`, "Leva menos de um minuto.", "conferir");
    if (hour >= 9 && e.today >= addDays(e.next.start, -2) && !e.data.plans[e.next.key]?.done && e.data.incomes.length) add(`preparar-${e.next.key}`, `Prepare ${e.next.name}`, `O próximo salário cai em ${long(e.next.start)}. São 5 passos, já preenchidos.`, "preparar");
    if (hour >= 9 && weekday(e.today) === 1) {
      const { total, top } = week(e);
      if (total > 0) add(`semana-${e.today}`, `Sua semana: ${brl0(total)} no dia a dia`, `O maior foi ${CATEGORIES[top[0]].toLowerCase()}, com ${brl0(top[1])}. Hoje dá pra gastar ${brl0(e.safe.perDay)}.`, "mes");
    }
  }
  return out;
}

/** Muita coisa de uma vez vira um aviso só. */
export function bundle(notes) {
  if (notes.length < 2) return notes[0] ?? null;
  return { key: notes[0].key, title: notes[0].title, body: `E mais: ${notes.slice(1, 4).map((n) => n.title).join(". ")}.${notes.length > 4 ? ` E outros ${notes.length - 4}.` : ""}`, to: "hoje" };
}
