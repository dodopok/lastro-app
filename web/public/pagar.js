// A lista de pagar já com o Pix de cada conta: a fatura do e-mail quando há uma, ou a chave guardada.
import { brl, long, toPay } from "./kit.js";
import { readPix } from "./pix.js";

/** A fatura já foi paga quando saiu o mesmo valor, para a mesma conta, depois que ela chegou. */
export const isPaid = (e, f) => e.data.transactions.some((t) => t.billId === f.billId && !t.ignored && t.day >= f.sent && t.amount === -f.amount);

/** O que a linha diz do Pix guardado. */
function note(pix, f, waits) {
  const p = readPix(pix);
  if (f) return `Fatura de ${brl(f.amount)}, vence em ${long(f.due)}${f.payee ? `. Pix pra ${f.payee}` : ""}`;
  if (waits) return "A fatura ainda não chegou por e-mail";
  if (!p) return pix ? "Não entendi o código guardado" : "Sem Pix guardado";
  if (p.kind === "duvida") return "Diga se a chave é CPF ou celular";
  if (p.kind === "fatura") return `Código de uma fatura só, pra ${p.name}`;
  return p.kind === "boleto" ? "Código de barras de uma conta só" : p.kind === "fixo" ? `Pix pra ${p.name}, já com o valor` : `${p.name}, já com o valor`;
}

/** O mesmo que `toPay`, com `pix`, `invoice`, `note` e `ready` em cada conta. `waiting` são as que esperam a fatura chegar. */
export function payList(e, { invoices = [], mail = null } = {}) {
  const r = toPay(e), used = new Set();
  const fill = (x) => {
    const mine = invoices.filter((f) => f.billId === x.b.id), p = readPix(x.b.pix);
    const f = mine.filter((i) => i.due >= x.cycle.start && !used.has(i.id) && !isPaid(e, i)).sort((a, b) => (a.due < b.due ? -1 : 1))[0] ?? null;
    if (f) used.add(f.id);
    // Quem tem chave que serve todo mês não espera fatura.
    const waits = !f && !!mail && mine.length > 0 && !["chave", "fixo", "duvida"].includes(p?.kind), pix = f ? f.code : waits ? null : x.b.pix ?? null;
    return { ...x, amount: f?.amount ?? x.amount, pix, invoice: f, waits, ready: !!readPix(pix) && readPix(pix).kind !== "duvida", note: note(pix, f, waits) };
  };
  const all = r.now.map(fill);
  return { now: all.filter((x) => !x.waits), waiting: all.filter((x) => x.waits), later: r.later.map((g) => ({ ...g, list: g.list.map(fill) })), paid: r.paid, soon: r.soon.map(fill), loose: invoices.filter((f) => !f.billId) };
}
