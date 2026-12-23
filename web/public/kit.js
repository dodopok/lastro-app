// As contas do Lastro. O servidor e o navegador usam este mesmo arquivo, e o app do iPhone recebe os resultados prontos (`view.js`).
// Dinheiro é sempre inteiro em centavos, dia é "2026-12-21" e instante é "2026-12-21T10:00:00Z", como no arquivo do app.
import { KNOWN } from "./merchants.js";

// MARK: Dinheiro

/** Arredonda como o Swift: meio vai para longe do zero. */
export const round = (x) => (x < 0 ? -Math.round(-x) : Math.round(x));
export const reais = (x) => round(x * 100);
const div = (cents, n) => round(cents / n);
export const sum = (list, f) => list.reduce((a, x) => a + f(x), 0);

const MINUS = "\u2212";
const two = (n) => String(n).padStart(2, "0");
const grouped = (n) => String(n).replace(/\B(?=(\d{3})+$)/g, ".");
export const digits = (c) => `${grouped(Math.trunc(Math.abs(c) / 100))},${two(Math.abs(c) % 100)}`;
/** "R$ 12.345,60" */
export const brl = (c) => `${c < 0 ? MINUS : ""}R$ ${digits(c)}`;
/** "R$ 1.235" */
export const brl0 = (c) => {
  const r = round(c / 100);
  return `${r < 0 ? MINUS : ""}R$ ${grouped(Math.abs(r))}`;
};

/** Texto de um campo ("1.234,5", "96") em centavos, ou null. */
export function parseMoney(text) {
  const parts = text.replace(/[. ]/g, "").split(",");
  if (parts.length > 2 || !/^\d*$/.test(parts[0])) return null;
  const frac = (parts[1] ?? "").slice(0, 2);
  if (!/^\d*$/.test(frac)) return null;
  return Number(parts[0] || "0") * 100 + Number(frac.padEnd(2, "0"));
}

/** Valor com moeda e em qualquer formato: "R$ 12,50", "12.50", "BRL 1,234.50". */
export function parseLoose(text) {
  const s = text.replace(/[^\d,.]/g, "").replace(/[,.]+$/, "");
  if (!/\d/.test(s)) return null;
  const i = Math.max(s.lastIndexOf(","), s.lastIndexOf("."));
  if (i >= 0 && s.length - i <= 3) return parseMoney(`${s.slice(0, i).replace(/\D/g, "")},${s.slice(i + 1)}`);
  return parseMoney(s.replace(/\D/g, ""));
}

// MARK: Dias

const DAY = 86_400_000;
const MONTHS = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"];
const WEEKDAYS = ["Domingo", "Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado"];
export const ymd = (d) => [Number(d.slice(0, 4)), Number(d.slice(5, 7)), Number(d.slice(8, 10))];
export const mkDay = (y, m, d) => `${y}-${two(m)}-${two(d)}`;
export const lastDay = (y, m) => new Date(Date.UTC(y, m, 0)).getUTCDate();
const ordinal = (d) => Date.parse(`${d}T00:00:00Z`) / DAY;
const fromOrdinal = (n) => new Date(n * DAY).toISOString().slice(0, 10);
export const addDays = (d, n) => fromOrdinal(ordinal(d) + n);
export function addMonths(d, n) {
  const [y, m, day] = ymd(d);
  const total = y * 12 + m - 1 + n;
  const ny = Math.trunc(total / 12), nm = (total % 12) + 1;
  return mkDay(ny, nm, Math.min(day, lastDay(ny, nm)));
}
/** Dias de a até b. */
export const daysUntil = (a, b) => ordinal(b) - ordinal(a);
export const weekday = (d) => new Date(`${d}T00:00:00Z`).getUTCDay();

export function parseDay(s) {
  const m = /^(\d{4})-(\d{1,2})-(\d{1,2})/.exec(s ?? "");
  if (!m) return null;
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  return mo >= 1 && mo <= 12 && d >= 1 && d <= lastDay(y, mo) ? mkDay(y, mo, d) : null;
}

const SP = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Sao_Paulo", year: "numeric", month: "2-digit", day: "2-digit" });
/** O dia em São Paulo naquele instante. */
export const dayOf = (date) => SP.format(date);
/** Instante sem milésimos, o formato que o app em Swift sabe ler. */
export const stamp = (date = new Date()) => `${date.toISOString().slice(0, 19)}Z`;
export const dayAt = (d, hour = 12) => stamp(new Date(ordinal(d) * DAY + (hour + 3) * 3_600_000));

export const monthName = (d) => MONTHS[ymd(d)[1] - 1];
export const long = (d) => `${ymd(d)[2] === 1 ? "1º" : ymd(d)[2]} de ${monthName(d)}`;
export const full = (d) => `${WEEKDAYS[weekday(d)]}, ${long(d)}`;
export const short = (d) => `${ymd(d)[2]}/${two(ymd(d)[1])}`;
export const cap = (s) => s.slice(0, 1).toUpperCase() + s.slice(1);

const FIXED = new Set(["01-01", "04-21", "05-01", "09-07", "10-12", "11-02", "11-15", "11-20", "12-25", "12-31"]);

export function easter(y) {
  const t = Math.trunc;
  const a = y % 19, b = t(y / 100), c = y % 100, d = t(b / 4), e = b % 4, f = t((b + 8) / 25), g = t((b - f + 1) / 3);
  const h = (19 * a + b - d - g + 15) % 30, i = t(c / 4), k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7;
  const n = h + l - 7 * t((a + 11 * h + 22 * l) / 451) + 114;
  return mkDay(y, t(n / 31), (n % 31) + 1);
}

/** Feriados nacionais, Carnaval e Corpus Christi, mais 31/12, quando o banco não abre. */
export const isHoliday = (d) => FIXED.has(d.slice(5)) || [-48, -47, -2, 60].includes(daysUntil(easter(ymd(d)[0]), d));
export const isBusinessDay = (d) => weekday(d) !== 0 && weekday(d) !== 6 && !isHoliday(d);

function businessDay(n, y, m, fromEnd) {
  const all = Array.from({ length: lastDay(y, m) }, (_, i) => mkDay(y, m, i + 1)).filter(isBusinessDay);
  if (fromEnd) all.reverse();
  return all[Math.min(Math.max(n, 1), all.length) - 1];
}

/** Regra de pagamento: { businessDay: { _0: 1 } }, { businessDayFromEnd: { _0: 2 } } ou { day: { _0: 5 } }. */
export const rule = { businessDay: (n) => ({ businessDay: { _0: n } }), fromEnd: (n) => ({ businessDayFromEnd: { _0: n } }), day: (n) => ({ day: { _0: n } }) };
export const ruleKind = (r) => Object.keys(r)[0];
export const ruleNumber = (r) => r[ruleKind(r)]._0;

export function ruleDate(r, y, m) {
  const n = ruleNumber(r);
  if (ruleKind(r) === "day") return mkDay(y, m, Math.min(Math.max(n, 1), lastDay(y, m)));
  return businessDay(n, y, m, ruleKind(r) === "businessDayFromEnd");
}

export function ruleText(r) {
  const n = ruleNumber(r);
  if (ruleKind(r) === "day") return `dia ${n}`;
  if (ruleKind(r) === "businessDay") return `${n}º dia útil`;
  return n === 1 ? "último dia útil" : n === 2 ? "penúltimo dia útil" : `${n}º dia útil antes do fim`;
}

// MARK: Categorias

export const CATEGORIES = {
  delivery: "Delivery", mercado: "Mercado", restaurantes: "Restaurantes e cafés", transporte: "Transporte", compras: "Compras",
  lazer: "Lazer", farmacia: "Farmácia", servicos: "Assinaturas e serviços", casa: "Casa", familia: "Família", dividas: "Dívidas",
  parcelas: "Parcelas", igreja: "Igreja", parceiro: "Pix em casal", saude: "Saúde", pessoas: "Pix pra pessoas", renda: "Entradas",
  proprias: "Entre suas contas", fatura: "Pagamento de fatura",
};
export const FLEXIBLE = ["delivery", "mercado", "restaurantes", "transporte", "compras", "lazer", "farmacia", "servicos"];
export const CHOICES = [...FLEXIBLE, "casa", "familia", "dividas", "parcelas", "igreja", "saude", "pessoas"];
export const isFlexible = (c) => FLEXIBLE.includes(c);
/** Dinheiro que só muda de lugar. */
export const isNeutral = (c) => c === "proprias" || c === "fatura";

export const isOut = (t) => t.amount < 0;
/** Entra nas somas de gasto e de renda. */
export const counts = (t) => !t.ignored && !t.refundPairId && !isNeutral(t.category);

/** Rótulo de Pix em casal: "mesada", "casa" ou "fatura:<cartão>". */
export const labelKey = (l) => (!l ? null : l.fatura ? `fatura:${l.fatura.cardId}` : Object.keys(l)[0]);
export const label = { mesada: () => ({ mesada: {} }), casa: () => ({ casa: {} }), fatura: (cardId) => ({ fatura: { cardId } }) };
export const questionKind = (t) => (t.question ? Object.keys(t.question)[0] : null);

export const newId = () => crypto.randomUUID().toUpperCase();

export const emptyData = () => ({
  version: 1,
  settings: { name: "", ownMatchers: [], onboarded: false, reminder: true, limitAlert: true, lock: false },
  incomes: [], bills: [], cards: [], limits: {}, transactions: [], rules: [], plans: {}, accounts: [], items: [], notices: [], forecasts: {},
});
export const emptyPlan = () => ({ extras: [], reserve: 0, debts: 0, done: false, reserveMoved: false, debtsMoved: false });

/** Aceita um arquivo do Lastro. Devolve null quando não é um. */
export function readData(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const d = { ...emptyData(), ...raw, settings: { ...emptyData().settings, ...raw.settings } };
  for (const k of ["incomes", "bills", "cards", "transactions", "rules", "accounts", "items", "notices"]) if (!Array.isArray(d[k])) return null;
  for (const k of ["limits", "plans", "forecasts"]) if (!d[k] || typeof d[k] !== "object" || Array.isArray(d[k])) return null;
  if (!d.transactions.every((t) => t.id && parseDay(t.day) && Number.isInteger(t.amount) && t.category in CATEGORIES)) return null;
  return d;
}

// MARK: Texto

/** Maiúsculas, sem acento e com espaços simples. */
export const key = (s) => s.normalize("NFD").replace(/\p{M}/gu, "").toUpperCase().split(/\s+/).filter(Boolean).join(" ");

/** Algum dos trechos aparece no texto? Trecho vazio nunca casa. */
export function matches(text, patterns) {
  if (!patterns?.length) return false;
  const t = key(text);
  return patterns.some((p) => {
    const k = key(p);
    return k && t.includes(k);
  });
}

const SMALL = new Set(["DE", "DA", "DO", "DAS", "DOS", "E"]);
const COMPANY = new Set(["LTDA", "LTDA.", "LT", "SA", "S.A.", "S.A", "S/A", "ME", "EIRELI", "EPP", "COMERCIO", "COMERCIAL", "COME", "COMERC", "CIA"]);

/** "PADARIA DO ZE LTDA" vira "Padaria do Ze". */
export function nameCase(s) {
  const words = s.split(/\s+/).filter(Boolean);
  while (words.length > 1) {
    const last = words.at(-1);
    if (!COMPANY.has(last.toUpperCase()) && !SMALL.has(last.toUpperCase()) && [...last].length !== 1) break;
    words.pop();
  }
  return words.map((w, i) => (i > 0 && SMALL.has(w.toUpperCase()) ? w.toLowerCase() : cap(w.toLowerCase()))).join(" ");
}

// MARK: Lojas

