// As contas prontas para o app do iPhone. O app não calcula nada: mostra o que sai daqui.
// Um app antigo continua lendo respostas novas, então aqui só se acrescenta campo. Nunca tire, renomeie nem mude o tipo de um.
import { subscriptions } from "./public/assinaturas.js";
import { isPaid, payList } from "./public/pagar.js";
import { outlook, rhythm, week } from "./public/previsao.js";
import { toCopy } from "./public/pix.js";
import { CATEGORIES, Engine, FLEXIBLE, addDays, brl, brl0, dayAt, isByHand, labelKey, long, round, rule, ruleKind, ruleNumber, sum, unlinkedCards, weekday, ymd } from "./public/kit.js";

const ids = (list) => list.map((x) => x.id);
/** Tira os vazios, para o app não receber nulo onde espera nada. */
const tidy = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== null && v !== undefined));
const by = (list, f) => Object.fromEntries(list.map((x) => [x.id, f(x)]).filter(([, v]) => v !== null));
const AHEAD = 14;

function month(e, c, past) {
  const d = e.data, bills = new Set(e.bills(c)), pix = e.partnerPix(c), sent = {}, spent = {};
  for (const t of pix) if (t.amount < 0 && t.label) sent[labelKey(t.label)] = e.partnerSent(labelKey(t.label), c);
  for (const k of Object.keys(CATEGORIES)) {
    const v = e.spent(k, c);
    if (v) spent[k] = v;
  }
  return {
    income: e.income(c), received: e.received(c), flexSpent: e.flexSpent(c), forecast: e.forecast(c), spent, sent, pix: ids(pix), lines: past ? e.lines(c) : [], balances: past ? e.balances(c) : [],
    bills: by(d.bills, (b) => {
      const s = e.state(b, c);
      return tidy({ state: s.kind, paid: s.amount, day: s.day, amount: e.billAmount(b, c), payer: e.payer(b, c)?.id, listed: bills.has(b) });
    }),
    incomes: by(d.incomes, (i) => ({ amount: e.incomeAmount(i, c), payday: e.payday(i, c), received: e.receivedFrom(i, c) })),
  };
}

