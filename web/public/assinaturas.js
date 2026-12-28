// As assinaturas: junta recibos do e-mail, o que se repete no banco e o que a pessoa anotou, e diz o que sai em cada mês.
// Os recibos ficam fora dos dados, no `book`: { receipts, manual, off, names, rate }.
import { addDays, addMonths, brl, brl0, cap, counts, daysUntil, digits, isOut, key, keyName, lastDay, listed, long, mkDay, shiftKey, short, sum, weekday, ymd } from "./kit.js";

const BACK = 6, AHEAD = 6, WAIT = 10;
/** O banco cobra IOF na compra em dólar. */
const IOF = 1.035;
const WD = ["Domingo", "Segunda", "Terça", "Quarta", "Quinta", "Sexta", "Sábado"];
const FROM = { apple: "pela Apple", google: "pelo Google", stripe: null };
/** Quem só cobra em nome de outro. O valor separa um serviço do outro. */
const BROKERS = new Set(["apple", "google", "ebanx", "dlocal", "picpay", "vindi", "mercado pago"]);
/** Um lançamento só já basta: ninguém compra isto uma vez. */
const SERVICES = new Set(["netflix", "spotify", "disney", "prime video", "claude", "uber one", "openai"]);
const COLORS = {
  netflix: "#b1060f", spotify: "#1a7f43", disney: "#11306b", "prime video": "#00608a", youtube: "#c4161c", icloud: "#2b6cb0", apple: "#5f676d", "apple developer program": "#5f676d", google: "#1a62c4", "google one": "#1a62c4", "google ai": "#1a62c4",
  claude: "#b4532f", anthropic: "#b4532f", openai: "#0d6b55", chatgpt: "#0d6b55", x: "#0f1419", railway: "#4a2a7a", vercel: "#171717", github: "#24292f", figma: "#a8330d", notion: "#2f2f2f", dropout: "#8a6a00", "uber one": "#171717", perplexity: "#1f6f78", "eleven labs": "#33302c",
};
const PALETTE = ["#0c5a56", "#7a4b8c", "#a3452c", "#2f5d9b", "#5b6b1f", "#96416a", "#2e7d5b", "#6a5136"];

const LEGAL = /,?\s+(?:inc|llc|ltd|ltda|corp|corporation|corporate|pbc|gmbh|limited|technologies|labs? co|s\.?a)\b\.?/gi;
/** "Moises: O App do Músico" vira "Moises". */
export const shortName = (s) => { const t = s.replace(/\([^)]*\)/g, " ").replace(/:\s.*$|\s[-–|]\s.*$/, "").replace(/\s+com \d.*$/i, "").replace(LEGAL, "").replace(/\s+/g, " ").trim(); return t || s.trim(); };
/** O mesmo serviço escrito de jeitos diferentes tem o mesmo código. */
export const subId = (s) => { const t = key(shortName(s)).toLowerCase().replace(/\+/g, " "), u = t.replace(/\b(?:premium|pro|plus|mensal|monthly|anual)\b/g, " ").replace(/\s+/g, " ").trim(); return u || t.trim(); };
const look = (id, name) => ({ letter: ([...name].find((c) => /[\p{L}\p{N}]/u.test(c)) ?? "?").toUpperCase(), ink: "#ffffff", color: COLORS[id] ?? COLORS[id.split(" ")[0]] ?? PALETTE[[...id].reduce((a, c) => (a * 31 + c.codePointAt(0)) % 9973, 7) % PALETTE.length] });

const step = (day, every, n) => addMonths(day, every === "ano" ? 12 * n : n);
const usd = (c) => `US$ ${digits(c)}`;