const GROCERY = ["SUPERMERC", "MERCADO", "EMPORIO", "SHOPPER", "ROLDAO", "SENDAS", "ASSAI", "CARREFOUR", "HIROT", "COMPANHIA BRASILEI", "HORTI", "SACOLAO", "PAO DE AC", "REDE INTEGRADA", "HORTUS"];
/** O que chega pelo iFood e não é comida. */
const GOODS = ["AMERICANAS", "UTILIDADES", "PRECOLANDIA", "PAPELARIA"];
const PHARMACY = ["DROGAR", "DROGA", "FARMA", "RAIA"];

/** Reconhece lojas comuns pelo texto do banco. */
export function identify(raw) {
  const k = key(raw);
  // iFood manda o nome da loja depois do asterisco.
  const mark = k.includes("IFD*") ? "IFD*" : k.includes("IFOOD *") ? "IFOOD *" : null;
  if (mark) {
    const store = k.slice(k.indexOf(mark) + mark.length).replace(/^[\d. ]+/, "");
    const name = nameCase(store);
    if (PHARMACY.some((p) => store.includes(p))) return { title: `iFood: ${name}`, category: "farmacia" };
    if (GROCERY.some((p) => store.includes(p))) return { title: `iFood: ${name}`, category: "mercado" };
    if (GOODS.some((p) => store.includes(p))) return { title: `iFood: ${name}`, category: "compras" };
    return { title: name ? `iFood: ${name}` : "iFood", category: "delivery" };
  }
  if (k.includes("IFOOD") || k.startsWith("IFD")) return { title: "iFood", category: "delivery" };
  for (const [needle, title, category] of KNOWN) {
    if (needle.startsWith("^") ? k.startsWith(needle.slice(1)) : k.includes(needle)) return { title: title ?? nameCase(cleanName(raw)), category };
  }
  return { title: nameCase(cleanName(raw)), category: null };
}

const PREFIXES = ["PIX ENVIADO", "PIX RECEBIDO", "PIX TRANSF", "PIX QRS", "PIX QR CODE", "PAGAMENTO DE PIX QR CODE", "COMPRA DÉBITO", "COMPRA DEBITO",
  "COMPRA CARTAO", "TED RECEBIDA", "RSCSS", "RSHOP", "INT ", "DEB AUTOR", "PAGAMENTO DE BOLETO", "PAG BOLETO", "PAY "];

/** Tira o que o banco cola em volta do nome. */
export function cleanName(raw) {
  let s = raw;
  for (const p of PREFIXES) if (s.toUpperCase().startsWith(p)) s = s.slice(p.length);
  s = s.replace(/^[ \-·*:]+|[ \-·*:]+$/g, "").replace(/\s*\d{2}\/\d{2}(\/\d{2,4})?$/, "");
  const star = s.indexOf("*");
  if (star >= 0 && star <= 4) s = s.slice(star + 1);
  return s || raw;
}

// MARK: Avisos do banco

const REFUSE = ["CODIGO", "TOKEN", "SENHA", "RECUSAD", "NEGAD", "NAO AUTORIZAD", "NAO FOI", "CANCELAD", "AGENDAD", "VENCE", "FECHOU", "FATURA FECHADA",
  "LIMITE DE", "OFERTA", "EMPRESTIMO", "CASHBACK", "GANHE", "PARCELE", "DISPONIVEL PARA", "PRE-APROVAD", "SIMULE", "CONTRATE", "INVISTA", "COBRANCA PIX"];
const VALUE = /R\$\s*((?:\d{1,3}(?:\.\d{3})+|\d+)(?:,\d{2})?)/;
const NOT_NAMES = ["SUA CONTA", "SEU CARTAO", "SEU PIX", "VALOR", "COMPRA", "DEBITO", "CREDITO"];

/** Lê o texto de um aviso. Devolve { kind, amount, party, cardHint } ou null quando não é gasto nem entrada. */
export function parseNotice(text) {
  const k = key(text), has = (...w) => w.some((x) => k.includes(x));
  if (has(...REFUSE)) return null;
  const amount = parseMoney(VALUE.exec(text)?.[1] ?? "x");
  if (!amount) return null;
  let kind;
  if (has("ESTORN", "DEVOLV", "REEMBOLS")) kind = "estorno";
  else if (has("RECEBEU", "PIX RECEBIDO", "RECEBIDO", "CAIU NA SUA CONTA", "DEPOSITO", "TED RECEBIDA")) kind = "pixRecebido";
  else if (has("COMPRA", "CARTAO", "DEBITO")) kind = "compra";
  else if (has("PIX", "TRANSFER")) kind = "pixEnviado";
  else if (has("PAGAMENTO", "PAGOU", "PAGO", "BOLETO")) kind = "pagamento";
  else return null;
  return { kind, amount, party: noticeParty(text, kind), cardHint: /FINAL\s*\d{4}/.exec(k)?.[0].slice(-4) ?? null };
}

/** O nome vem depois de "em", "para" ou "de". */
function noticeParty(text, kind) {
  const flat = text.split(/\s+/).filter(Boolean).join(" ");
  if (kind === "pixRecebido") {
    // "Ana Souza enviou R$ 80,00 para você": o nome vem antes do verbo.
    const name = /[^:.!]+(?=\s+(?:te\s+)?(?:enviou|mandou|transferiu)\b)/i.exec(flat)?.[0].trim();
    if (name?.length >= 2) return name;
  }
  for (const c of kind === "pixRecebido" ? ["de", "por"] : ["em", "no estabelecimento", "na loja", "para", "pra", "a", "de"]) {
    // O nome termina em data, hora, cartão, ponto final ou fim do texto.
    const re = new RegExp(`(?<=\\s)${c}\\s+(?!R\\$|\\d)(.+?)(?=\\s+(?:em \\d|no dia|dia \\d|às|as \\d|a partir|no valor|no cart|no d[eé]bito|no cr[eé]dito|com o cart|(?:para|no|do) (?:o |seu |teu )?cart|com cart|cart[aã]o|final \\d|foi|no app|de R\\$|R\\$|aprovad|realizad|via|por Pix)|[.!;,](?:\\s|$)|$)`, "i");
    const m = re.exec(flat);
    if (!m) continue;
    const name = m[0].slice(c.length).trim().replace(/^[.,;:!]+|[.,;:!]+$/g, "");
    if (name.length >= 2 && !NOT_NAMES.some((x) => key(name).startsWith(x))) return name;
  }
  // "Compra aprovada: R$ 72,57 IFOOD *LOJA": sobra o que vem depois do valor.
  const v = VALUE.exec(flat);
  const rest = flat.slice(v.index + v[0].length).replace(/^[ .,;:\-·]+|[ .,;:\-·]+$/g, "");
  return rest.length >= 2 && rest.length <= 40 && !/^\d/.test(rest) ? rest : "";
}

// MARK: Entrada de lançamentos

/** Pix menor que isto não vira pergunta. */
const ASK_ABOVE = 10_000;
const near = (a, b, percent) => Math.abs(a - b) * 100 <= b * percent;
const cmp = (a, b) => (a < b ? -1 : a > b ? 1 : 0);
/** Tira os campos vazios, porque o app em Swift não grava nulos. */
const compact = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined && v !== null));

/** Entre as entradas com esse nome, a que costuma cair mais perto deste dia. Quem paga pode ser o mesmo em duas delas. */
function expectedIncome(d, e, value) {
  const fits = (i) => i.tolerance === 0 || i.variable || [i.amount, ...Object.values(i.changes ?? {})].some((a) => near(value, a, i.tolerance) || Object.values(i.extras).some((x) => near(value, a + x.amount, 15)));
  return d.incomes.filter((i) => matches(e.raw, i.matchers) && fits(i)).reduce((a, i) => (!a || payGap(i, e.day) < payGap(a, e.day) ? i : a), null);
}

/** Caiu no dia do salário, de quem paga o salário, mas com outro valor. */
function changedIncome(d, e, value) {
  if (value < ASK_ABOVE) return null;
  return d.incomes.find((i) => {
    const usual = amountIn(i, e.day.slice(0, 7));
    return i.enabled && !i.variable && isActive(i, e.day.slice(0, 7)) && matches(e.raw, i.matchers) && payGap(i, e.day) <= 3 && value * 100 >= usual * 40 && value * 100 <= usual * 160
      && !d.transactions.some((t) => t.incomeId === i.id && Math.abs(daysUntil(t.day, e.day)) <= 12);
  }) ?? null;
}

const payGap = (i, day) => Math.min(...[-1, 0, 1].map((k) => {
  const [y, m] = ymd(addMonths(`${day.slice(0, 7)}-01`, k));
  return Math.abs(daysUntil(ruleDate(i.rule, y, m), day));
}));

/** Descobre o que é o lançamento. Quando não dá para saber, deixa uma pergunta. */
export function understand(d, e) {
  const hit = identify(e.raw), k = key(e.raw), out = e.amount < 0, value = Math.abs(e.amount);
  const t = {
    id: newId(), day: e.day, amount: e.amount, title: hit.title, raw: e.raw || hit.title, category: hit.category ?? "compras", source: e.source,
    accountId: e.accountId, cardId: e.cardId, providerId: e.providerId, installment: e.installment, installments: e.installments,
    ignored: false, edited: false, createdAt: e.createdAt ?? stamp(),
  };
  if (e.cardId) {
    t.spender = "casa";
    // No cartão, crédito sem ser estorno é a fatura sendo paga.
    if (!out && matches(e.raw, ["PAGAMENTO", "PAGTO", "PGTO"])) t.category = "fatura";
  }

  // 1. Salários e outras entradas esperadas. Vêm antes do que foi ensinado: uma regra pelo nome não pode esconder o salário.
  if (!out) {
    const income = expectedIncome(d, e, value);
    if (income) return compact({ ...t, title: income.name, category: "renda", incomeId: income.id });
  }

  // 2. O que a pessoa já ensinou.
  const r = d.rules.find((x) => x.incoming === !out && matches(e.raw, [x.pattern]) && (x.near == null || near(value, x.near, 15)));
  if (r) {
    t.category = r.category;
    t.billId = r.billId;
    t.label = r.label;
    const b = d.bills.find((x) => x.id === r.billId);
    if (b) t.title = b.name;
    return compact(t);
  }

  const changed = !out && changedIncome(d, e, value);
  if (changed) return compact({ ...t, title: changed.name, category: "renda", incomeId: changed.id, question: { incomeChange: { incomeId: changed.id } } });

  // 3. Contas fixas.
  const isPartner = !!d.partner && matches(e.raw, d.partner.matchers);
  if (out && !e.cardId) {
    const candidates = d.bills.filter((b) => matches(e.raw, b.matchers));
    if (candidates.length) {
      const b = candidates.reduce((a, x) => (Math.abs(value - x.amount) < Math.abs(value - a.amount) ? x : a));
      // O que se paga em parcelas a uma pessoa muda de mês para mês.
      if (near(value, b.amount, 35) || (b.items?.length && value * 5 >= b.amount)) {
        t.title = b.name;
        t.category = b.cardId ? "fatura" : b.category;
        t.billId = b.id;
        if (b.cardId) t.label = label.fatura(b.cardId);
        if (b.id === d.partner?.allowanceBillId) t.label = label.mesada();
        return compact(t);
      }
      // Mesmo destino, valor estranho: confirma antes de dar baixa.
      if (!isPartner && value >= ASK_ABOVE) return compact({ ...t, category: b.category, question: { bill: { billId: b.id } } });
    }
    const c = d.cards.find((x) => matches(e.raw, x.matchers));
    if (c) {
      return compact({ ...t, title: `Fatura ${c.name}`, category: "fatura", label: label.fatura(c.id), billId: d.bills.find((b) => b.cardId === c.id)?.id });
    }
  }

  // 4. Pix entre o casal.
  if (isPartner) return compact({ ...t, title: d.partner.name, category: "parceiro", question: out && value >= ASK_ABOVE ? { partnerPix: {} } : null });

  // 5. Dinheiro indo de uma conta sua para outra, e rendimento automático.
  const own = matches(e.raw, d.settings.ownMatchers);
  if (own || matches(e.raw, ["REND PAGO APLIC", "RENDIMENTOS", "COFRINHO", "APLICACAO AUT"])) {
    return compact({ ...t, title: own ? "Entre suas contas" : "Rendimento da conta", category: "proprias" });
  }
  // Saque muda de lugar. O gasto é o que a pessoa anotar em dinheiro.
  if (out && k.includes("SAQUE")) return compact({ ...t, title: "Saque em dinheiro", category: "proprias" });

  // 6. O resto.
  const ask = value >= ASK_ABOVE;
  if (!out) {
    if (/ESTORNO|DEVOLV|AJUSTE/.test(k) || e.cardId) return compact(t);
    t.category = "renda";
    if (ask) t.question = { incoming: {} };
  } else if (!hit.category) {
    if (/PIX|TRANSF|TED/.test(k)) t.category = "pessoas";
    else if (k.includes("COMPRA") || e.cardId) t.category = "restaurantes";
    if (ask) t.question = { outgoing: {} };
  }
  return compact(t);
}

