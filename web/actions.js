// O que o app do iPhone pede para mudar. O app diz o que a pessoa fez, e quem entende e grava é o servidor.
import { Engine, addStatement, answer, claim, identify, markPaid, newestFirst, noted, ofxBalance, parseDay, parseCSV, parseItems, parseNotice, parseOFX, pay, readData, receive, recategorize, setItems } from "./public/kit.js";
import { WHAT, readPix, toCopy } from "./public/pix.js";

/** Um pedido que não dá para atender. O texto vai para a pessoa. */
export class Problem extends Error {}

const BAD = new Set(["__proto__", "constructor", "prototype"]);
const plain = (x) => !!x && typeof x === "object" && !Array.isArray(x);
const find = (list, id) => list.findIndex((x) => x?.id === id);

/**
 * Aplica mudanças de campo, uma a uma, na versão mais nova. Cada passo do caminho é um campo ou o `id` de um item da lista:
 * { path: ["bills", "luz", "amount"], value: 14000 } troca, sem `value` apaga, e { path: ["bills"], add: {…} } põe na lista.
 * O que o app não conhece não vem na lista e continua como está.
 */
export function applyPatch(d, patch) {
  if (!Array.isArray(patch) || patch.length > 5000) throw new Problem("Não entendi essa mudança.");
  for (const op of patch) {
    if (!Array.isArray(op?.path) || !op.path.length || op.path.some((k) => typeof k !== "string" || BAD.has(k))) throw new Problem("Não entendi essa mudança.");
    let at = d;
    for (const k of op.path.slice(0, -1)) at = Array.isArray(at) ? at[find(at, k)] : plain(at) && Object.hasOwn(at, k) ? at[k] : undefined;
    // Outro aparelho apagou o que esta mudança mexia.
    if (at === undefined || at === null || typeof at !== "object") continue;
    const last = op.path.at(-1);
    if ("add" in op) {
      if (!plain(op.add) || typeof op.add.id !== "string") throw new Problem("Não entendi essa mudança.");
      const list = Array.isArray(at) ? at[find(at, last)] : (at[last] ??= []);
      if (Array.isArray(list) && find(list, op.add.id) < 0) list.push(op.add);
    } else if (Array.isArray(at)) {
      const i = find(at, last);
      if (i < 0) continue;
      if ("value" in op) at[i] = op.value; else at.splice(i, 1);
    } else if ("value" in op) at[last] = op.value;
    else delete at[last];
  }
  d.transactions.sort(newestFirst);
}

/** No app, "Já paguei" chega como uma marca na conta. Aqui ela vira a saída do dinheiro. */
export function payMarked(d, patch, day) {
  for (const { path, value } of patch) {
    if (path.length === 4 && path[0] === "bills" && path[2] === "marks" && value === "paid") markPaid(d, path[1], path[3], { day });
  }
}

const text = (x) => (typeof x === "string" ? x : "");

/** Lê um arquivo do Lastro, OFX ou CSV. */
export function readFile(raw) {
  try {
    const d = readData(JSON.parse(raw));
    if (d && (d.transactions.length || d.bills.length || d.incomes.length)) return { kind: "lastro", data: d };
  } catch { /* não é JSON */ }
  const isOFX = raw.includes("<STMTTRN>"), entries = isOFX ? parseOFX(raw) : parseCSV(raw);
  if (!entries.length) throw new Problem("Não achei lançamentos nesse arquivo. Aceito o arquivo do Lastro, OFX e CSV.");
  return { kind: "extrato", entries, balance: isOFX ? ofxBalance(raw) : null };
}

/** Muda `d` e devolve o que a tela precisa dizer. */
export const ACTIONS = {
  responder: (d, a) => { answer(d, a.id, a); },
  categoria: (d, a) => { recategorize(d, a.id, a.category, a.similar === true); },
  /** A entrada mudou de nome no extrato: procura o que já chegou dela. */
  reconhecer: (d, a) => {
    const i = d.incomes.find((x) => x.id === a.id);
    if (i) claim(d, i);
  },
  compras: (d, a) => { setItems(d, a.billId, Array.isArray(a.items) ? a.items : [], a.month); },
  recebi: (d, a) => { receive(d, { amount: a.amount, incomeId: a.incomeId, name: text(a.name), day: a.day }); },
  pagar: (d, a) => {
    if (!Number.isSafeInteger(a.amount) || a.amount <= 0 || !parseDay(a.day) || !/^\d{4}-\d{2}$/.test(a.month) || !d.bills.some((b) => b.id === a.billId)) throw new Problem("Não entendi esse pagamento.");
    pay(d, { billId: a.billId, month: a.month, amount: a.amount, day: a.day });
  },
  importar: (d, a) => {
    const f = readFile(text(a.text));
    if (f.kind !== "extrato") throw new Problem("Esse arquivo é do Lastro, não um extrato.");
    return { added: addStatement(d, f.entries, { balance: f.balance, cardId: a.cardId ?? null }).added };
  },
  trocar: (d, a) => {
    const f = readFile(text(a.text));
    if (f.kind !== "lastro") throw new Problem("Esse arquivo não é do Lastro.");
    for (const k of Object.keys(d)) delete d[k];
    Object.assign(d, f.data);
    if (a.start === true) d.settings.onboarded = false;
  },
};

/** Perguntas que não mudam nada. */
export const QUESTIONS = {
  comprar: (d, a, today) => {
    if (!Number.isSafeInteger(a.amount) || !Number.isInteger(a.times) || a.times < 1 || a.times > 99) throw new Problem("Não entendi o valor.");
    const p = new Engine(d, today).canBuy(a.amount, a.times);
    return { ...p, months: p.months.map((m) => ({ ...m, cycle: m.cycle.key })) };
  },
  recebi: (d, a) => {
    const n = noted(d, a);
    return { noted: n && { id: n.t.id, same: n.same } };
  },
  /** O mesmo código com outro valor. Parte do código que está na tela, porque ele pode ser da fatura e não da chave guardada. */
  pix: (d, a) => ({ code: (Number.isSafeInteger(a.amount) && a.amount > 0 && toCopy(text(a.code), { name: "", amount: a.amount })?.text) || null }),
  /** Que chave ou código é este. Com dúvida entre CPF e celular, vêm as duas opções. */
  chave: (d, a) => {
    const p = readPix(text(a.text)), one = (x) => ({ kind: x.kind, name: x.name, save: x.save, what: WHAT[x.kind] ?? WHAT.chave });
    return { options: !p ? [] : p.kind === "duvida" ? p.options.map(one) : [one(p)] };
  },
  aviso: (d, a) => {
    const n = parseNotice(text(a.text)), hit = n && identify(n.party);
    return { notice: n && { amount: n.amount, title: hit.title, category: hit.category ?? (n.kind === "pixRecebido" ? "renda" : "pessoas") } };
  },
  compras: (d, a) => ({ items: parseItems(text(a.text), a.month) }),
  arquivo: (d, a) => {
    const f = readFile(text(a.text));
    return f.kind === "lastro" ? { kind: f.kind, transactions: f.data.transactions.length, bills: f.data.bills.length, incomes: f.data.incomes.length } : { kind: f.kind, transactions: f.entries.length };
  },
};
