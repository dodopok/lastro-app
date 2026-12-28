// O que a tela Hoje mostra de cara: a curva do saldo até o próximo salário, o ritmo do mês e os próximos dias.
import { CATEGORIES, addDays, brl0, counts, daysUntil, held, isActive, isFlexible, isOut, listed, long, sum, weekday } from "./kit.js";

/** Os valores do "E se eu gastar hoje". */
export const WHAT_IF = [20_000, 80_000, 200_000];
const WD = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"];
/** Gasto do dia a dia que sai da conta. O do cartão já está na fatura. */
const fromAccount = (t) => !t.cardId && t.source !== "manual" && isFlexible(t.category) && counts(t);

/** Quanto sai por dia, pela média dos últimos meses fechados. O gasto se junta logo depois do salário e em datas como o Natal,
 *  então esticar os dias deste mês até o fim erra muito mais. Só sem mês fechado é que vale o mês atual. */
export function dailyPace(e) {
  const closed = e.averageBase.filter((c) => c !== e.current), usual = closed.length > 0;
  const spent = sum(usual ? closed : [e.current], (c) => sum(e.transactions(c).filter(fromAccount), (t) => -t.amount));
  const days = usual ? sum(closed, (c) => c.length) : daysUntil(e.current.start, e.today) + 1;
  return { pace: Math.max(0, Math.round(spent / days)), usual };
}

/** O que ainda vai mexer no saldo, com o dia certo. Sem dia, `day` vem nulo. */
function ahead(e) {
  const c = e.current, out = [], old = e.carried;
  for (const i of e.data.incomes) {
    if (!i.enabled || !isActive(i, c.key) || e.receivedFrom(i, c) || e.payday(i, c) <= e.today) continue;
    const amount = e.incomeAmount(i, c);
    if (amount > 0) out.push({ day: e.payday(i, c), name: i.name, amount, kind: "entrada" });
  }
  const bill = (b, x) => {
    const amount = e.billAmount(b, x), payer = e.payer(b, x), due = e.dueDate(b, x), pays = payer && !e.receivedFrom(payer, x) ? e.payday(payer, x) : null;
    // Sem vencimento, a conta sai quando cai o salário que paga ela.
    const day = due > e.today ? due : pays > e.today ? pays : null;
    if (amount > 0) out.push({ day: day && day <= c.end ? day : null, name: b.name, amount: -amount, kind: "conta" });
  };
  for (const b of old?.bills ?? []) bill(b, old.cycle);
  for (const b of e.open(c)) bill(b, c);
  const kept = held(e.data.plans[c.key]);
  if (kept) out.push({ day: null, name: "O que você separou no plano", amount: -kept, kind: "plano" });
  return out;
}

const verbs = (list, past) => {
  const ins = list.filter((x) => x.amount > 0), outs = list.filter((x) => x.amount < 0), say = (l, one, many) => {
    if (!l.length) return null;
    const total = brl0(Math.abs(sum(l, (x) => x.amount)));
    return `${l.length > 1 ? many : one} ${l.length > 2 ? `${l.length} ${l === ins ? "valores" : "contas"}` : listed(l.map((x) => x.name))}, ${total}.`;
  };
  return [say(ins, past ? "Caiu" : "Cai", past ? "Caíram" : "Caem"), say(outs, past ? "Saiu" : "Sai", past ? "Saíram" : "Saem")].filter(Boolean).join(" ");
};

/** Um ponto por dia do mês: o que já foi e o que deve vir. `end` é com quanto a conta chega ao próximo salário. */
export function outlook(e) {
  if (!e.data.accounts.some((a) => a.kind === "conta")) return null;
  const c = e.current, past = e.balances(c), { pace, usual } = dailyPace(e), moves = ahead(e), left = daysUntil(e.today, c.end), days = [];
  const bills = new Map(e.data.bills.map((b) => [b.id, b.name])), incomes = new Map(e.data.incomes.map((i) => [i.id, i.name]));
  past.forEach((balance, i) => {
    const day = addDays(c.start, i), list = e.transactions(c).filter((t) => t.day === day && !t.cardId && !t.ignored && (t.incomeId || t.billId))
      .map((t) => ({ name: (isOut(t) ? bills.get(t.billId) : incomes.get(t.incomeId)) ?? t.title, amount: t.amount }));
    days.push({ day, balance, note: verbs(list, true), mark: list.some((x) => x.amount > 0) ? "entrada" : list.length ? "conta" : null });
  });
  let balance = e.balance;
  for (let i = 1; i <= left; i += 1) {
    // O que já pode sair e não tem data pesa logo amanhã, pra não mostrar sobra que não existe.
    const day = addDays(e.today, i), list = moves.filter((x) => (x.day ?? addDays(e.today, 1)) === day);
    balance += sum(list, (x) => x.amount) - pace;
    days.push({ day, balance, note: verbs(list, false), mark: list.some((x) => x.amount > 0) ? "entrada" : list.length ? "conta" : null });
  }
  const end = left ? balance : e.balance + sum(moves, (x) => x.amount), next = e.next.start;
  const names = e.data.incomes.filter((i) => i.enabled && e.payday(i, e.next) === next).map((i) => i.name);
  return {
    days, now: past.length - 1, end, pace, next, nextName: names.length === 1 ? names[0] : "Salário",
    why: why(e), insight: insight(end, pace, usual, next),
    whatIf: WHAT_IF.map((amount) => ({ amount, ...spending(e, amount, end) })),
  };
}
/** Diz o gasto por dia que entrou na conta, pra dar pra comparar com o "Pode gastar hoje". */
function insight(end, pace, usual, next) {
  const how = pace <= 0 ? "Sem gastar mais nada," : usual ? `Com seu gasto de costume, ${brl0(pace)} por dia,` : `Gastando ${brl0(pace)} por dia, como até agora,`;
  return end >= 0 ? `${how} você chega ${at(next)} com ${brl0(end)}.` : `${how} faltam ${brl0(-end)} até ${long(next)}.`;
}
const at = (d) => (Number(d.slice(8)) === 1 ? "no dia 1º" : `no dia ${Number(d.slice(8))}`);