/** O que a pessoa anotou em "Recebi" ou em "Pagar as contas". Fica assim até o banco mostrar. */
const BY_HAND = "ANOTADO À MÃO";
export const isByHand = (t) => t.source === "aviso" && t.raw === BY_HAND;

/** O que foi anotado em "Recebi" e agora chegou pelo banco. O valor digitado pode ser aproximado, então vale a entrada. */
function handTwin(d, e, taken) {
  if (e.cardId) return -1;
  if (isOut(e)) return paidTwin(d, e, taken);
  let best = null;
  d.transactions.forEach((t, i) => {
    // Fim de semana com feriado empurra a data do banco em até 4 dias.
    const gap = Math.abs(daysUntil(t.day, e.day));
    if (!isByHand(t) || taken.has(t.id) || gap > 4 || !(t.amount === e.amount || sameIncome(d, t, e))) return;
    const rank = (t.amount === e.amount ? 0 : 100) + gap;
    if (!best || rank < best.rank) best = { i, rank };
  });
  return best ? best.i : -1;
}

/** O que foi marcado em "Pagar as contas" e agora chegou pelo banco. Sem valor igual, só junta quando o nome é o da conta. */
function paidTwin(d, e, taken) {
  let best = null;
  d.transactions.forEach((t, i) => {
    const gap = Math.abs(daysUntil(t.day, e.day));
    if (!isByHand(t) || !isOut(t) || taken.has(t.id) || gap > 4) return;
    const named = matches(e.raw, d.bills.find((b) => b.id === t.billId)?.matchers), off = Math.abs(t.amount - e.amount);
    if (off ? !named || !near(-e.amount, -t.amount, 35) : !named && isFlexible(identify(e.raw).category)) return;
    const rank = [off ? 1 : 0, named ? 0 : 1, off, gap];
    if (!best || rank.reduce((a, x, n) => a || x - best.rank[n], 0) < 0) best = { i, rank };
  });
  return best ? best.i : -1;
}

function sameIncome(d, t, e) {
  const i = d.incomes.find((x) => x.id === t.incomeId);
  if (!i || !matches(e.raw, i.matchers)) return false;
  // Quem paga pode ser o mesmo em duas entradas.
  const known = expectedIncome(d, e, e.amount);
  if (known) return known.id === i.id && (!i.variable || near(e.amount, t.amount, 15));
  return e.amount * 100 >= t.amount * 40 && e.amount * 100 <= t.amount * 160;
}

/** O que já está anotado e pode ser este mesmo recebimento. Com `same`, anotar de novo seria em dobro. */
export function noted(d, { incomeId, amount, day }) {
  const list = d.transactions.filter((t) => !isOut(t) && !t.cardId && !t.refundPairId && !t.ignored && Math.abs(daysUntil(t.day, day)) <= 4);
  const same = list.find((t) => t.amount === amount && (!t.incomeId || !incomeId || t.incomeId === incomeId));
  if (same) return { t: same, same: true };
  const other = incomeId && list.find((t) => t.incomeId === incomeId);
  return other ? { t: other, same: false } : null;
}

/** Anota um dinheiro que caiu na conta antes de o banco mostrar. Conta no saldo e espera o banco confirmar. */
export function receive(d, { amount, incomeId, name, day, at = new Date() }) {
  if (!(amount > 0) || noted(d, { incomeId, amount, day })?.same) return null;
  const i = d.incomes.find((x) => x.id === incomeId);
  const t = compact({ id: newId(), day, amount, title: i?.name ?? (name || "Recebimento"), raw: BY_HAND, category: "renda", source: "aviso", incomeId: i?.id, ignored: false, edited: true, createdAt: stamp(at) });
  d.transactions.push(t);
  d.transactions.sort(newestFirst);
  return t;
}

/** Marca uma conta como paga agora, com o valor que saiu. Desconta do saldo e espera o banco confirmar. */
export function pay(d, { billId, month, amount, day, at = new Date() }) {
  const b = d.bills.find((x) => x.id === billId);
  if (!b || !(amount > 0)) return null;
  const more = { title: b.name, category: b.cardId ? "fatura" : b.category, billId: b.id,
    label: b.cardId ? label.fatura(b.cardId) : b.id === d.partner?.allowanceBillId ? label.mesada() : undefined };
  // O aviso do banco pode ter chegado antes, sem dizer de que conta era.
  let t = d.transactions.find((x) => x.amount === -amount && !x.billId && !x.cardId && !x.refundPairId && !x.ignored && x.source !== "manual" && !isFlexible(x.category) && Math.abs(daysUntil(x.day, day)) <= 1);
  const old = t && { ...t };
  if (t) {
    Object.assign(t, compact(more), { edited: true });
    delete t.question;
  } else {
    t = compact({ id: newId(), day, amount: -amount, raw: BY_HAND, source: "aviso", ignored: false, edited: true, createdAt: stamp(at), ...more });
    d.transactions.push(t);
    d.transactions.sort(newestFirst);
  }
  const e = new Engine(d, day), c = e.cycles.find((x) => x.key === month);
  if (!c || e.state(b, c).kind === "paid") return t;
  // O pagamento contaria para outro mês. Aí vale só a marca, como em Contas.
  if (old) {
    for (const k of Object.keys(t)) delete t[k];
    Object.assign(t, old);
  } else d.transactions = d.transactions.filter((x) => x !== t);
  b.marks[month] = "paid";
  return null;
}

/** "Já paguei", dito fora da tela de pagar: sai do saldo agora, com o valor do plano. Em mês que ainda não chegou, fica só a marca. */
export function markPaid(d, billId, month, { day, at = new Date() }) {
  const b = d.bills.find((x) => x.id === billId);
  if (!b) return null;
  const e = new Engine(d, day), c = [e.before(e.current), e.current].find((x) => x?.key === month);
  delete b.marks[month];
  if (c && e.payments(b, c).length) return null;
  const t = c ? pay(d, { billId, month, amount: e.billAmount(b, c), day, at }) : null;
  if (!t) b.marks[month] = "paid";
  return t;
}

/** A conta volta para a lista, e o que foi anotado à mão volta para o saldo. */
export function unmarkPaid(d, billId, month, day) {
  const b = d.bills.find((x) => x.id === billId), e = new Engine(d, day), c = e.cycles.find((x) => x.key === month);
  if (!b) return;
  const byHand = new Set(c ? e.payments(b, c).filter(isByHand) : []);
  delete b.marks[month];
  d.transactions = d.transactions.filter((t) => !byHand.has(t));
}

/** O mesmo gasto que já está aqui por outro caminho. */
function twin(d, e, taken) {
  let best = null;
  d.transactions.forEach((t, i) => {
    if (t.amount !== e.amount || taken.has(t.id)) return;
    // A conta marcada como paga já teve a vez dela em paidTwin.
    if (isByHand(t) && isOut(t)) return;
    // Dois lançamentos do mesmo banco são dois gastos, mesmo com valor igual.
    if (e.providerId && t.providerId && t.source === e.source) return;
    if (e.cardId && t.cardId && e.cardId !== t.cardId) return;
    // Compra no cartão e débito na conta só se confundem quando um deles é aviso, que nem sempre diz de onde saiu.
    if (!e.cardId !== !t.cardId && e.source !== "aviso" && t.source !== "aviso") return;
    let window = 1;
    if (e.source === "aviso") {
      if (t.source === "aviso") {
        // Apple Pay e aviso do banco falam da mesma compra com minutos de diferença.
        if (Math.abs(Date.parse(t.createdAt) - Date.parse(e.createdAt)) >= 600_000) return;
      } else window = 0; // Aviso novo de valor igual ao de ontem é gasto novo.
    } else if (t.source === "manual" || t.source === "aviso") window = 3;
    else if (e.source === "manual") return;
    const distance = Math.abs(daysUntil(t.day, e.day));
    if (distance <= window && (!best || distance < best.distance)) best = { i, distance };
  });
  return best ? best.i : -1;
}

export const newestFirst = (a, b) => cmp(b.day, a.day) || cmp(b.createdAt, a.createdAt) || cmp(b.id, a.id);

/** Uma regra com o nome da própria pessoa pegaria todo Pix entre as contas dela como se fosse renda. */
const tooBroad = (d, pattern, incoming) => incoming && [...d.settings.ownMatchers, ...d.incomes.flatMap((i) => i.matchers)].some((m) => key(m).includes(pattern));

/** Só letras e números, para comparar "-IFD E" com "Ifd*e". */
const letters = (s) => key(s).replace(/[^A-Z0-9]/g, "");

/** Tira a conta marcada como paga que o banco já mostrou, até com outro valor. */
const settle = (d) => {
  d.transactions = d.transactions.filter((t) => !(isByHand(t) && isOut(t) && t.billId && d.transactions.some((x) => x.billId === t.billId && x.source === "banco" && !x.ignored && Math.abs(daysUntil(x.day, t.day)) <= 4)));
};

/** Tira o que atrapalha as contas: regra larga demais e o que veio do arquivo e o banco repetiu com outra data. */
export function repair(d) {
  d.rules = d.rules.filter((r) => !tooBroad(d, r.pattern, r.incoming));
  settle(d);
  const taken = new Set(), gone = new Map();
  for (const t of d.transactions) {
    if (t.source !== "arquivo" || t.cardId || Math.abs(t.amount) < 100) continue;
    const same = d.transactions.filter((x) => x.source === "banco" && !x.cardId && x.amount === t.amount && !taken.has(x.id) && Math.abs(daysUntil(x.day, t.day)) <= 4 && letters(x.raw) === letters(t.raw))
      .sort((a, b) => Math.abs(daysUntil(a.day, t.day)) - Math.abs(daysUntil(b.day, t.day)))[0];
    if (!same) continue;
    taken.add(same.id);
    gone.set(t.id, same.id);
    for (const k of ["billId", "incomeId", "label", "refundPairId"]) if (t[k] != null && same[k] == null) same[k] = t[k];
    if (t.edited && !same.edited) Object.assign(same, { category: t.category, title: t.title, ignored: t.ignored, edited: true });
  }
  if (!gone.size) return;
  d.transactions = d.transactions.filter((t) => !gone.has(t.id));
  for (const t of d.transactions) if (gone.has(t.refundPairId)) t.refundPairId = gone.get(t.refundPairId);
}

/** Liga a uma entrada o que já tinha chegado dela. */
export function claim(d, i) {
  for (const t of d.transactions) {
    if (isOut(t) || t.incomeId || t.refundPairId || t.cardId || !matches(t.raw, i.matchers)) continue;
    if (expectedIncome({ ...d, incomes: [i] }, t, t.amount)) Object.assign(t, { incomeId: i.id, title: i.name, category: "renda", question: undefined });
    if (t.question === undefined) delete t.question;
  }
}