/** Recibos do e-mail, uma assinatura por serviço. */
function fromMail(e, book) {
  const by = new Map(), rated = book.receipts.filter((r) => r.currency === "USD" && r.reais && r.amount).sort((a, b) => (a.at < b.at ? 1 : -1))[0];
  const rate = rated ? rated.reais / rated.amount : book.rate ? book.rate.value * IOF : null;
  const cents = (r) => (r.currency === "BRL" ? r.amount : r.reais ?? (rate ? Math.round(r.amount * rate) : null));
  for (const r of book.receipts) { const id = subId(r.name); by.set(id, [...(by.get(id) ?? []), r]); }
  return [...by].map(([id, list]) => {
    list.sort((a, b) => (a.at < b.at ? -1 : a.at > b.at ? 1 : 0));
    const last = (k) => list.findLast((r) => r.event === k), charges = list.filter((r) => r.event === "cobrada"), paid = charges.at(-1), start = last("confirmada"), fail = last("recusada");
    // A confirmação diz o preço novo e quando ele começa.
    const now = start && (!paid || (start.renews ?? "") > paid.day && start.at >= addDays(paid.day, -2)) ? start : paid ?? fail, every = now.every ?? paid?.every ?? start?.every ?? "mes";
    let next = now === fail ? null : now.renews ?? step(now.day, every, 1);
    const good = [paid?.at, start?.at].filter(Boolean).sort().at(-1) ?? "", refused = fail && fail.at > good ? fail : null;
    // Às vezes o recibo do dia 5 traz a renovação do dia 8 que ele mesmo pagou. Se ela falhou depois, não pagou.
    if (next && now === paid && every === "mes" && daysUntil(now.day, next) < 15 && !(refused?.day >= next)) next = step(next, every, 1);
    const late = !next || next < e.today, dead = refused && late;
    const before = now === paid ? charges.at(-2) : paid, amount = cents(now), was = before && before.currency === now.currency && before.amount !== now.amount ? { amount: cents(before), text: now.currency === "USD" ? usd(before.amount) : brl(before.amount), day: before.day } : null;
    const shown = dead ? refused : now;
    return { id, name: shortName((paid ?? start ?? fail).name), every, next: dead ? null : next, amount: dead ? cents(refused) : amount, about: shown.currency === "USD" && !shown.reais, original: shown.currency === "USD" ? usd(shown.amount) : null, was,
      card: list.findLast((r) => r.card)?.card ?? null, via: FROM[now.from] ?? null, source: "Recibo no e-mail", trouble: refused && !dead ? refused.day : null,
      state: dead ? (daysUntil(refused.day, e.today) <= 45 ? "recusada" : "parada") : daysUntil(next, e.today) > WAIT ? "parada" : "ativa", refused: refused?.day ?? null, since: dead ? list.find((r) => r.event === "recusada" && r.at > good).day : null,
      charges: charges.map((r) => ({ day: r.day, amount: cents(r) })) };
  });
}

/** O que se repete no banco ou no cartão, sem conta fixa nem recibo. */
function fromBank(e, mail) {
  const by = new Map(), paid = mail.flatMap((s) => s.charges), known = new Set(mail.map((s) => s.id));
  for (const t of e.data.transactions) {
    if (t.category !== "servicos" || !isOut(t) || !counts(t) || t.billId || t.installments > 1) continue;
    const id = subId(t.title);
    if (known.has(id) || paid.some((c) => c.amount !== null && Math.abs(c.amount + t.amount) * 50 <= -t.amount && Math.abs(daysUntil(c.day, t.day)) <= 4)) continue;
    const k = BROKERS.has(id) ? `${id} ${-t.amount}` : id;
    by.set(k, [...(by.get(k) ?? []), t]);
  }
  return [...by].flatMap(([id, list]) => {
    list.sort((a, b) => (a.day < b.day ? -1 : 1));
    const last = list.at(-1), before = list.at(-2), gap = before ? daysUntil(before.day, last.day) : 0, near = before && Math.abs(last.amount - before.amount) * 10 <= -before.amount * 3;
    const every = near && gap >= 25 && gap <= 36 ? "mes" : near && gap >= 355 && gap <= 375 ? "ano" : !before && SERVICES.has(id) ? "mes" : null;
    if (!every) return [];
    const next = step(last.day, every, 1);
    return [{ id, name: last.title, every, next, amount: -last.amount, about: false, original: null, was: before && before.amount !== last.amount ? { amount: -before.amount, text: brl(-before.amount), day: before.day } : null, card: null, cardId: last.cardId, via: null, source: last.cardId ? "Fatura do cartão" : "Extrato do banco",
      trouble: null, refused: null, since: null, state: daysUntil(next, e.today) > WAIT ? "parada" : "ativa", charges: list.map((t) => ({ day: t.day, amount: -t.amount })) }];
  });
}

