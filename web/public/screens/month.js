// Mês e Preparar.
import { FLEXIBLE, CATEGORIES, brl, brl0, emptyPlan, isActive, keyName, long, round, sum } from "../kit.js";
import { S, allowance, anchor, change, go, limit, openSheet, partnerName, setLimits, suggested, swap } from "../state.js";
import { AddRow, Block, CategoryRow, Chip, Facts, Hero, Icon, Lines, NavRow, Pair, Rolling, Segments, StepperRow, Switch, Tip, html, useEffect, useRef, useState } from "../ui.js";

const planOf = (c) => S.data.plans[c.key] ?? emptyPlan();
const editPlan = (c, body, message = null) => change(message, (d) => {
  d.plans[c.key] = { ...emptyPlan(), ...d.plans[c.key] };
  body(d.plans[c.key]);
});

export function Month({ month }) {
  const e = S.engine, months = [...e.withData.slice(-3), e.next], c = months.find((m) => m.key === month) ?? e.current, before = useRef(c.start), back = c.start < before.current;
  before.current = c.start;
  return html`<div class="page"><header class="top"><h1 class="t1" tabindex="-1">Mês</h1></header>
    <div class="block" style=${{ marginTop: "14px" }}><div class="narrow"><${Segments} options=${months.map((m) => m.title)} selected=${months.indexOf(c)} onPick=${(i) => swap(`mes/${months[i].key}`)} /></div></div>
    <div key=${c.key} class=${`slide${back ? " back" : ""} grid`}>${c === e.next ? html`<${Future} c=${c} />` : html`<${Past} c=${c} />`}
      <${Block} title="Mais do mês">
        <${NavRow} icon="renda" title="Entradas" sub=${`${brl0(e.income(e.next))} em ${e.next.name}`} onClick=${() => go("entradas")} />
        ${S.data.partner && html`<${NavRow} icon="parceiro" title=${partnerName()} sub="Mesada, faturas e Pix" onClick=${() => go("parceiro")} />`}
        <${NavRow} icon="fatura" title="Cartões e dívidas" sub=${`${brl0(sum(S.data.bills.filter((b) => b.category === "dividas"), (b) => e.billAmount(b, e.next)))} de dívidas em ${e.next.name}`} onClick=${() => go("cartoes")} />
      <//></div></div>`;
}

function Past({ c }) {
  const e = S.engine, now = c === e.current, day = e.flexSpent(c), diff = day - e.flexAverage, lines = e.lines(c), forecast = S.data.forecasts[c.key], p = S.data.plans[c.key];
  const start = `O dia a dia levou ${brl0(day)}`;
  const text = e.withData.length < 2 ? `${start}.` : Math.abs(diff) < 10_000 ? `${start}, quase igual à sua média.` : `${start}, ${brl0(Math.abs(diff))} ${diff < 0 ? "abaixo" : "acima"} da sua média.`;
  const figure = (name, v, tone) => html`<div style=${{ flex: 1, minWidth: 0 }}><p class="small strong soft">${name}</p><p class=${`t2 ${tone}`} style=${{ fontSize: "25px" }}>${brl(v)}</p></div>`;
  return html`<div><section class="block" style=${{ marginTop: "24px" }}><div class="two">${forecast != null && figure("A previsão era sobrar", forecast, "muted")}${figure(now ? "Na conta, hoje" : `Na conta, em ${long(c.end)}`, e.balances(c).at(-1) ?? 0, "")}</div>
      <p style=${{ margin: "14px 0 18px" }}>${text}</p><${Facts} list=${[["Entrou", e.received(c)], ["Dia a dia", day], ["Parcelas", e.spent("parcelas", c)]]} /></section>
    ${now && p && (p.extras.some((x) => x.amount > 0) || p.reserve + p.debts > 0) && html`<${Ticks} c=${c} p=${p} />`}
    <${Block} title="Dia a dia">${lines.map((l) => html`<${CategoryRow} key=${l.category} line=${l} onClick=${() => go(`extrato/${l.category}/${c.key}`)} />`)}
      ${!lines.length && html`<p class="soft">Nenhum gasto neste mês.</p>`}<//></div>`;
}