/** Coloca lançamentos do banco nos dados, sem repetir e já entendidos. Muda `d`. */
export function ingest(d, entries) {
  repair(d);
  const known = new Set(d.transactions.map((t) => t.providerId).filter(Boolean)), taken = new Set(), fresh = new Set();
  const result = { added: 0, confirmed: 0, questions: 0 };
  for (const e of [...entries].sort((a, b) => cmp(a.day, b.day) || cmp(a.raw, b.raw))) {
    if (e.providerId) {
      if (known.has(e.providerId)) continue;
      known.add(e.providerId);
    }
    const hand = handTwin(d, e, taken), i = hand >= 0 ? hand : twin(d, e, taken);
    if (i >= 0) {
      const t = d.transactions[i];
      taken.add(t.id);
      if (e.source === "banco" || t.source === "aviso" || t.source === "manual") confirm(t, e);
      result.confirmed += 1;
      continue;
    }
    const t = understand(d, e);
    taken.add(t.id);
    fresh.add(t.id);
    d.transactions.push(t);
    result.added += 1;
  }
  if (fresh.size) {
    pairRefunds(d);
    groupSplits(d, fresh);
  }
  settle(d);
  d.transactions.sort(newestFirst);
  result.questions = d.transactions.filter((t) => fresh.has(t.id) && t.question).length;
  return result;
}

/** O banco manda no valor, no dia e na origem. A pessoa manda no resto. */
function confirm(t, e) {
  if (isByHand(t)) Object.assign(t, { amount: e.amount, raw: e.raw });
  for (const k of ["providerId", "accountId", "cardId", "installment", "installments"]) if (e[k] != null) t[k] = e[k];
  t.day = e.day;
  t.source = e.source;
}

/** Junta cada estorno com a compra dele. As duas somem das contas. */
function pairRefunds(d) {
  for (const t of d.transactions) {
    if (isOut(t) || t.refundPairId || t.edited || t.incomeId) continue;
    if (!/ESTORNO|DEVOLV/.test(key(t.raw)) && !(t.cardId && t.category !== "fatura")) continue;
    let best = null;
    for (const c of d.transactions) {
      if (!isOut(c) || c.refundPairId || c.amount !== -t.amount || c.billId || (c.cardId ?? null) !== (t.cardId ?? null)) continue;
      const gap = daysUntil(c.day, t.day);
      if (gap >= 0 && gap <= 60 && (!best || gap < best.gap)) best = { c, gap };
    }
    if (!best) continue;
    t.refundPairId = best.c.id;
    best.c.refundPairId = t.id;
    delete t.question;
    delete best.c.question;
  }
}

/** Vários Pix iguais no mesmo dia costumam ser uma vaquinha. Vira uma pergunta só. */
function groupSplits(d, fresh) {
  const groups = new Map();
  for (const t of d.transactions) {
    if (!fresh.has(t.id) || isOut(t) || t.category !== "renda" || t.incomeId || t.refundPairId) continue;
    const k = `${t.day}|${t.amount}`;
    groups.set(k, [...(groups.get(k) ?? []), t]);
  }
  for (const g of groups.values()) {
    if (g.length < 3) continue;
    const first = g.map((t) => t.id).sort(cmp)[0];
    for (const t of g) if (t.id === first) t.question = { split: { count: g.length } }; else delete t.question;
  }
}

const NOTICE_PREFIX = { compra: "COMPRA", pixEnviado: "PIX ENVIADO", pixRecebido: "PIX RECEBIDO", estorno: "ESTORNO", pagamento: "PAGAMENTO" };

/** Anota um aviso do banco. Devolve o lançamento quando criou um. Com `id`, o mesmo aviso mandado de novo não entra duas vezes. */
export function registerNotice(d, text, at = new Date(), id = null) {
  if (id && d.notices.some((n) => n.id === id)) return null;
  const n = parseNotice(text);
  if (!n) {
    logNotice(d, text, "ignorado", at, undefined, id);
    return null;
  }
  const amount = n.kind === "pixRecebido" || n.kind === "estorno" ? n.amount : -n.amount;
  return register(d, amount, `${NOTICE_PREFIX[n.kind]} ${n.party}`.trim(), n.cardHint, text, at, id);
}

/** Anota uma compra por aproximação, vinda da Carteira do iPhone. */
export function registerPurchase(d, amount, merchant, card, at = new Date(), id = null) {
  if (id && d.notices.some((n) => n.id === id)) return null;
  return amount > 0 ? register(d, -amount, `COMPRA ${merchant}`.trim(), card, `Apple Pay: ${brl(amount)} em ${merchant}`, at, id) : null;
}

function register(d, amount, raw, cardHint, text, at, id) {
  const before = new Set(d.transactions.map((t) => t.id));
  ingest(d, [{ cardId: cardHint ? cardFor(d, cardHint)?.id : undefined, day: dayOf(at), amount, raw, source: "aviso", createdAt: stamp(at) }]);
  const t = d.transactions.find((x) => !before.has(x.id)) ?? null;
  logNotice(d, text, t ? "anotado" : "repetido", at, t?.id, id);
  return t;
}

/** Acha o cartão pelo final ou pelo nome que a Carteira mostra. */
function cardFor(d, hint) {
  const h = key(hint);
  return d.cards.find((c) => {
    const a = d.accounts.find((x) => x.id === c.accountId);
    if (a && h.length === 4 && key(a.name).endsWith(h)) return true;
    const n = key(c.name);
    return h.length > 4 && (h.includes(n) || n.includes(h));
  });
}

function logNotice(d, text, outcome, at, transactionId, id) {
  d.notices.unshift(compact({ id: id ?? newId(), at: stamp(at), text, outcome, transactionId }));
  d.notices.length = Math.min(d.notices.length, 40);
}

// MARK: Respostas

/** Responde uma pergunta. Com `remember`, a próxima parecida já vem resolvida. */
export function answer(d, id, { category, billId, label: l, incomeId, change, remember = false }) {
  const t = d.transactions.find((x) => x.id === id);
  if (!t) return;
  const targets = questionKind(t) === "split"
    ? d.transactions.filter((x) => x.day === t.day && x.amount === t.amount && x.category === t.category) : [t];
  const bill = d.bills.find((b) => b.id === billId), income = d.incomes.find((i) => i.id === incomeId);
  if (income && change) changeIncome(d, income, t, change);
  for (const x of targets) {
    if (category) x.category = category;
    if (income) {
      x.incomeId = income.id;
      x.title = income.name;
      x.category = "renda";
    } else if (x.question?.incomeChange) delete x.incomeId;
    if (bill) {
      x.billId = bill.id;
      x.title = bill.name;
      x.category = bill.cardId ? "fatura" : bill.category;
    }
    if (l) {
      x.label = l;
      delete x.billId;
      if (l.fatura) {
        x.category = "fatura";
        const b = d.bills.find((y) => y.cardId === l.fatura.cardId);
        if (b) x.billId = b.id;
      } else {
        x.category = "parceiro";
        if (l.mesada && d.partner?.allowanceBillId) x.billId = d.partner.allowanceBillId;
      }
    }
    delete x.question;
    x.edited = true;
  }
  if (income && remember) {
    const pattern = key(cleanName(t.raw));
    if (pattern.length >= 3 && !matches(t.raw, income.matchers)) income.matchers.push(pattern);
  } else if (remember) learn(d, t);
}

/** O valor que caiu vira o novo normal, ou fica só neste mês. */
function changeIncome(d, i, t, how) {
  const month = new Engine(d, t.day).current.key, usual = amountIn(i, month), extra = i.extras[month]?.amount ?? 0;
  if (how === "always") i.changes = { ...i.changes, [month]: t.amount - extra };
  else i.extras[month] = { amount: t.amount - usual, reason: "valor diferente" };
}

/** Guarda a escolha como regra. Uma regra nova sobre o mesmo nome troca a antiga. */
export function learn(d, t) {
  const pattern = key(cleanName(t.raw));
  if (pattern.length < 3 || tooBroad(d, pattern, !isOut(t))) return;
  // Com a mesma pessoa, o valor é o que separa um motivo do outro.
  const close = (d.partner && matches(t.raw, d.partner.matchers)) || t.billId ? Math.abs(t.amount) : null;
  const who = nameCase(cleanName(t.raw)), bill = d.bills.find((b) => b.id === t.billId);
  const what = bill ? bill.name : t.label?.casa ? "gasto da casa"
    : t.label?.fatura ? `fatura ${d.cards.find((c) => c.id === t.label.fatura.cardId)?.name ?? "do cartão"}` : CATEGORIES[t.category];
  d.rules = d.rules.filter((r) => !(r.pattern === pattern && r.incoming === !isOut(t) && (r.near ?? null) === close));
  d.rules.unshift(compact({
    id: newId(), pattern, near: close, incoming: !isOut(t), category: t.category, billId: t.billId, label: t.label,
    text: close == null ? `${who}: ${what}` : `${who}, perto de ${brl0(close)}: ${what}`,
  }));
}

/** Troca a categoria de um lançamento e, se pedido, dos outros da mesma loja. */
export function recategorize(d, id, category, alsoSimilar) {
  const t = d.transactions.find((x) => x.id === id);
  if (!t) return;
  t.category = category;
  t.edited = true;
  delete t.question;
  if (!alsoSimilar) return;
  for (const x of d.transactions) if (x.title === t.title && !x.edited && !x.billId) x.category = category;
  learn(d, t);
}

// MARK: O que muda com o tempo

const monthIndex = (k) => Number(k.slice(0, 4)) * 12 + Number(k.slice(5, 7)) - 1;
/** "2027-01" com `n` meses a mais. */
export const shiftKey = (k, n) => {
  const i = monthIndex(k) + n;
  return `${Math.floor(i / 12)}-${two((i % 12) + 1)}`;
};
export const keyName = (k) => monthName(`${k}-01`);

/** O valor da entrada num mês, contando os aumentos até lá. */
export function amountIn(i, month) {
  const last = Object.keys(i.changes ?? {}).filter((k) => k <= month).sort().at(-1);
  return last ? i.changes[last] : i.amount;
}
/** Emprego que ainda não começou ou já acabou não conta. */
export const isActive = (i, month) => (!i.from || i.from <= month) && (!i.until || month <= i.until);

/** A entrada que vale naquele mês no lugar desta: quem saiu dá lugar a quem entrou. */
export function standIn(d, id, month) {
  let i = d.incomes.find((x) => x.id === id);
  for (let n = 0; i && n < 20; n += 1) {
    if (isActive(i, month)) return i;
    const at = i, before = !!i.from && month < i.from;
    i = before ? d.incomes.find((x) => x.id === at.replaces) : d.incomes.find((x) => x.replaces === at.id);
  }
  return null;
}

/** Qual parcela cai no mês, ou null se nenhuma cai. Sem total de parcelas, é todo mês. */
export function itemNumber(x, month) {
  const n = monthIndex(month) - monthIndex(x.first) + 1;
  return n >= 1 && (!x.count || n <= x.count) ? n : null;
}
export const itemsDue = (b, month) => sum((b.items ?? []).filter((x) => itemNumber(x, month)), (x) => x.amount);

/** Troca as compras de uma dívida e guarda na conta o valor do próximo mês a pagar. */
export function setItems(d, billId, items, month) {
  const b = d.bills.find((x) => x.id === billId);
  if (!b) return;
  b.items = items;
  if (!items.length) {
    delete b.items;
    delete b.itemsFrom;
    return;
  }
  b.itemsFrom ??= month;
  delete b.debtLeft;
  b.amount = itemsDue(b, month) || b.amount;
}