/** O que a pessoa anotou sai todo mês naquele dia. */
function byHand(e, list, known) {
  return list.filter((x) => !known.has(subId(x.name))).map((x) => {
    const on = (k) => { const [y, m] = ymd(`${k}-01`); return mkDay(y, m, Math.min(x.day, lastDay(y, m))); }, charges = [];
    let k = x.since.slice(0, 7);
    for (; on(k) < e.today; k = shiftKey(k, 1)) if (on(k) >= x.since) charges.push({ day: on(k), amount: x.amount });
    return { id: subId(x.name), hand: x.id, name: x.name, every: "mes", day: x.day, next: on(k), amount: x.amount, about: false, original: null, was: null, card: null, via: null, source: "Você anotou", trouble: null, refused: null, since: null, state: "ativa", charges };
  });
}

export const emptyBook = () => ({ receipts: [], manual: [], off: {}, names: {}, rate: null });

/** Tudo que as telas mostram. Volta null quando não há nenhuma. */
export function subscriptions(e, raw = null) {
  const book = { ...emptyBook(), ...raw }, mail = fromMail(e, book), bank = fromBank(e, mail), all = [...mail, ...bank, ...byHand(e, book.manual, new Set([...mail, ...bank].map((s) => s.id)))];
  if (!all.length) return null;
  const cardName = (s) => {
    const mine = s.cardId ? e.data.cards.find((c) => c.id === s.cardId) : s.card && e.data.cards.find((c) => c.name.includes(s.card) || e.data.accounts.some((a) => a.id === c.accountId && a.name.endsWith(s.card)));
    return [mine ? mine.name : s.card ? `Cartão final ${s.card}` : null, s.via].filter(Boolean).join(", ") || null;
  };
  for (const s of all) {
    // Voltou a cobrar depois do "não uso mais": volta pra lista, com aviso.
    const off = book.off[s.id], again = off && s.charges.some((c) => c.day > off);
    s.off = !!off && !again;
    s.again = !!again;
    // Quem cobra em nome de outro, como a EBANX, ganha o nome que a pessoa deu.
    if (book.names[s.id]) [s.title, s.name] = [s.name, book.names[s.id]];
  }
  const alive = all.filter((s) => s.state === "ativa" && !s.off), month = e.today.slice(0, 7), first = all.flatMap((s) => [...s.charges.map((c) => c.day), s.refused]).filter(Boolean).sort()[0]?.slice(0, 7) ?? month;
  const last = shiftKey(month, AHEAD), keys = [];
  for (let k = [first, shiftKey(month, -BACK)].sort().at(-1); k <= last; k = shiftKey(k, 1)) keys.push(k);
  if (!keys.includes(month)) keys.unshift(month);
  const items = Object.fromEntries(keys.map((k) => [k, []])), put = (day, x) => items[day.slice(0, 7)]?.push({ day, ...x });
  for (const s of all) {
    for (const c of s.charges) put(c.day, { sub: s.id, amount: c.amount, state: "cobrada" });
    if (s.state === "recusada" && !s.off) put(s.refused, { sub: s.id, amount: s.amount, state: "recusada" });
    if (alive.includes(s)) {
      const fixed = s.day ? (n) => { const [y, m] = ymd(`${shiftKey(s.next.slice(0, 7), n)}-01`); return mkDay(y, m, Math.min(s.day, lastDay(y, m))); } : (n) => step(s.next, s.every, n);
      for (let n = 0, d = fixed(0); d.slice(0, 7) <= last; n += 1, d = fixed(n)) put(d, { sub: s.id, amount: s.amount, state: "prevista" });
    }
  }
  const months = keys.map((k) => {
    const list = items[k].sort((a, b) => (a.day < b.day ? -1 : a.day > b.day ? 1 : (b.amount ?? 0) - (a.amount ?? 0))), name = keyName(k), mine = list.filter((x) => x.state === (k < month ? "cobrada" : "prevista"));
    return { key: k, name, title: `${cap(name)} ${k.slice(0, 4)}`, days: lastDay(...ymd(`${k}-01`)), first: weekday(`${k}-01`), total: sum(mine, (x) => x.amount ?? 0),
      label: k < month ? `Saiu em ${name}` : k === month ? `Ainda sai em ${name}` : `Sai em ${name}`, items: list };
  });
  const monthly = alive.filter((s) => s.every === "mes"), yearly = alive.filter((s) => s.every === "ano").sort((a, b) => (a.next < b.next ? -1 : 1)), perMonth = sum(monthly, (s) => s.amount ?? 0);
  const soon = months.flatMap((m) => m.items).filter((x) => x.state === "prevista" && x.day >= e.today).sort((a, b) => (a.day < b.day ? -1 : 1))[0], here = months.find((m) => m.key === month), named = (x) => all.find((s) => s.id === x.sub).name;
  const when = (d) => (d === e.today ? "hoje" : d === addDays(e.today, 1) ? "amanhã" : `em ${short(d)}`);
  return {
    list: all.map((s) => ({
      id: s.id, name: s.name, ...look(s.title ? subId(s.name) : s.id, s.name), every: s.every, state: s.off ? "fora" : s.state, amount: s.amount, about: s.about, original: s.original, next: s.next, hand: s.hand ?? null, again: s.again,
      note: s.again ? "Cobraram de novo" : s.trouble ? "Cartão com problema" : s.every === "ano" ? "Uma vez por ano" : s.was && s.amount !== null && s.was.amount !== null && s.next ? (s.amount > s.was.amount ? "Subiu" : "Baixou") : null,
      facts: [["Paga com", cardName(s)], ["De onde veio", s.source], ["Nome na cobrança", s.title], ["Em dólar", s.original], ["Antes era", s.was && `${s.was.text}, em ${short(s.was.day)}`], ["Cartão com problema desde", s.trouble && long(s.trouble)], ["Tentando desde", s.since && long(s.since)],
        ["Em um ano", s.amount === null || s.state === "recusada" ? null : brl0(s.every === "ano" ? s.amount : s.amount * 12)]].filter(([, v]) => v).map(([name, value]) => ({ name, value })),
    })),
    months, now: months.findIndex((m) => m.key === month), left: here.total, leftName: here.name, perMonth, perYear: perMonth * 12 + sum(yearly, (s) => s.amount ?? 0), unknown: alive.filter((s) => s.amount === null).length,
    text: here.total > 0 ? null : `Nada mais sai em ${here.name}.`, nextText: soon ? `A próxima é ${named(soon)}, ${when(soon.day)}.` : null, limitText: limitText(e, monthly, perMonth),
    next: here.items.filter((x) => x.state === "prevista").map((x) => x.sub),
    failed: all.filter((s) => s.state === "recusada").sort((a, b) => (a.refused < b.refused ? 1 : -1)).map((s) => ({ sub: s.id, off: s.off, text: s.off ? "Marcada pra cancelar" : `${s.original ?? (s.amount === null ? "" : brl(s.amount))}, desde ${short(s.since)}` })),
    yearly: yearly.map((s) => s.id), cards: cards(all.filter((s) => s.card && !s.off && s.state !== "parada")),
  };
}

