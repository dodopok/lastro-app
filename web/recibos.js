// Os recibos de assinatura que o script do Gmail manda. O servidor confere cada campo antes de guardar.
import { addDays, dayOf, parseDay, parseLoose, stamp } from "./public/kit.js";

const KEEP = 1500, DAYS = 800;
const clean = (x, max) => (typeof x === "string" ? x.replace(/\s+/g, " ").trim().slice(0, max) : "");

const cents = (x) => { const v = parseLoose(clean(x, 20)); return v > 0 && v < 100_000_000 ? v : null; };

/** Lê um recibo. Devolve null quando falta o serviço, o valor ou o dia. */
export function readReceipt(r, now = new Date()) {
  if (!r || typeof r !== "object") return null;
  const at = new Date(clean(r.data, 30)), id = clean(r.id, 60), name = clean(r.nome, 80), amount = cents(r.valor), today = dayOf(now);
  if (!/^[\w-]{4,60}$/.test(id) || !name || !amount || Number.isNaN(at.getTime()) || at > new Date(now.getTime() + 86_400_000)) return null;
  if (!["apple", "google", "stripe"].includes(r.de) || !["cobrada", "recusada", "confirmada"].includes(r.evento) || !["BRL", "USD"].includes(r.moeda)) return null;
  const said = parseDay(clean(r.dia, 10)), sent = dayOf(at), day = said && said <= addDays(sent, 1) && said >= addDays(sent, -10) ? said : sent, renews = parseDay(clean(r.renova, 10)), reais = r.moeda === "USD" ? cents(r.reais) : null;
  if (day < addDays(today, -DAYS)) return null;
  return { id, at: stamp(at), day, from: r.de, event: r.evento, name, amount, currency: r.moeda, ...(reais && { reais }), ...(/^\d{4}$/.test(r.cartao) && { card: r.cartao }),
    ...(["mes", "ano"].includes(r.periodo) && { every: r.periodo }), ...(renews && renews > day && renews <= addDays(day, 400) && { renews }) };
}

/** Junta os novos aos que já estavam. Devolve quantos entraram. */
export function addReceipts(book, list, now = new Date()) {
  const have = new Set(book.receipts.map((r) => r.id)), fresh = [];
  for (const r of list.slice(0, 200)) {
    const one = readReceipt(r, now);
    if (!one || have.has(one.id)) continue;
    have.add(one.id);
    fresh.push(one);
  }
  if (fresh.length) book.receipts = [...book.receipts, ...fresh].sort((a, b) => (a.at < b.at ? 1 : a.at > b.at ? -1 : 0)).slice(0, KEEP);
  return fresh.length;
}