/** Lê uma lista colada, uma compra por linha: "Geladeira 3/10 249,90". A parcela escrita é a de `month`. */
export function parseItems(text, month) {
  return text.split(/\r?\n/).flatMap((line) => {
    const values = [...line.matchAll(/(?:R\$\s*)?(\d{1,3}(?:\.\d{3})+|\d+),(\d{2})(?!\d)/g)], v = values.at(-1);
    if (!v) return [];
    const amount = Number(v[1].replaceAll(".", "")) * 100 + Number(v[2]);
    let rest = line.slice(0, v.index) + line.slice(v.index + v[0].length);
    const part = [...rest.matchAll(/(\d{1,2})\s*(?:\/|de)\s*(\d{1,2})/gi)].filter((m) => Number(m[1]) >= 1 && Number(m[1]) <= Number(m[2])).at(-1);
    if (part) rest = rest.slice(0, part.index) + rest.slice(part.index + part[0].length);
    const monthly = /TODO MES|MENSAL|ASSINATURA/.test(key(rest));
    const title = rest.replace(/parcelas?|todo m[eê]s|mensal|R\$/gi, " ").replace(/\s+/g, " ").replace(/^[\s\-–:;,.•*()]+|[\s\-–:;,.•*()]+$/g, "");
    if (!amount) return [];
    return [compact({ id: newId(), title: title || "Compra", amount, count: part ? Number(part[2]) : monthly ? null : 1, first: shiftKey(month, part ? 1 - Number(part[1]) : 0) })];
  });
}

// MARK: Meses e contas

/** Todas as contas, feitas na hora a partir dos dados. Não guarda nada. */
export class Engine {
  constructor(data, today) {
    this.data = data;
    this.today = today;
    this.cycles = makeCycles(data, today);
    this.index = Math.max(0, this.cycles.findLastIndex((c) => c.start <= today));
    this.byCycle = new Map();
    let last = null;
    for (const t of data.transactions) {
      // A lista vem em ordem, então quase sempre é o mesmo mês do anterior.
      if (!last || t.day < last.start || t.day > last.end) last = this.cycles.find((c) => t.day >= c.start && t.day <= c.end);
      if (!last) continue;
      if (!this.byCycle.has(last.key)) this.byCycle.set(last.key, []);
      this.byCycle.get(last.key).push(t);
    }
  }

  get current() { return this.cycles[this.index]; }
  get next() { return this.cycle(1); }
  cycle(offset) { return this.cycles[Math.min(Math.max(this.index + offset, 0), this.cycles.length - 1)]; }
  get daysToNext() { return Math.max(1, daysUntil(this.today, this.next.start)); }
  /** Meses que têm lançamentos, do mais velho para o mais novo, e o atual. */
  get withData() { return this.cycles.slice(0, this.index + 1).filter((c) => c === this.current || this.byCycle.has(c.key)); }

  transactions(c) { return this.byCycle.get(c.key) ?? []; }
  spent(category, c) { return sum(this.transactions(c).filter((t) => t.category === category && counts(t)), (t) => -t.amount); }
  flexSpent(c) { return sum(FLEXIBLE, (k) => this.spent(k, c)); }

  /** Média dos últimos três meses fechados. Sem mês fechado, usa o atual. */
  average(category) {
    const base = this.averageBase;
    return div(sum(base, (c) => this.spent(category, c)), base.length);
  }

  get averageBase() {
    if (this.base) return this.base;
    const closed = this.withData.filter((c) => c !== this.current).slice(-3);
    // O primeiro mês com dados pode ter vindo pela metade.
    const first = this.data.transactions.reduce((a, t) => (!a || t.day < a ? t.day : a), null);
    const whole = closed.filter((c) => first && first <= addDays(c.start, 2));
    const base = whole.length ? whole : closed;
    if (base.length < 3 && Math.trunc((daysUntil(this.current.start, this.today) * 100) / Math.max(this.current.length, 1)) >= 70) base.push(this.current);
    return (this.base = base.length ? base : [this.current]);
  }

  /** O que sai por mês e nenhuma conta, entrada ou limite cobre. Pix que volta do par abate. */
  get outside() {
    const base = this.averageBase, mean = (f) => Math.max(0, div(sum(base, (c) => sum(this.transactions(c).filter((t) => counts(t) && !t.billId && !t.incomeId && !isFlexible(t.category) && t.category !== "renda" && f(t)), (t) => -t.amount)), base.length));
    const partner = mean((t) => t.category === "parceiro"), others = mean((t) => t.category !== "parceiro");
    return { partner, others, total: partner + others };
  }

  get flexAverage() { return sum(FLEXIBLE, (k) => this.average(k)); }

  /** Saldo das contas, com os avisos que chegaram depois da última leitura do banco. */
  get balance() {
    const accounts = this.data.accounts.filter((a) => a.kind === "conta");
    const read = accounts.map((a) => a.balanceAt).sort(cmp).at(-1);
    // Gasto em dinheiro sai da carteira, não da conta.
    const after = this.data.transactions.filter((t) => !t.cardId && !t.ignored && t.source === "aviso" && (!read || t.createdAt > read));
    return sum(accounts, (a) => a.balance) + sum(after, (t) => t.amount);
  }

  /** Saldo no fim de cada dia do mês, contado de trás para a frente. */
  balances(c) {
    const byDay = new Map();
    for (const t of this.data.transactions) if (!t.cardId && t.source !== "manual") byDay.set(t.day, (byDay.get(t.day) ?? 0) + t.amount);
    let value = this.balance;
    const out = [];
    for (let d = this.today > c.end ? this.today : c.end; d >= c.start; d = addDays(d, -1)) {
      if (d > this.today) continue;
      if (d <= c.end) out.push(value);
      value -= byDay.get(d) ?? 0;
    }
    return out.reverse();
  }

  /** Dias entre o salário cair e a conta ficar com menos de R$ 100. */
  daysUntilDry(c) {
    const i = this.balances(c).findIndex((v) => v < 10_000);
    return i < 0 ? null : i;
  }

  /** { kind: "paid", amount, day } · { kind: "skipped" } · { kind: "open" } */
  state(b, c) {
    const paid = this.payments(b, c);
    if (paid.length) return { kind: "paid", amount: sum(paid, (t) => -t.amount), day: paid.map((t) => t.day).sort(cmp).at(-1) };
    const mark = b.marks[c.key];
    return mark === "paid" ? { kind: "paid", amount: this.billAmount(b, c), day: null } : { kind: mark ?? "open" };
  }

  before(c) { return this.cycles[this.cycles.indexOf(c) - 1] ?? null; }
  own(b, c) { return this.transactions(c).filter((t) => t.billId === b.id && !t.ignored && isOut(t)); }

  /** A conta do mês passado ainda vale neste: a parcela já estava anotada, ou o vencimento cai depois que o salário chegou.
   *  Fora disso não cobra, para não inventar atraso. */
  lasts(b, old, c) {
    const day = this.dueDate(b, old);
    return !!day && this.billAmount(b, old) > 0 && ((!!b.itemsFrom && b.itemsFrom <= old.key) || day >= c.start);
  }

  /** O pagamento feito neste mês que quita o mês passado: bem antes do vencimento daqui, com a de lá sem pagamento no banco. */
  settlesPrevious(b, c) {
    const day = this.dueDate(b, c), old = this.before(c);
    if (!day || !old || b.marks[old.key] === "skipped") return null;
    const t = this.own(b, c).reduce((a, x) => (!a || x.day < a.day ? x : a), null);
    if (!t || t.day >= addDays(day, -5) || !this.lasts(b, old, c)) return null;
    const moved = this.settlesPrevious(b, old);
    return this.own(b, old).some((x) => x !== moved) ? null : t;
  }

  /** O que o banco mostra que pagou a conta deste mês, mesmo que tenha saído depois que o salário virou o mês. */
  payments(b, c) {
    const moved = this.settlesPrevious(b, c), mine = this.own(b, c).filter((t) => t !== moved), after = this.cycles[this.cycles.indexOf(c) + 1];
    const late = !mine.length && after ? this.settlesPrevious(b, after) : null;
    return late ? [late] : mine;
  }

  /** Contas do mês passado que ainda estão em aberto: { cycle, bills }, ou null. */
  get carried() {
    const old = this.before(this.current);
    const bills = old ? this.data.bills.filter((b) => this.lasts(b, old, this.current) && this.state(b, old).kind === "open") : [];
    return bills.length ? { cycle: old, bills } : null;
  }

  /** O mês em que a conta precisa de atenção: o passado, se ela ficou em aberto, ou o atual. */
  pending(b) {
    const old = this.carried;
    return old?.bills.some((x) => x.id === b.id) ? old.cycle : this.current;
  }

  /** As contas do mês. Uma dívida em parcelas some no mês em que não vence nada. */
  bills(c) { return this.data.bills.filter((b) => !b.items?.length || itemsDue(b, c.key) > 0 || this.state(b, c).kind === "paid"); }
  open(c) { return this.data.bills.filter((b) => this.state(b, c).kind === "open" && !(b.items?.length && !itemsDue(b, c.key))); }
  /** Quem paga a conta naquele mês, já contando troca de emprego. */
  payer(b, c) { return b.incomeId ? standIn(this.data, b.incomeId, c.key) : null; }

  /** O valor da conta no mês, já com o desconto da mesada. */
  billAmount(b, c) {
    if (b.items?.length) return itemsDue(b, c.key);
    const p = this.data.partner;
    if (!p?.discountOverflow || b.id !== p.allowanceBillId || c !== this.next) return b.amount;
    return Math.max(0, b.amount - this.allowanceOverflow(this.current));
  }

  /** O que já saiu para esta conta da última vez. */
  lastPaid(b) {
    for (const c of this.withData.reverse()) {
      const s = this.state(b, c);
      if (s.kind === "paid" && s.day) return { amount: s.amount, cycle: c };
    }
    return null;
  }

  /** O que já foi mandado e o que falta de uma dívida em parcelas. */
  tab(b) {
    const at = this.pending(b), now = at.key, settled = this.state(b, at).kind !== "open" || !itemsDue(b, now), from = settled ? this.next.key : now, start = b.itemsFrom ?? from;
    const sent = this.data.transactions.filter((t) => t.billId === b.id && !t.ignored && isOut(t));
    const items = (b.items ?? []).map((x) => {
      const before = monthIndex(from) - monthIndex(x.first), done = Math.max(0, x.count ? Math.min(x.count, before) : before);
      return { item: x, done, left: x.count ? (x.count - done) * x.amount : 0, end: x.count ? shiftKey(x.first, x.count - 1) : null };
    });
    let expected = 0, paid = 0;
    for (const c of this.cycles) {
      if (c.key < start || c.key >= from) continue;
      expected += itemsDue(b, c.key);
      const s = this.state(b, c);
      if (s.kind === "paid") paid += s.amount;
    }
    return { items, sent, total: sum(sent, (t) => -t.amount), left: sum(items, (x) => x.left), end: items.map((x) => (x.left > 0 ? x.end : null)).filter(Boolean).sort().at(-1) ?? null,
      from, months: Array.from({ length: 6 }, (_, n) => shiftKey(from, n)).map((k) => ({ key: k, amount: itemsDue(b, k) })), difference: paid - expected };
  }

  /** Quem já mandou dinheiro mais de uma vez e ainda não é uma entrada. */
  get unclaimed() {
    const by = new Map(), known = [...this.data.settings.ownMatchers, ...(this.data.partner?.matchers ?? []), "REND PAGO APLIC", "RENDIMENTOS", "COFRINHO"];
    for (const t of this.data.transactions) {
      if (isOut(t) || t.cardId || t.incomeId || t.refundPairId || t.ignored || isByHand(t) || !["renda", "proprias"].includes(t.category) || matches(t.raw, known)) continue;
      const k = key(cleanName(t.raw));
      if (k.length >= 3 && !known.some((m) => key(m).includes(k))) by.set(k, [...(by.get(k) ?? []), t]);
    }
    return [...by].filter(([, l]) => l.length > 1 && sum(l, (t) => t.amount) >= 50_000).map(([pattern, list]) => ({ pattern, list, total: sum(list, (t) => t.amount) })).sort((a, b) => b.total - a.total);
  }

  /** Entrada que varia só conta depois que cai. */
  incomeAmount(i, c) {
    if (i.variable) return this.receivedFrom(i, c);
    return isActive(i, c.key) ? amountIn(i, c.key) + (i.extras[c.key]?.amount ?? 0) : 0;
  }
  income(c) { return sum(this.data.incomes.filter((i) => i.enabled), (i) => this.incomeAmount(i, c)); }