function limitText(e, monthly, total) {
  const limit = e.data.limits.servicos ?? 0;
  if (!limit) return null;
  const top = [...monthly].sort((a, b) => (b.amount ?? 0) - (a.amount ?? 0)), some = [];
  while (total > limit && sum(some, (s) => s.amount ?? 0) <= limit) some.push(top[some.length]);
  const base = `Seu limite de serviços é ${brl0(limit)}.`;
  return some.length ? some.length < 4 && some.length < top.length ? `${base} Só ${listed(some.map((s) => s.name))} já ${some.length > 1 ? "somam" : "custa"} ${brl0(sum(some, (s) => s.amount))}.` : `${base} As assinaturas passam disso.` : base;
}

const cards = (list) => { const by = new Map(); for (const s of list) by.set(s.card, [...(by.get(s.card) ?? []), s.name]); return [...by].map(([last4, names]) => ({ last4, text: names.length > 3 ? `${names.slice(0, 3).join(", ")} e mais ${names.length - 3}` : listed(names) })); };

/** "Amanhã, dia 13". */
export const dayText = (d, today) => (d === today ? "Hoje" : d === addDays(today, 1) ? `Amanhã, dia ${ymd(d)[2]}` : `${WD[weekday(d)]}, dia ${ymd(d)[2]}`);
