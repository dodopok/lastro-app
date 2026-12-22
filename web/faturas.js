// As faturas que o script do Gmail manda. O servidor confere o código e liga cada uma à conta certa. Nunca paga nada.
import { createHash } from "node:crypto";
import { dayOf, parseDay, parseLoose, stamp } from "./public/kit.js";
import { readPix } from "./public/pix.js";

const KEEP = 60;
const clean = (x, max) => (typeof x === "string" ? x.replace(/\s+/g, " ").trim().slice(0, max) : "");

/** Lê o que o script mandou. Devolve null se o código estiver incompleto ou faltar valor ou vencimento. */
export function readInvoice(body, now = new Date()) {
  const pix = readPix(clean(body.codigo, 600)), from = clean(body.de, 120).toLowerCase(), number = clean(body.conta, 40);
  const br = /^(\d{2})\/(\d{2})\/(\d{4})$/.exec(clean(body.vencimento, 12)), due = br && parseDay(`${br[3]}-${br[2]}-${br[1]}`);
  const amount = parseLoose(clean(body.valor, 20)) ?? pix?.amount ?? null, at = new Date(clean(body.data, 30));
  if (!pix || !["fatura", "fixo", "boleto"].includes(pix.kind) || !from || !due || !(amount > 0 && amount < 100_000_000)) return null;
  return { id: createHash("sha256").update(pix.save).digest("hex").slice(0, 16), from, number, code: pix.save, payee: pix.kind === "boleto" ? "" : pix.name, amount, due, sent: dayOf(at <= now ? at : now), at: stamp(now),
    ...(body.conferido !== true && { doubt: "remetente" }) };
}

export const accountKey = (f) => `${f.from}|${f.number}`;
const same = (a, b) => accountKey(a) === accountKey(b);

/** Guarda a fatura e liga à conta se já souber qual é. Devolve null quando ela já estava aqui.
 *  Só liga sozinha se o remetente foi conferido, se ela diz o número da conta e se quem recebe é quem recebia antes. */
export function addInvoice(list, links, f) {
  if (list.some((x) => x.id === f.id)) return null;
  const before = list.find((x) => same(x, f) && x.payee && !x.doubt), one = { ...f };
  if (!one.doubt && before && f.payee && before.payee !== f.payee) Object.assign(one, { doubt: "recebedor", was: before.payee });
  if (!one.doubt && f.number && links[accountKey(f)]) one.billId = links[accountKey(f)];
  // A mesma cobrança mandada de novo com outro código: vale a última.
  const old = one.billId ? list.findIndex((x) => same(x, f) && x.due === f.due) : -1;
  if (old >= 0) list.splice(old, 1);
  list.unshift(one);
  list.length = Math.min(list.length, KEEP);
  return one;
}

/** A pessoa disse de que conta é. As outras do mesmo número vão junto, menos as que têm dúvida. */
export function linkInvoice(list, f, billId) {
  delete f.doubt;
  delete f.was;
  for (const x of list) if (x === f || (f.number && same(x, f) && !x.doubt && !x.billId)) x.billId = billId;
}

/** O valor da fatura mais nova passa a ser o da conta, para o que está separado bater com o que vai sair. */
export function useInvoice(d, list, billId) {
  const b = d.bills.find((x) => x.id === billId), f = list.filter((x) => x.billId === billId).sort((x, y) => (x.due < y.due ? 1 : -1))[0];
  if (b && f && !b.items?.length) b.amount = f.amount;
}