/** O que o plano separou e já dá para tirar da frente. */
function Ticks({ c, p }) {
  const tick = (name, amount, on, flip) => html`<button key=${name} class="row" role="checkbox" aria-checked=${String(on)} onClick=${() => editPlan(c, flip, on ? `${name} voltou a ficar separado` : `${name}: feito`)}>
    <span class=${`check${on ? " on" : ""}`} style=${{ margin: "0 0 0 -8px" }}><i><${Icon} name="certo" size="16" /></i></span><${Lines} title=${name} /><span class=${`amount${on ? " off" : ""}`}>${brl(amount)}</span></button>`;
  return html`<${Block} title="Separado neste mês" note=${"Enquanto não estiver marcado, eu seguro esse dinheiro e ele não entra no \"pode gastar hoje\"."}>
    ${p.extras.filter((x) => x.amount > 0).map((x) => tick(x.name, x.amount, !!x.paid, (q) => { const y = q.extras.find((z) => z.id === x.id); y.paid = !y.paid; }))}
    ${p.reserve > 0 && tick("Reserva", p.reserve, p.reserveMoved, (q) => { q.reserveMoved = !q.reserveMoved; })}
    ${p.debts > 0 && tick("Adiantar dívidas", p.debts, p.debtsMoved, (q) => { q.debtsMoved = !q.debtsMoved; })}<//>`;
}

function Future({ c }) {
  const e = S.engine, f = e.forecast(c), p = planOf(c);
  return html`<div><section class="block" style=${{ marginTop: "24px" }}><p class="strong soft">Sobra prevista em ${c.name}</p><${Hero} value=${f.left} mid red=${f.left < 0} />
      <p class="soft" style=${{ margin: "8px 0 18px" }}>${e.nextMonthsText}</p><button class=${`big ${p.done ? "quiet" : "orange"}`} onClick=${() => go("preparar")}>${p.done ? "Mudar o plano" : `Preparar ${c.name}`}</button></section>
    <${Block} top="28">${[["Entra", f.income], ["Contas", f.bills], [`Só de ${c.name}`, f.extras], [e.limitsTotal > 0 ? "Dia a dia, pelos limites" : "Dia a dia, pela média", f.limits],
      ["Reserva", p.reserve], ["Adiantar dívidas", p.debts], ["Sem destino", f.left - p.reserve - p.debts]].map(([k, v]) => html`<${Pair} key=${k} name=${k} value=${brl(v)} />`)}<//>
    <${Block} title="Limites" link="Mudar" onLink=${() => go("limites")}>${FLEXIBLE.map((k) => html`<${Pair} key=${k} name=${CATEGORIES[k]} value=${brl0(limit(k))} />`)}<//></div>`;
}

// MARK: Listas que o plano, o começo e os ajustes repetem

export function BillList({ cycle }) {
  const e = S.engine;
  return html`${e.bills(cycle).map((b) => {
    const last = b.note ? null : e.lastPaid(b);
    return html`<button class="row" key=${b.id} onClick=${() => openSheet("conta", b.id)}><${Lines} title=${b.name} sub=${b.note ?? (last ? `Em ${last.cycle.name}: ${brl(last.amount)}` : "Ainda não apareceu no banco")} />
      <span class="amount">${brl(e.billAmount(b, cycle))}</span></button>`;
  })}<${AddRow} title="Outra conta" onClick=${() => openSheet("conta")} />`;
}