function why(e) {
  const { reason, openBills } = e.safe;
  if (reason === "limit") return "É o que cabe nos seus limites.";
  if (reason === "over") return `Os limites de ${e.current.name} já acabaram.`;
  if (reason === "empty") return "O que está na conta já tem destino.";
  return openBills > 0 ? `Já separei ${brl0(openBills)} pras contas em aberto.` : `Tem ${brl0(e.balance)} na conta.`;
}

/** O que muda se a pessoa gastar esse valor hoje. */
function spending(e, amount, end) {
  const c = e.current, days = Math.max(1, e.daysToNext - 1), free = e.balance + e.coming(c) - e.safe.openBills - held(e.data.plans[c.key]) - amount;
  const room = e.limitsActive ? Math.min(free, e.limitsTotal - e.flexSpent(c) - amount) : free, perDay = Math.max(0, Math.trunc(room / days)), after = end - amount;
  return { perDay, end: after, text: `Gastando ${brl0(amount)} hoje, ${perDay > 0 ? `ficam ${brl0(perDay)} por dia até o salário` : "não sobra nada por dia até o salário"}.`,
    insight: after >= 0 ? `Você chega ${at(e.next.start)} com ${brl0(after)}.` : `Faltariam ${brl0(-after)} até ${long(e.next.start)}.` };
}

/** Quanto já foi do combinado, contra o que seria normal nesta altura do mês. */
export function rhythm(e) {
  const c = e.current, elapsed = Math.min(1, (daysUntil(c.start, e.today) + 1) / Math.max(1, c.length)), isLimit = e.limitsActive;
  const limit = isLimit ? e.limitsTotal : e.flexAverage, spent = e.flexSpent(c), ahead = Math.round(limit * elapsed) - spent, lines = e.lines(c);
  if (!lines.length) return null;
  return { name: c.name, spent, limit, elapsed, isLimit, ahead, tone: ahead >= 0 ? "bom" : "alto",
    text: `Foram ${brl0(spent)} ${isLimit ? `dos ${brl0(limit)} combinados` : `, e a média é ${brl0(limit)}`}.`.replace(" ,", ","),
    strong: `${brl0(Math.abs(ahead))} ${ahead >= 0 ? "abaixo" : "acima"}`,
    lines: lines.map((l) => ({ category: l.category, name: CATEGORIES[l.category], spent: l.spent, limit: l.reference, over: l.reference > 0 && l.over > 0 })) };
}

/** Os próximos sete dias, um por um: contas, entradas e assinaturas. `subs` vem de assinaturas.js. */
export function week(e, subs = null) {
  const until = addDays(e.today, 6), items = [], put = (day, x) => { if (day >= e.today && day <= until) items.push({ day, ...x }); };
  const old = e.carried, bills = [...(old?.bills ?? []).map((b) => [b, old.cycle]), ...[e.current, e.next].flatMap((c) => e.open(c).map((b) => [b, c]))], names = new Set();
  for (const [b, c] of bills) {
    const day = e.dueDate(b, c), amount = e.billAmount(b, c);
    if (!day || amount <= 0) continue;
    names.add(b.name.toLowerCase());
    put(day, { kind: "conta", id: b.id, name: b.name, amount: -amount, icon: b.category });
  }
  for (const c of [e.current, e.next]) {
    for (const i of e.data.incomes) if (i.enabled && isActive(i, c.key) && !e.receivedFrom(i, c) && e.incomeAmount(i, c) > 0) put(e.payday(i, c), { kind: "entrada", id: i.id, name: i.name, amount: e.incomeAmount(i, c), icon: "renda" });
  }
  for (const m of subs?.months ?? []) {
    for (const x of m.items) {
      const s = subs.list.find((y) => y.id === x.sub);
      if (x.state === "prevista" && !names.has(s.name.toLowerCase())) put(x.day, { kind: "assinatura", id: s.id, name: s.name, amount: x.amount === null ? null : -x.amount, letter: s.letter, color: s.color, ink: s.ink });
    }
  }
  return Array.from({ length: 7 }, (_, n) => {
    const day = addDays(e.today, n);
    return { day, label: n === 0 ? "hoje" : WD[weekday(day)], number: Number(day.slice(8)), items: items.filter((x) => x.day === day).map(({ day: _, ...x }) => x) };
  });
}