  /** Os dois últimos recebimentos vieram diferentes do plano, para o mesmo lado. */
  drift(i) {
    // Um aumento já marcado para o mês que vem não é engano.
    if (!i.enabled || i.variable || !isActive(i, this.next.key) || amountIn(i, this.next.key) !== amountIn(i, this.current.key)) return null;
    const seen = this.withData.slice(-3).filter((c) => this.receivedFrom(i, c) > 0 && isActive(i, c.key)).slice(-2);
    if (seen.length < 2) return null;
    const got = seen.map((c) => this.receivedFrom(i, c) - (i.extras[c.key]?.amount ?? 0)), plan = this.incomeAmount(i, this.next) - (i.extras[this.next.key]?.amount ?? 0);
    const off = got.map((v) => v - plan);
    return off.every((v) => v * 100 > plan * 3) || off.every((v) => v * 100 < -plan * 3) ? got[1] : null;
  }

  /** Quando a entrada cai dentro do mês. */
  payday(i, c) {
    const first = `${c.start.slice(0, 7)}-01`;
    for (const m of [first, addMonths(first, 1)]) {
      const [y, mo] = ymd(m), d = ruleDate(i.rule, y, mo);
      if (d >= c.start && d <= c.end) return d;
    }
    return c.start;
  }

  /** O próximo recebimento desta entrada, ou o que acabou de vencer e ainda não caiu. */
  due(i) {
    const gap = (c) => Math.abs(daysUntil(this.payday(i, c), this.today));
    const c = [this.current, this.next].filter((x) => isActive(i, x.key) && this.receivedFrom(i, x) === 0).reduce((a, x) => (!a || gap(x) < gap(a) ? x : a), null) ?? this.next;
    return { cycle: c, amount: this.incomeAmount(i, c), gap: gap(c) };
  }
  receivedFrom(i, c) { return sum(this.transactions(c).filter((t) => t.incomeId === i.id && !t.ignored), (t) => t.amount); }
  received(c) { return sum(this.transactions(c).filter((t) => t.incomeId && t.category === "renda" && counts(t)), (t) => t.amount); }

  get limitsTotal() { return sum(FLEXIBLE, (k) => this.data.limits[k] ?? 0); }

  forecast(c) {
    const income = this.income(c);
    const bills = sum(this.data.bills.filter((b) => b.marks[c.key] !== "skipped"), (b) => this.billAmount(b, c));
    // Os limites ou, enquanto não há limite, a média do que se gasta.
    const limits = this.limitsTotal > 0 ? this.limitsTotal : this.flexAverage;
    const extras = sum(this.data.plans[c.key]?.extras ?? [], (x) => x.amount);
    return { income, bills, limits, extras, left: income - bills - limits - extras };
  }

  get limitsActive() {
    const from = this.data.settings.limitsFrom;
    return this.limitsTotal > 0 && (!from || this.today >= from || this.current.start >= from);
  }

  /** O menor entre o que a conta aguenta e o que os limites deixam. */
  get safe() {
    const c = this.current, old = this.carried;
    const openBills = sum(this.open(c), (b) => this.billAmount(b, c)) + (old ? sum(old.bills, (b) => this.billAmount(b, old.cycle)) : 0);
    const free = this.balance + this.coming(c) - openBills - held(this.data.plans[c.key]);
    if (free <= 0) return { perDay: 0, reason: "empty", openBills };
    const byBalance = div(free, this.daysToNext);
    if (!this.limitsActive) return { perDay: byBalance, reason: "balance", openBills };
    const left = this.limitsTotal - this.flexSpent(c) + this.spentToday;
    if (left <= 0) return { perDay: 0, reason: "over", openBills };
    const byLimit = div(left, this.daysToNext);
    return byLimit < byBalance ? { perDay: byLimit, reason: "limit", openBills } : { perDay: byBalance, reason: "balance", openBills };
  }

  get spentToday() { return sum(this.data.transactions.filter((t) => t.day === this.today && isFlexible(t.category) && counts(t)), (t) => -t.amount); }

  lines(c) {
    const isLimit = this.limitsActive && c === this.current;
    return FLEXIBLE.map((category) => {
      const spent = this.spent(category, c), reference = isLimit ? this.data.limits[category] ?? 0 : this.average(category);
      return { category, spent, reference, isLimit, over: spent - reference, progress: reference > 0 ? Math.max(spent, 0) / reference : spent > 0 ? 1 : 0 };
    }).filter((l) => l.spent > 0 || l.reference > 0).sort((a, b) => b.spent - a.spent);
  }

  partnerPix(c) {
    const p = this.data.partner;
    return p ? this.transactions(c).filter((t) => !t.ignored && matches(t.raw, p.matchers)) : [];
  }

  partnerSent(k, c) { return sum(this.partnerPix(c).filter((t) => isOut(t) && labelKey(t.label) === k), (t) => -t.amount); }

  allowanceOverflow(c) {
    const b = this.data.bills.find((x) => x.id === this.data.partner?.allowanceBillId);
    return b ? Math.max(0, this.partnerSent("mesada", c) - b.amount) : 0;
  }

  /** A fatura aberta: do dia seguinte ao último fechamento até o próximo. */
  invoice(card) {
    const closing = card.closingDay;
    if (!closing) return null;
    const on = (month, day) => {
      const [y, m] = ymd(month);
      return mkDay(y, m, Math.min(day, lastDay(y, m)));
    };
    const first = `${this.today.slice(0, 7)}-01`;
    let closes = on(first, closing);
    if (this.today > closes) closes = on(addMonths(first, 1), closing);
    const month = `${closes.slice(0, 7)}-01`, start = addDays(on(addMonths(month, -1), closing), 1);
    let due = on(month, card.dueDay ?? closing);
    if (due <= closes) due = on(addMonths(month, 1), card.dueDay ?? closing);
    const purchases = this.data.transactions.filter((t) => t.cardId === card.id && t.day >= start && t.day <= closes && t.category !== "fatura");
    return { closes, due, purchases, total: sum(purchases.filter((t) => !t.refundPairId && !t.ignored), (t) => -t.amount) };
  }

  /** Parcelas já assumidas nos próximos meses. O primeiro valor é o da fatura aberta. */
  committed(card, months = 4) {
    const inv = this.invoice(card);
    if (!inv) return [];
    const out = [inv.total, ...Array(Math.max(0, months - 1)).fill(0)];
    for (const t of inv.purchases) {
      if (t.refundPairId || t.ignored || !t.installment || !(t.installments > t.installment)) continue;
      for (let k = 1; k < months && t.installment + k <= t.installments; k += 1) out[k] -= t.amount;
    }
    return out;
  }

  canBuy(amount, n) {
    const times = Math.max(n, 1), part = div(amount, times), months = [];
    let without = 0, withIt = 0, worst = Infinity;
    for (let k = 1; k <= Math.max(3, Math.min(times, 12)); k += 1) {
      const c = this.cycle(k), left = this.forecast(c).left, after = left - (k <= times ? part : 0);
      months.push({ cycle: c, without: left, with: after });
      without += left;
      withIt += after;
      worst = Math.min(worst, withIt);
    }
    // A sobra de um mês cobre o aperto do outro, então vale o acumulado.
    const cushion = Math.max(Math.trunc(this.forecast(this.next).income / 20), 1);
    return { verdict: worst < 0 ? "no" : worst < cushion ? "tight" : "fits", months, installment: part };
  }

  get questions() { return this.data.transactions.filter((t) => t.question && !t.ignored).sort((a, b) => Math.abs(b.amount) - Math.abs(a.amount)); }
  /** Lançamentos do mês atual que o app entendeu sozinho. */
  get understood() { return this.transactions(this.current).filter((t) => !t.question).length; }

  /** Uma frase sobre o mês depois do próximo, que não tem os extras. */
  get nextMonthsText() {
    const after = this.cycle(2), left = this.forecast(after).left;
    return left < 0 ? `Em ${after.name} faltariam ${brl0(-left)}. Guarde a sobra ou corte mais no dia a dia.` : `Em ${after.name}, no mesmo plano, sobram ${brl0(left)}.`;
  }

  /** O dia em que a conta do mês vence, uma vez por mês mesmo que o salário caia antes ou depois. Fim de semana e feriado passam pro próximo dia útil. */
  dueDate(b, c) {
    if (!b.dueDay) return null;
    const [from, until] = c.planned, first = `${from.slice(0, 7)}-01`;
    for (const m of [first, addMonths(first, 1)]) {
      const [y, mo] = ymd(m);
      let d = mkDay(y, mo, Math.min(b.dueDay, lastDay(y, mo)));
      if (d < from || d > until) continue;
      while (!isBusinessDay(d)) d = addDays(d, 1);
      return d;
    }
    return null;
  }

  /** O que ainda cai neste mês. */
  coming(c) {
    return sum(this.data.incomes.filter((i) => i.enabled && isActive(i, c.key) && this.receivedFrom(i, c) === 0 && this.payday(i, c) > this.today), (i) => this.incomeAmount(i, c));
  }

  /** Limites que cabem no que sobra do mês, tirando do que não é necessidade. Vazio se nem assim cabe. */
  fitLimits(c) {
    const f = this.forecast(c), room = f.income - f.bills - f.extras, now = (k) => (this.limitsTotal > 0 ? this.data.limits[k] ?? 0 : this.average(k));
    const keep = sum(NEEDED, now), rest = f.limits - keep;
    if (room <= keep || rest <= 0) return null;
    if (room >= f.limits) return Object.fromEntries(FLEXIBLE.map((k) => [k, now(k)]));
    return Object.fromEntries(FLEXIBLE.map((k) => [k, NEEDED.includes(k) ? now(k) : Math.trunc((now(k) * (room - keep)) / rest / 5000) * 5000]));
  }

  get alerts() { return alerts(this); }
  get advice() { return advice(this); }
}

/** O que ainda está na conta, mas já tem destino. */
export function held(p) {
  if (!p) return 0;
  return sum(p.extras.filter((x) => !x.paid), (x) => x.amount) + (p.reserveMoved ? 0 : p.reserve) + (p.debtsMoved ? 0 : p.debts);
}

/** O mês começa quando o salário principal cai e vai até a véspera do próximo. */
/** Cada mês leva o nome de quando cai a maior parte dos dias: salário do fim de dezembro abre janeiro. */
function makeCycles(data, today) {
  const main = data.incomes.find((i) => i.id === data.settings.anchorIncomeId) ?? data.incomes[0], starts = [];
  const byIncome = new Map();
  for (const t of data.transactions) if (t.incomeId && !t.ignored) byIncome.set(t.incomeId, [...(byIncome.get(t.incomeId) ?? []), t.day]);
  for (let offset = -14; offset <= 15; offset += 1) {
    const month = shiftKey(today.slice(0, 7), offset), anchor = main && (standIn(data, main.id, month) ?? largest(data, month) ?? main);
    const when = anchor?.rule ?? rule.day(1), early = ruleKind(when) === "businessDayFromEnd" || (ruleKind(when) === "day" && ruleNumber(when) > 15);
    const [y, m] = ymd(`${shiftKey(month, early ? -1 : 0)}-01`), predicted = ruleDate(when, y, m), received = byIncome.get(anchor?.id) ?? [];
    const far = (d) => Math.abs(daysUntil(d, predicted));
    const real = received.filter((d) => far(d) <= 9).reduce((a, d) => (a === null || far(d) < far(a) ? d : a), null);
    if (real) starts.push([real, true, month, predicted]);
    // Atrasou: o mês só vira quando o dinheiro cai, com até 3 dias de tolerância.
    else if (predicted <= today && daysUntil(today, predicted) > -4 && received.length) starts.push([addDays(today, 1), false, month, predicted]);
    else starts.push([predicted, false, month, predicted]);
  }
  const out = [];
  for (let i = 0; i + 1 < starts.length; i += 1) {
    const [start, got, month, from] = starts[i], [after, , , until] = starts[i + 1];
    if (start >= after) continue;
    const end = addDays(after, -1), name = keyName(month);
    out.push({ start, end, key: month, name, title: cap(name), year: Number(month.slice(0, 4)), received: got, planned: [from, addDays(until, -1)], length: daysUntil(start, end) + 1 });
  }
  return out;
}