/** Quando cada regra de pagamento cai em cada mês, para a pessoa escolher sem esperar. */
export const ruleKey = (r) => `${ruleKind(r)}:${ruleNumber(r)}`;
function paydays(e, cycles) {
  const all = [...Array.from({ length: 31 }, (_, i) => rule.day(i + 1)), ...[1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(rule.businessDay), ...[1, 2, 3, 4, 5].map(rule.fromEnd), ...e.data.incomes.map((i) => i.rule)];
  return Object.fromEntries(all.map((r) => [ruleKey(r), Object.fromEntries(cycles.map((c) => [c.key, e.payday({ rule: r }, c)]))]));
}

/** Contas em que o banco mostrou pelo menos 5% e R$ 5 a mais. */
const raised = (e) => e.data.bills.flatMap((b) => {
  const p = !b.cardId && b.id !== e.data.partner?.allowanceBillId && e.lastPaid(b);
  return p && p.amount - b.amount >= Math.max(500, Math.trunc(b.amount / 20)) ? [{ billId: b.id, amount: p.amount, cycle: p.cycle.key }] : [];
}).slice(0, 2);

/** O limite que o conselho sugere: dois terços da média, em passos de R$ 50. */
const cut = (e, c) => round((e.average(c) * 2) / 3 / 5000) * 5000;

const advice = (e) => e.advice.map((a) => tidy({ ...a, dry: a.dry?.map((x) => ({ cycle: x.cycle.key, days: x.days })), limit: a.kind === "topCategory" ? cut(e, a.category) : null }));

/** Os lembretes que o iPhone agenda sozinho. `at` traz as próximas chances, e o app usa a primeira que ainda não passou. */
function reminders(e) {
  const d = e.data, s = d.settings, out = [], add = (id, title, body, ...at) => out.push({ id, title, body, at });
  for (const b of d.bills) {
    // Na véspera, no dia e uma semana depois. Pagou, os três somem.
    const c = [e.pending(b), e.current, e.next].find((x) => e.state(b, x).kind === "open" && e.dueDate(b, x) >= addDays(e.today, -7)), value = c && e.billAmount(b, c);
    if (!value || value < 0) continue;
    const day = e.dueDate(b, c);
    add(`conta-${b.id}-1`, `${b.name} vence amanhã`, `São ${brl(value)}.`, dayAt(addDays(day, -1), 10));
    add(`conta-${b.id}-0`, `${b.name} vence hoje`, `São ${brl(value)}.`, dayAt(day, 9));
    add(`conta-${b.id}-7`, `${b.name}: venceu em ${long(day)}`, "Se já pagou, marque no Lastro.", dayAt(addDays(day, 7), 10));
  }
  const n = e.questions.length;
  if (s.reminder && d.transactions.length) add("semana", "Veja como foi a sua semana", "O resumo do dia a dia e o que vence nos próximos dias.", dayAt(addDays(e.today, (8 - weekday(e.today)) % 7 || 7), 9));
  if (s.reminder && n) add("conferir", n === 1 ? "1 coisa pra conferir" : `${n} coisas pra conferir`, "Leva menos de um minuto.", dayAt(e.today, 21), dayAt(addDays(e.today, 1), 21));
  if (s.reminder && !d.plans[e.next.key]?.done && d.incomes.length) add("preparar", `Prepare ${e.next.name}`, `O próximo salário cai em ${long(e.next.start)}. São 5 passos, já preenchidos.`, dayAt(addDays(e.next.start, -2), 10));
  const first = d.items.filter((i) => i.consentExpiresAt).sort((a, b) => (a.consentExpiresAt < b.consentExpiresAt ? -1 : 1))[0];
  if (first) add("autorizacao", `Renove o ${first.name} no Meu Pluggy`, "A autorização vence em 15 dias. Sem ela, os gastos param de chegar.", `${new Date(Date.parse(first.consentExpiresAt) - 15 * 86_400_000).toISOString().slice(0, 19)}Z`);
  return out;
}

/** A tela de pagar: cada conta com o valor e o texto pronto para colar no banco. */
function paying(e, mail) {
  const r = payList(e, mail), item = (x) => {
    const c = toCopy(x.pix, { name: x.b.name, amount: x.amount });
    return tidy({ bill: x.b.id, month: x.cycle.key, amount: x.amount, note: x.note, ready: x.ready, waits: x.waits, kind: c?.kind, code: c?.text, withAmount: c?.withAmount ?? false });
  };
  return {
    now: r.now.map(item), waiting: r.waiting.map(item), soon: r.soon.map(item), loose: r.loose.length,
    later: r.later.map((g) => ({ income: g.income.id, day: g.day, list: g.list.map(item) })),
    paid: r.paid.map((x) => tidy({ bill: x.b.id, amount: x.amount, transaction: x.by?.id, note: !x.by ? "Você marcou como paga" : isByHand(x.by) ? "Espera o banco confirmar" : `Paga em ${long(x.by.day)}` })),
  };
}

/** O que acabou de mudar. O app avisa cada chave uma vez só. */
function news(e, invoices = []) {
  const d = e.data, out = [], add = (key, title, body) => out.push({ key: `${e.current.key}|${key}`, title, body });
  for (const i of d.incomes) {
    const got = d.transactions.filter((t) => t.incomeId === i.id && !t.ignored && t.day === e.today);
    if (!got.length) continue;
    const owed = sum(e.open(e.current).filter((b) => e.payer(b, e.current)?.id === i.id), (b) => e.billAmount(b, e.current));
    add(`caiu-${i.id}-${e.today}`, `${i.name} caiu: ${brl0(sum(got, (t) => t.amount))}`, owed > 0 ? `Separe ${brl0(owed)} pras contas desta entrada antes de gastar.` : "Já entrou no plano do mês.");
  }
  for (const f of invoices) {
    const b = d.bills.find((x) => x.id === f.billId);
    if (b && f.due >= e.today && !isPaid(e, f)) add(`fatura-${f.id}`, `Chegou a fatura: ${b.name}`, `São ${brl(f.amount)}, com vencimento em ${long(f.due)}. O código já está pronto pra copiar.`);
  }
  for (const a of e.alerts) if (a.kind === "short" || (a.kind === "pace" && d.settings.limitAlert)) add(a.id, a.title, a.body);
  if (d.settings.limitAlert) {
    for (const l of e.lines(e.current)) {
      if (l.isLimit && l.reference > 0 && l.over > 0) add(`passou-${l.category}`, `${CATEGORIES[l.category]} passou do limite`, `Foram ${brl0(l.spent)} de ${brl0(l.reference)}. Dá pra compensar em outra categoria até ${long(e.next.start)}.`);
    }
  }
  return out;
}

/** Tira os nulos de dentro das assinaturas, que o app lê como campo que falta. */
const neat = (s) => s && tidy({ ...s, list: s.list.map(tidy), months: s.months.map((m) => ({ ...m, items: m.items.map(tidy) })) });

/** `mail` traz o que chegou por e-mail: { invoices, mail, book }. */
export function makeView(data, today, mail = {}) {
  const e = new Engine(data, today), past = new Set(e.withData), carried = e.carried;
  const subs = subscriptions(e, mail.book), ahead = outlook(e);
  const near = e.cycles.slice(Math.max(0, e.index - 1), e.index + AHEAD + 1), shown = e.cycles.filter((c) => past.has(c) || near.includes(c));
  return tidy({
    v: 1, today, now: shown.indexOf(e.current), withData: e.withData.map((c) => c.key), daysToNext: e.daysToNext,
    cycles: shown.map((c) => ({ key: c.key, start: c.start, end: c.end, year: c.year, month: ymd(`${c.key}-01`)[1], received: c.received })),
    months: Object.fromEntries(shown.map((c) => [c.key, month(e, c, past.has(c))])),
    safe: e.safe, balance: e.balance, limitsTotal: e.limitsTotal, limitsActive: e.limitsActive, flexAverage: e.flexAverage,
    averages: Object.fromEntries(Object.keys(CATEGORIES).map((c) => [c, e.average(c)])),
    suggested: Object.fromEntries([100, 80, 60].map((p) => [p, Object.fromEntries(FLEXIBLE.map((c) => [c, round((e.average(c) * p) / 100 / 5000) * 5000]))])),
    questions: ids(e.questions), understood: e.understood, nextMonthsText: e.nextMonthsText,
    carried: carried && { cycle: carried.cycle.key, bills: ids(carried.bills) },
    pending: by(data.bills, (b) => e.pending(b).key),
    lastPaid: by(data.bills, (b) => { const p = e.lastPaid(b); return p && { amount: p.amount, cycle: p.cycle.key }; }), raised: raised(e),
    tabs: by(data.bills.filter((b) => b.category === "dividas" || b.items?.length), (b) => {
      const t = e.tab(b);
      return tidy({ ...t, sent: ids(t.sent), items: t.items.map((x) => tidy({ id: x.item.id, done: x.done, left: x.left, end: x.end })) });
    }),
    due: by(data.incomes, (i) => { const x = e.due(i); return { cycle: x.cycle.key, amount: x.amount, gap: x.gap }; }),
    drift: by(data.incomes, (i) => e.drift(i)),
    unclaimed: e.unclaimed.map((u) => ({ pattern: u.pattern, list: ids(u.list), total: u.total })),
    invoices: by(data.cards, (c) => { const i = e.invoice(c); return i && { closes: i.closes, due: i.due, purchases: ids(i.purchases), total: i.total, committed: e.committed(c) }; }),
    unlinked: ids(unlinkedCards(data)), alerts: e.alerts, advice: advice(e), paydays: paydays(e, near), reminders: reminders(e), news: news(e, mail.invoices), pay: paying(e, mail),
    outlook: ahead && { ...ahead, days: ahead.days.map(tidy) }, rhythm: rhythm(e), week: week(e, subs).map((d) => ({ ...d, items: d.items.map(tidy) })), subs: neat(subs),
  });
}