export function IncomeList({ cycle }) {
  const e = S.engine, { incomes } = S.data;
  const when = (i) => {
    if (!i.enabled) return i.note ?? "Não conta no plano";
    if (!isActive(i, cycle.key)) return i.until < cycle.key ? `Contou até ${keyName(i.until)}` : `Começa em ${keyName(i.from)}`;
    if (!i.variable) return `Cai em ${long(e.payday(i, cycle))}${i.until ? `, até ${keyName(i.until)}` : ""}`;
    const last = S.data.transactions.find((t) => t.incomeId === i.id && !t.ignored);
    return last ? `Conta quando cair. Último: ${brl0(last.amount)} em ${long(last.day)}` : "Conta quando cair";
  };
  return html`${incomes.filter((i) => i.extras[cycle.key]?.amount > 0).map((i) => html`<${Tip} key=${`x${i.id}`}><p><b>${i.name}</b> vem com <b>${brl(i.extras[cycle.key].amount)}</b> a mais desta vez: ${i.extras[cycle.key].reason}. ${e.cycle(2).title} volta ao normal, então guarde esse extra.</p><//>`)}
    ${incomes.filter((i) => !i.until || i.until >= e.current.key).map((i) => html`<div key=${i.id} class="hoverable" style=${{ display: "flex", alignItems: "center", gap: "12px", borderTop: "1px solid var(--line)" }}>
      <button class="row" style=${{ border: 0, flex: 1, minWidth: 0 }} onClick=${() => openSheet("entrada", i.id)}><${Lines} title=${i.name} sub=${when(i)} />
        <span class=${`amount${i.enabled ? "" : " off"}`}>${!isActive(i, cycle.key) ? i.until < cycle.key ? "saiu" : "depois" : i.variable && !e.incomeAmount(i, cycle) ? "varia" : brl(e.incomeAmount(i, cycle))}</span></button>
      <${Switch} on=${i.enabled} label=${`Contar ${i.name}`} onChange=${(on) => change(null, (d) => { d.incomes.find((x) => x.id === i.id).enabled = on; })} /></div>`)}
    <${AddRow} title="Outra entrada" onClick=${() => openSheet("entrada")} />`;
}

export function LimitsEditor() {
  const e = S.engine, total = e.limitsTotal, days = Math.max(e.next.length, 1);
  return html`${e.flexAverage > 0 && html`<div class="chips fill" style=${{ marginBottom: "14px" }}>${[["Como hoje", 1], ["Cortar 20%", 0.8], ["Cortar 40%", 0.6]].map(([name, k]) => {
    const s = suggested(k);
    return html`<${Chip} key=${name} on=${FLEXIBLE.every((c) => limit(c) === s[c])} onClick=${() => setLimits((l) => Object.assign(l, s))}>${name}<//>`;
  })}</div>`}
  <p class="strong" style=${{ marginBottom: "14px" }}><span class="nb"><${Rolling} value=${total} /> no mês</span>, <span class="nb">${brl0(round((total * 7) / days))} por semana</span>, <span class="nb">${brl(round(total / days))} por dia</span></p>
  ${FLEXIBLE.map((c) => html`<${StepperRow} key=${c} title=${CATEGORIES[c]} sub=${e.average(c) > 0 ? `Média: ${brl0(e.average(c))}` : "Ainda sem média"} icon=${c} value=${limit(c)} step=${5000}
    onChange=${(v) => setLimits((l) => { l[c] = v; })} />`)}`;
}

// MARK: Preparar

const IDEAS = [["Imposto", "Imposto de renda, INSS ou da empresa", "dividas"], ["IPVA e licenciamento", "Costuma vencer em janeiro e fevereiro", "transporte"], ["Outro gasto do mês", "Matrícula, viagem, presente", "compras"]];
const Head = ({ title, sub }) => html`<h1 class="t1" style=${{ fontSize: "28px" }} tabindex="-1">${title}</h1><p class="soft" style=${{ margin: "8px 0 20px" }}>${sub}</p>`;