/** Sem ninguém no lugar de quem saiu, a maior entrada daquele mês abre o mês. */
const largest = (d, month) => d.incomes.filter((i) => i.enabled && !i.variable && isActive(i, month)).reduce((a, i) => (!a || amountIn(i, month) > amountIn(a, month) ? i : a), null);

// MARK: Alertas

/** Mercado e farmácia são necessidade; o corte sai do resto. */
const NEEDED = ["mercado", "farmacia"];
export const listed = (names) => (names.length > 1 ? `${names.slice(0, -1).join(", ")} e ${names.at(-1)}` : names[0] ?? "");

/** O que tem prazo, do mais urgente para o menos. Cada um some quando a pessoa resolve. */
function alerts(e) {
  const d = e.data, c = e.current, late = [], due = [], out = [];
  const before = e.carried;
  for (const b of d.bills) {
    for (const x of before?.bills.includes(b) ? [before.cycle, c] : [c]) {
      const day = e.dueDate(b, x), amount = e.billAmount(b, x);
      if (!day || amount <= 0 || e.state(b, x).kind !== "open") continue;
      const days = daysUntil(e.today, day), one = { b, day, days, amount, month: x.key };
      if (days < 0) late.push(one); else if (day < e.next.start) due.push(one);
    }
  }
  const add = (kind, id, title, body, more = {}) => out.push({ kind, id, title, body, ...more });
  for (const x of late) {
    add("late", `late-${x.b.id}-${x.month}`, `${x.b.name}: venceu em ${long(x.day)}`, `São ${brl(x.amount)} no plano, e o atraso pode ter juros. Se já pagou, marque aqui.`, { billId: x.b.id, month: x.month, days: x.days });
  }
  const all = [...late, ...due], total = sum(all, (x) => x.amount), has = Math.max(0, e.balance) + e.coming(c);
  if (d.accounts.length && total > has) {
    add("short", `short-${c.key}`, `Faltam ${brl0(total - has)} pro que vence antes do salário`,
      `${listed([...new Set(all.map((x) => x.b.name))])}: ${brl(total)}. Você tem ${brl(has)} até ${long(e.next.start)}.`);
  }
  for (const x of due.filter((y) => y.days <= 3).sort((a, b) => a.days - b.days)) {
    add("due", `due-${x.b.id}-${x.month}`, `${x.b.name} vence ${x.days === 0 ? "hoje" : x.days === 1 ? "amanhã" : `em ${x.days} dias`}`,
      `São ${brl(x.amount)}, em ${long(x.day)}.${x.b.pix ? " O Pix pra pagar já está salvo." : ""}`, { billId: x.b.id, month: x.month, days: x.days });
  }
  const passed = daysUntil(c.start, e.today) + 1;
  for (const l of e.lines(c)) {
    if (!l.isLimit || passed < 5 || l.spent >= l.reference || l.spent * 2 < l.reference) continue;
    const ends = addDays(c.start, Math.trunc((passed * l.reference) / l.spent));
    if (daysUntil(ends, e.next.start) < 3) continue;
    add("pace", `pace-${l.category}-${c.key}`, `${CATEGORIES[l.category]} acaba antes do salário`,
      `Já foram ${brl0(l.spent)} de ${brl0(l.reference)}. Nesse ritmo, o limite termina em ${long(ends)}. Com ${brl0(div(-l.over, e.daysToNext))} por dia, dá até ${long(e.next.start)}.`, { category: l.category });
  }
  return out;
}

// MARK: Conselhos

/** Sugestões com o número que as sustenta, do maior para o menor efeito. */
function advice(e) {
  const out = [], d = e.data, next = e.next, after = e.cycle(2);
  const add = (kind, title, body, impact, more = {}) => out.push({ kind, title, body, impact, ...more });

  // Os meses à frente que não fecham, e quanto a sobra do próximo cobre.
  const ahead = [1, 2, 3, 4].map((n) => ({ c: e.cycle(n), f: e.forecast(e.cycle(n)) })), bad = ahead.filter((x) => x.f.left < 0);
  if (bad.length && d.incomes.length) {
    const { c, f } = bad[0], room = f.income - f.bills - f.extras, spare = Math.max(0, ahead[0].f.left), need = sum(bad, (x) => -x.f.left);
    const fit = e.fitLimits(bad.reduce((a, x) => (x.f.left < a.f.left ? x : a)).c), day = e.limitsTotal > 0 ? `seus limites somam ${brl0(f.limits)}` : `você costuma gastar ${brl0(f.limits)}`;
    const base = `Entram ${brl0(f.income)} e as contas levam ${brl0(f.bills + f.extras)}. ${room > 0 ? `Sobram ${brl0(room)} pro dia a dia, e ${day}.` : "As contas sozinhas já passam do que entra."}`;
    const more = spare >= need ? ` Guardar ${brl0(need)} de ${next.name} cobre ${bad.length === 1 ? "essa diferença" : `os ${bad.length} meses que não fecham até ${ahead[3].c.name}`}.` : "";
    add("gap", `${c.title} não fecha: faltam ${brl0(-f.left)}`, base + more, need, { month: c.key, reserve: spare >= need ? need : null, limits: fit });
  }

  for (const i of d.incomes) {
    const x = i.enabled && i.extras[next.key];
    // Quando o mês seguinte não fecha, o conselho de cima já diz quanto guardar.
    if (!x || x.amount <= 0 || bad.length) continue;
    const left = e.forecast(after).left;
    add("oneOff", `Guarde os ${brl0(x.amount)} a mais`, `Eles vêm de ${x.reason} e só aparecem em ${next.name}.${left < 0 ? ` Em ${after.name}, sem ele, faltam ${brl0(-left)}.` : ""}`,
      x.amount, { incomeId: i.id });
  }

  const day = e.flexAverage;
  if (day > 0 && (e.limitsTotal === 0 || e.limitsTotal > day)) {
    const left = e.income(after) - e.forecast(after).bills - day;
    add("dayToDay", `O dia a dia custa ${brl0(day)} por mês`, `É a soma de delivery, mercado, transporte, compras e saídas. ${
      left < 0 ? `No ritmo de hoje, ${after.name} fecha em ${brl0(left)}.` : "Um limite por categoria mostra cedo quando o mês aperta."}`, div(day, 5));
  }

  for (const l of e.lines(e.current)) {
    if (!l.isLimit || l.over <= 0 || l.reference <= 0) continue;
    add("overLimit", `${CATEGORIES[l.category]} passou ${brl0(l.over)} do limite`,
      `Você separou ${brl0(l.reference)} e já gastou ${brl0(l.spent)}. Dá pra compensar em outra categoria até ${long(next.start)}.`, l.over, { category: l.category });
  }

  for (const b of d.bills) {
    if (b.items?.length || b.id === d.partner?.allowanceBillId) continue;
    const paid = e.averageBase.map((c) => e.state(b, c)).filter((s) => s.kind === "paid" && s.day).map((s) => s.amount), usual = paid.length && div(div(sum(paid, (v) => v), paid.length), 100) * 100, off = usual - b.amount;
    if (paid.length < 2 || Math.abs(off) < 3000 || Math.abs(off) * 100 < b.amount * 15) continue;
    add("billAmount", `${b.name} costuma dar ${brl0(usual)}`, `No plano está ${brl0(b.amount)}. Nos últimos meses vieram ${listed(paid.map(brl0))}.`, Math.abs(off), { billId: b.id, amount: usual });
  }

  // Parcelas que acabam logo e o que elas liberam.
  for (const n of [0, 1, 2]) {
    const c = e.cycle(n), then = e.cycle(n + 1), done = d.bills.flatMap((b) => (b.items ?? []).filter((x) => x.count && itemNumber(x, c.key) === x.count)), free = sum(done, (x) => x.amount);
    if (free < 10_000) continue;
    add("freed", `A partir de ${then.name} sobram ${brl0(free)} a mais`, `${done.length === 1 ? "Acaba" : "Acabam"}: ${listed(done.map((x) => x.title))}. Já escolha o destino: guardar ou adiantar outra dívida.`, div(free, 3));
    break;
  }

  const top = FLEXIBLE.filter((c) => !NEEDED.includes(c)).reduce((a, c) => (e.average(c) > e.average(a) ? c : a));
  if (e.average(top) >= 30_000) {
    const cut = div(e.average(top), 3);
    add("topCategory", `Tirar um terço de ${CATEGORIES[top].toLowerCase()} libera ${brl0(cut)} por mês`,
      `Você gasta ${brl0(e.average(top))} por mês, em média. Em um ano, o corte vira ${brl0(cut * 12)}.`, cut, { category: top });
  }

  const dry = e.withData.slice(-3).map((cycle) => ({ cycle, days: e.daysUntilDry(cycle) })).filter((x) => x.days > 0);
  if (dry.some((x) => x.days < 25)) {
    const avg = Math.trunc(sum(dry, (x) => x.days) / dry.length);
    add("dry", "O salário acaba antes do mês",
      `A conta fica com menos de R$ 100 uns ${avg} dias depois do salário. Separar o valor das contas no dia do pagamento segura isso.`, 50_000, { dry });
  }

  const inst = e.average("parcelas");
  if (inst >= 10_000) add("installments", `Parcelas levam ${brl0(inst)} por mês`, "Segurar parcelas novas por três meses devolve esse espaço aos poucos.", div(inst, 3));

  const loose = e.outside;
  if (loose.total >= 50_000) {
    const parts = [loose.partner >= 5000 && `${brl0(loose.partner)} em Pix com ${d.partner?.name ?? "seu par"}`, loose.others >= 5000 && `${brl0(loose.others)} em Pix pra pessoas e outros`].filter(Boolean);
    add("outside", `Uns ${brl0(loose.total)} por mês saem fora do plano`, `${loose.partner >= 5000 && loose.others >= 5000 ? "São" : "É"} ${listed(parts)}, já descontado o que voltou. A previsão não conta isso, então o mês fica mais apertado do que parece.`,
      loose.total, { partner: loose.partner >= loose.others });
  }

  if (d.partner && loose.partner < 50_000) {
    const blank = e.partnerPix(e.current).filter((t) => isOut(t) && !t.label && !t.billId), total = sum(blank, (t) => -t.amount);
    if (total >= 50_000) {
      add("unlabeled", `${brl0(total)} em Pix pra ${d.partner.name} sem rótulo`,
        `São ${blank.length} Pix neste mês. Dizer o que foi mesada, fatura ou casa deixa o plano mais certo.`, 20_000);
    }
  }
  return out.sort((a, b) => b.impact - a.impact);
}

// MARK: Arquivos

const decimal = (s) => {
  const n = Number(s.includes(",") ? s.replaceAll(".", "").replaceAll(",", ".") : s);
  return s.trim() && Number.isFinite(n) ? reais(n) : null;
};
const ofxTag = (name, body) => new RegExp(`<${name}>([^<\\r\\n]*)`).exec(body)?.[1].trim() || null;

/** Extrato em OFX, que o Itaú e o Nubank exportam. */
export function parseOFX(text) {
  return text.split("<STMTTRN>").slice(1).flatMap((block) => {
    const body = block.split("</STMTTRN>")[0], date = ofxTag("DTPOSTED", body) ?? "";
    const day = parseDay(`${date.slice(0, 4)}-${date.slice(4, 6)}-${date.slice(6, 8)}`), amount = decimal(ofxTag("TRNAMT", body) ?? "");
    if (!day || !amount) return [];
    const id = ofxTag("FITID", body);
    return [compact({ providerId: id && `ofx-${id}-${day}-${amount}`, day, amount, source: "arquivo",
      raw: [ofxTag("NAME", body), ofxTag("MEMO", body)].filter(Boolean).join(" ") || "Lançamento" })];
  });
}

export function ofxBalance(text) {
  const i = text.indexOf("<LEDGERBAL>");
  return i < 0 ? null : decimal(ofxTag("BALAMT", text.slice(i)) ?? "");
}

function splitCSV(line, sep) {
  const out = [""];
  let quoted = false;
  for (const ch of line) {
    if (ch === '"') quoted = !quoted;
    else if (ch === sep && !quoted) out.push("");
    else out[out.length - 1] += ch;
  }
  return out.map((s) => s.trim());
}

/** CSV de extrato ou fatura com colunas de data, descrição e valor. */
export function parseCSV(text) {
  const [head, ...lines] = text.split(/\r\n|\n|\r/).filter(Boolean);
  if (!head) return [];
  const n = (ch) => head.split(ch).length - 1, sep = n(";") > 0 && n(";") >= n(",") ? ";" : ",";
  const cols = splitCSV(head, sep).map(key), find = (...names) => cols.findIndex((c) => names.some((x) => c.includes(x)));
  const d = find("DATA", "DATE"), v = find("VALOR", "AMOUNT"), t = find("DESCRI", "TITLE", "LANCAMENTO", "ESTABELECIMENTO", "HISTORICO");
  if (d < 0 || v < 0 || t < 0) return [];
  return lines.flatMap((line) => {
    const f = splitCSV(line, sep);
    if (f.length <= Math.max(d, v, t)) return [];
    const p = f[d].split("/").map(Number);
    const day = parseDay(f[d]) ?? (p.length === 3 ? parseDay(`${p[2] < 100 ? 2000 + p[2] : p[2]}-${two(p[1])}-${two(p[0])}`) : null);
    const amount = decimal(f[v].replaceAll("R$", "").trim());
    return day && amount ? [{ day, amount, raw: f[t], source: "arquivo" }] : [];
  });
}

/** Junta um extrato ou uma fatura ao que já existe. Muda `d`. */
export function addStatement(d, entries, { balance = null, cardId = null } = {}) {
  // Fatura costuma trazer a compra com valor positivo.
  const flip = cardId && entries.filter((e) => e.amount > 0).length > Math.trunc(entries.length / 2);
  const result = ingest(d, entries.map((e) => compact({ ...e, cardId, amount: flip ? -e.amount : e.amount })));
  if (balance != null && !cardId) {
    const last = entries.map((e) => e.day).sort(cmp).at(-1);
    // Saldo de arquivo só vale enquanto não há banco ligado.
    d.accounts = d.accounts.filter((a) => a.itemId || a.kind !== "conta");
    if (!d.accounts.some((a) => a.kind === "conta")) d.accounts.push({ id: "arquivo", name: "Conta", kind: "conta", balance, balanceAt: dayAt(last, 23) });
  }
  return result;
}

// MARK: Meu Pluggy

const instant = (s) => (s && !Number.isNaN(Date.parse(s)) ? stamp(new Date(s)) : null);

export const pluggyItem = (i) => compact({ id: i.id, name: i.connector?.name ?? "Banco", status: i.status ?? "UPDATED", updatedAt: instant(i.lastUpdatedAt), consentExpiresAt: instant(i.consentExpiresAt) });

export function pluggyAccount(a, itemId, at) {
  const kind = a.type === "CREDIT" ? "cartao" : "conta", name = a.marketingName ?? a.name ?? (kind === "cartao" ? "Cartão" : "Conta");
  const last4 = (a.number ?? "").replace(/\D/g, "").slice(-4), dayIn = (s) => (parseDay(s) ? ymd(parseDay(s))[2] : null);
  return compact({
    id: a.id, itemId: a.itemId ?? itemId, name: kind === "cartao" && last4.length === 4 ? `${name}, final ${last4}` : name, kind,
    balance: reais(a.balance ?? 0), balanceAt: at, closingDay: dayIn(a.creditData?.balanceCloseDate), dueDay: dayIn(a.creditData?.balanceDueDate),
  });
}

/** Meia-noite UTC é só a data. Qualquer outra hora é um instante, lido em São Paulo. */
const pluggyDay = (s) => (s.length <= 10 || s.includes("T00:00:00") || Number.isNaN(Date.parse(s)) ? parseDay(s) : dayOf(new Date(s)));

export function pluggyEntry(x, accountId, cardId, at = stamp()) {
  // Compra pendente muda de id e de valor quando fecha. Espera fechar.
  const day = x.status === "PENDING" ? null : pluggyDay(x.date), value = reais(Math.abs(x.amountInAccountCurrency ?? x.amount));
  if (!day || value <= 0) return null;
  const out = x.type ? x.type === "DEBIT" : x.amount < 0, parts = [x.descriptionRaw ?? x.description ?? ""];
  for (const extra of [out ? x.paymentData?.receiver?.name : x.paymentData?.payer?.name, x.merchant?.name ?? x.merchant?.businessName]) {
    if (extra && !key(parts.join(" ")).includes(key(extra))) parts.push(extra);
  }
  return compact({
    providerId: x.id, accountId, cardId, day, amount: out ? -value : value, raw: parts.filter(Boolean).join(" "), source: "banco",
    installment: x.creditCardMetadata?.installmentNumber, installments: x.creditCardMetadata?.totalInstallments, createdAt: at,
  });
}

/** Atualiza bancos, saldos e fechamento dos cartões. Muda `d`. */
export function mergeBanks(d, items, accounts) {
  const put = (list, x) => {
    const i = list.findIndex((y) => y.id === x.id);
    if (i < 0) list.push(x); else list[i] = x;
  };
  const link = (c, a) => Object.assign(c, compact({ accountId: a.id, closingDay: a.closingDay, dueDay: a.dueDay }));
  for (const i of items) put(d.items, i);
  // O saldo do arquivo de início dá lugar ao do banco.
  if (accounts.some((a) => a.kind === "conta")) d.accounts = d.accounts.filter((a) => a.itemId || a.kind !== "conta");
  for (const a of accounts) {
    put(d.accounts, a);
    if (a.kind !== "cartao") continue;
    const mine = d.cards.find((c) => c.accountId === a.id);
    // Liga sozinho só quando um único cartão tem esse nome.
    const same = mine ? [mine] : d.cards.filter((c) => !c.accountId && matches(a.name, [c.name]));
    if (same.length === 1) link(same[0], a);
  }
}

/** Cartões que o Meu Pluggy trouxe e que ainda não têm dono no app. */
export const unlinkedCards = (d) => d.accounts.filter((a) => a.kind === "cartao" && !d.cards.some((c) => c.accountId === a.id));

// MARK: Juntar o que mudou em dois aparelhos

const same = (a, b) => a === b || JSON.stringify(a) === JSON.stringify(b);
const plain = (x) => x && typeof x === "object" && !Array.isArray(x);
const keyed = (x) => Array.isArray(x) && x.every((y) => plain(y) && "id" in y);

/** Três vias: vale quem mudou em relação à base. Se os dois mudaram o mesmo campo, vale `mine`. */
function merge3(base, mine, theirs) {
  if (same(mine, theirs) || same(base, theirs)) return mine;
  if (same(base, mine)) return theirs;
  if (keyed(mine) && keyed(theirs)) {
    const index = (l) => new Map((keyed(l) ? l : []).map((x) => [x.id, x]));
    const b = index(base), m = index(mine), t = index(theirs);
    const ids = [...m.keys(), ...[...t.keys()].filter((id) => !m.has(id))];
    return ids.map((id) => mergeKey(b.get(id), m.get(id), t.get(id))).filter((x) => x !== undefined);
  }
  if (plain(mine) && plain(theirs)) {
    const b = plain(base) ? base : {}, out = {};
    for (const k of new Set([...Object.keys(mine), ...Object.keys(theirs)])) {
      const v = mergeKey(b[k], mine[k], theirs[k]);
      if (v !== undefined) out[k] = v;
    }
    return out;
  }
  return mine;
}

function mergeKey(b, m, t) {
  // Quem apagou só perde se o outro lado mexeu depois da base.
  if (m === undefined) return b !== undefined && same(b, t) ? undefined : t;
  if (t === undefined) return b !== undefined && same(b, m) ? undefined : m;
  return merge3(b, m, t);
}

/** Junta duas versões dos dados e tira o gasto que chegou pelos dois lados. */
export function mergeData(base, mine, theirs) {
  const d = merge3(base, mine, theirs), old = new Set(base.transactions.map((t) => t.id));
  const fromMine = new Set(mine.transactions.map((t) => t.id)), fromTheirs = new Set(theirs.transactions.map((t) => t.id));
  const gone = new Set();
  // Só desconfia de par em que cada lado trouxe um, e nunca de dois do mesmo lado.
  const left = d.transactions.filter((t) => !old.has(t.id) && fromMine.has(t.id) && !fromTheirs.has(t.id));
  const right = d.transactions.filter((t) => !old.has(t.id) && fromTheirs.has(t.id) && !fromMine.has(t.id));
  for (const a of left) {
    const b = right.find((x) => !gone.has(x.id) && (a.providerId && a.providerId === x.providerId
      || !(a.providerId && x.providerId) && (handTwin({ ...d, transactions: [weaker(a, x)] }, stronger(a, x), new Set()) === 0
        || a.amount === x.amount && twin({ transactions: [weaker(a, x)] }, stronger(a, x), new Set()) === 0)));
    if (!b) continue;
    const keep = a.edited && !b.edited ? a : b.edited && !a.edited ? b : stronger(a, b), drop = keep === a ? b : a, bank = stronger(a, b);
    if (bank !== keep) confirm(keep, bank);
    gone.add(drop.id);
    for (const t of d.transactions) if (t.refundPairId === drop.id) t.refundPairId = keep.id;
    for (const n of d.notices) if (n.transactionId === drop.id) n.transactionId = keep.id;
  }
  d.transactions = d.transactions.filter((t) => !gone.has(t.id)).sort(newestFirst);
  d.notices = d.notices.sort((a, b) => cmp(b.at, a.at)).slice(0, 40);
  return d;
}

const RANK = { banco: 3, arquivo: 2, aviso: 1, manual: 0 };
const rank = (t) => (isByHand(t) ? 0.5 : RANK[t.source]);
const stronger = (a, b) => (rank(b) > rank(a) ? b : a);
const weaker = (a, b) => (stronger(a, b) === a ? b : a);

// MARK: Pagar as contas

/** O que dá para pagar agora, o que espera outro salário e o que já foi pago neste mês.
 *  `soon` são as contas que o próximo salário paga, para deixar o Pix pronto antes. */
export function toPay(e) {
  const c = e.current, old = e.carried, one = (b, cycle) => ({ b, cycle, id: `${b.id}|${cycle.key}`, amount: e.billAmount(b, cycle), income: e.payer(b, cycle) });
  const now = (old?.bills ?? []).map((b) => one(b, old.cycle)), later = new Map();
  for (const x of e.open(c).map((b) => one(b, c))) {
    if (x.amount <= 0) continue;
    // Salário que não caiu segura as contas dele até três dias depois da data. Passou disso, é o registro que faltou.
    const i = x.income, here = !i || e.receivedFrom(i, c) > 0 || daysUntil(e.payday(i, c), e.today) > 3;
    if (here) now.push(x); else later.set(i, [...(later.get(i) ?? []), x]);
  }
  const paid = e.bills(c).filter((b) => e.state(b, c).kind === "paid").map((b) => ({ ...one(b, c), amount: e.state(b, c).amount, by: e.payments(b, c)[0] ?? null }));
  const first = e.data.incomes.filter((i) => i.enabled && !i.variable && isActive(i, e.next.key) && e.payday(i, e.next) <= addDays(e.next.start, 1)).map((i) => i.id);
  const soon = e.daysToNext <= 10 ? e.open(e.next).map((b) => one(b, e.next)).filter((x) => x.amount > 0 && first.includes(x.income?.id)) : [];
  return { now, later: [...later].map(([income, list]) => ({ income, day: e.payday(income, c), list })), paid, soon };
}