const STEPS = [
  function Income({ c }) {
    return html`<${Head} title=${`Quanto entra em ${c.name}?`} sub=${`O mês começa quando cai o ${anchor()?.name ?? "salário"}, não no dia 1º.`} /><${IncomeList} cycle=${c} />`;
  },
  function Fixed({ c }) {
    // Contas em que o banco mostrou pelo menos 5% e R$ 5 a mais.
    const e = S.engine, changed = S.data.bills.flatMap((b) => {
      const last = b.cardId || b.id === allowance()?.id ? null : e.lastPaid(b);
      return last && last.amount - b.amount >= Math.max(500, b.amount / 20) ? [{ b, ...last }] : [];
    }).slice(0, 2);
    return html`<${Head} title="As contas estão certas?" sub="Comparei cada uma com o que saiu do banco." />
      ${changed.map(({ b, amount, cycle }) => html`<${Tip} key=${b.id}><p>Você combinou ${brl(b.amount)} pra <b>${b.name}</b>, mas saíram <b>${brl(amount)}</b> em ${cycle.name}.</p>
        <button class="big quiet" onClick=${() => change(`${b.name} agora é ${brl(amount)}`, (d) => { d.bills.find((x) => x.id === b.id).amount = amount; })}>Usar ${brl(amount)}</button><//>`)}<${BillList} cycle=${c} />`;
  },
  function Extras({ c }) {
    const p = planOf(c), set = (name, v) => editPlan(c, (q) => {
      const x = q.extras.find((y) => y.name === name);
      if (x) x.amount = v; else q.extras.push({ id: crypto.randomUUID().toUpperCase(), name, amount: v, paid: false });
    });
    const rows = [...p.extras.filter((x) => !IDEAS.some((i) => i[0] === x.name)).map((x) => [x.name, x.note ?? "Só neste mês", "compras"]), ...IDEAS.map(([n, s, i]) => [n, p.extras.find((x) => x.name === n)?.note ?? s, i])];
    return html`<${Head} title=${`Tem gasto só de ${c.name}?`} sub="É o que costuma furar o mês, porque não aparece nas contas de sempre." />
      ${p.extras.filter((x) => !x.amount && x.suggested > 0).map((x) => html`<${Tip} key=${x.name}><p><b>${x.name}</b>: ${x.note ?? `eu sugiro ${brl0(x.suggested)}`}. Aqui ainda não tem nada.</p>
        <button class="big quiet" onClick=${() => set(x.name, x.suggested)}>Colocar ${brl0(x.suggested)}</button><//>`)}
      ${rows.map(([name, sub, icon]) => html`<${StepperRow} key=${name} title=${name} sub=${sub} icon=${icon} step=${10_000} value=${p.extras.find((x) => x.name === name)?.amount ?? 0} onChange=${(v) => set(name, v)} />`)}`;
  },
  function Daily() {
    const avg = S.engine.flexAverage;
    return html`<${Head} title="Quanto vai pro dia a dia?" sub=${avg > 0 ? `Nos últimos meses foram ${brl0(avg)} em média.` : "Mercado, delivery, transporte e saídas."} /><${LimitsEditor} />`;
  },
  function Leftover({ c }) {
    const e = S.engine, p = planOf(c), { left } = e.forecast(c);
    return html`<${Head} title="Pra onde vai a sobra?" sub="Dinheiro sem destino some no dia a dia. Diga antes." /><${Tip}><p>${e.nextMonthsText}</p><//>
      <${StepperRow} title="Reserva" sub="Pra o mês não zerar de novo" icon="reserva" step=${25_000} max=${left - p.debts} value=${p.reserve} onChange=${(v) => editPlan(c, (q) => { q.reserve = v; })} />
      <${StepperRow} title="Adiantar dívidas" sub="Comece pela menor" icon="dividas" step=${25_000} max=${left - p.reserve} value=${p.debts} onChange=${(v) => editPlan(c, (q) => { q.debts = v; })} />
      <${Pair} name="Sem destino" value=${brl(left - p.reserve - p.debts)} />`;
  },
];

export function StepBar({ step, count, onBack, close }) {
  return html`<div class="bar"><div class="col"><button class="round" aria-label=${close ? "Fechar" : "Voltar"} onClick=${onBack}><${Icon} name=${close ? "fechar" : "volta"} /></button>
    <span class="bars" aria-hidden="true">${Array.from({ length: count }, (_, i) => html`<i key=${i} class=${i <= step ? "done" : ""}></i>`)}</span><span class="small strong muted">${step + 1} de ${count}</span></div></div>`;
}

export function Prepare() {
  const e = S.engine, c = e.next, after = e.cycle(2), [step, setStep] = useState(0), [back, setBack] = useState(false), box = useRef(null), Step = STEPS[step];
  const move = (by) => { setBack(by < 0); setStep(step + by); };
  useEffect(() => {
    box.current.scrollTo(0, 0);
    box.current.querySelector("h1")?.focus({ preventScroll: true });
  }, [step]);
  const total = (name, v) => html`<div><small class="soft">${name}</small><b style=${v < 0 ? { color: "var(--orange-soft)" } : null}><${Rolling} value=${v} /></b></div>`;
  return html`<div class="cover" ref=${box}><${StepBar} step=${step} count=${5} close=${!step} onBack=${() => (step ? move(-1) : go("hoje"))} />
    <div class=${`col slide${back ? " back" : ""}`} key=${step} style=${{ paddingTop: "14px", paddingBottom: "32px" }}><${Step} c=${c} /></div>
    <div class="foot dark"><div class="col"><div class="sums">${total(`Sobra em ${c.name}`, e.forecast(c).left)}${total(`Em ${after.name}`, e.forecast(after).left)}</div>
      <button class="big white" onClick=${() => {
        if (step < 4) return move(1);
        editPlan(c, (p) => { p.done = true; }, `${c.title} está pronto`);
        return go(`mes/${c.key}`);
      }}>${step === 4 ? "Fechar o plano" : "Continuar"}</button></div></div></div>`;
}
