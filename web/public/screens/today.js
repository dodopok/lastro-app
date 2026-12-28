// Hoje, Conselhos e Posso comprar?
import { CATEGORIES, FLEXIBLE, brl, brl0, cap, emptyPlan, full, long, markPaid, round, sum } from "../kit.js";
import { outlook, rhythm, week } from "../previsao.js";
import { S, billOf, change, go, incomeOf, limit, openSheet, payables, subs } from "../state.js";
import { BigMoney, Block, Chips, Hero, Icon, Meter, NavRow, Page, Rolling, html, useState } from "../ui.js";
import { Curve, Rhythm, SubsCard, Week } from "./outlook.js";

const Band = ({ title, sub, onClick }) => html`<button class="band" onClick=${onClick}><span><b>${title}</b><small>${sub}</small></span><${Icon} name="seta" /></button>`;
const BROKEN = ["LOGIN_ERROR", "OUTDATED", "WAITING_USER_INPUT"];

/** O que tem prazo. Cada um traz o que fazer e some quando está resolvido. */
function Alert({ a }) {
  const e = S.engine, bill = billOf(a.billId);
  return html`<article class=${`alert${a.kind === "late" || a.kind === "short" ? " hot" : ""}`}><h3>${a.title}</h3><p class="soft">${a.body}</p>
    ${bill && html`<div class="two"><button class="big quiet" onClick=${() => change(`${bill.name}: paga`, (d) => { markPaid(d, bill.id, a.month, { day: e.today }); })}>Já paguei</button><button class="big plain" onClick=${() => openSheet("conta", bill.id)}>Ver a conta</button></div>`}
    ${a.kind === "pace" && html`<button class="big quiet" onClick=${() => go(`extrato/${a.category}`)}>Ver os gastos</button>`}</article>`;
}

const NO_BANK = "Ligue o banco ou traga um extrato pra eu saber quanto tem na conta.";

/** O número do dia, a curva do mês e o "e se eu gastar hoje". */
function Outlook({ e, o }) {
  const [amount, setAmount] = useState(null), [sel, setSel] = useState(null), test = o.whatIf.find((x) => x.amount === amount), day = sel === null ? null : o.days[sel];
  const balance = day && day.balance - (sel > o.now ? test?.amount ?? 0 : 0);
  const [text, strong] = day ? [`${cap(long(day.day))}, ${sel > o.now ? "deve ter" : "tinha"} ${brl0(balance)}.`, day.note] : test ? [test.text, test.insight] : [o.why, o.insight];
  return html`<div class="today"><div><h1 class="ask" tabindex="-1">Pode gastar hoje</h1><${Hero} value=${test ? test.perDay : e.safe.perDay} />
      <p class="readout" aria-live="polite">${text} <b>${strong}</b></p></div>
    <div><${Curve} o=${o} spend=${amount} sel=${sel} onSel=${setSel} />
      <div class="whatif"><span>E se eu gastar hoje</span>${o.whatIf.map((x) => html`<button key=${x.amount} aria-pressed=${String(x.amount === amount)} onClick=${() => setAmount(x.amount === amount ? null : x.amount)}>${brl0(x.amount)}</button>`)}</div></div></div>`;
}

const Shortcut = ({ icon, title, onClick }) => html`<button onClick=${onClick}><${Icon} name=${icon} size="22" />${title}</button>`;

export function Today() {
  const e = S.engine, n = e.questions.length, plan = S.data.plans[e.next.key], { now } = payables(), broken = S.data.items.find((i) => BROKEN.includes(i.status));
  const o = outlook(e), r = rhythm(e), list = subs(), days = week(e, list);
  return html`<div class="page">
    <header class="dark head">
      <div class="top" style=${{ padding: 0 }}><p class="strong">${cap(full(e.today))}</p><button class="round" aria-label="Ajustes" onClick=${() => go("ajustes")}><${Icon} name="ajustes" /></button></div>
      ${o ? html`<${Outlook} e=${e} o=${o} />` : html`<div class="today"><div><h1 class="ask" tabindex="-1">Pode gastar hoje</h1><${Hero} value=${e.safe.perDay} /><p class="readout">${NO_BANK}</p></div></div>`}
    </header>
    ${broken && html`<${Band} title=${`${broken.name} parou de atualizar`} sub="Entre no Meu Pluggy e autorize de novo" onClick=${() => go("bancos")} />`}
    ${now.length > 0 && html`<${Band} title=${now.length === 1 ? "1 conta pra pagar" : `${now.length} contas pra pagar`} sub=${`${brl0(sum(now, (x) => x.amount))}. Eu copio o Pix de cada uma`} onClick=${() => go("pagar")} />`}
    ${n > 0 && html`<${Band} title=${n === 1 ? "1 coisa pra conferir" : `${n} coisas pra conferir`} sub="O resto eu já entendi sozinho" onClick=${() => go("conferir")} />`}
    ${e.alerts.length > 0 && html`<${Block} title="Pra resolver" top="20"><div class="alerts">${e.alerts.map((a) => html`<${Alert} key=${a.id} a=${a} />`)}</div><//>`}
    <div class="grid">
      <div>${r && html`<${Block} title=${`Seu ritmo em ${r.name}`} link="Ver o mês" onLink=${() => go("mes")}><${Rhythm} r=${r} /><//>`}
        <${Block} top="20"><div class="shortcuts"><${Shortcut} icon="renda" title="Recebi" onClick=${() => openSheet("recebi")} /><${Shortcut} icon="mais" title="Anotar gasto" onClick=${() => openSheet("dinheiro")} />
          <${Shortcut} icon="contas" title=${plan?.done ? `${e.next.title} pronto` : `Preparar ${e.next.name}`} onClick=${() => go("preparar")} /></div><//></div>
      <div><${Block} title="Próximos 7 dias"><${Week} days=${days} /><//>
        <${Block} top="20"><${SubsCard} r=${list} /><//>
        <${Block} top="16"><${NavRow} icon="comprar" title="Posso comprar?" sub="Veja o efeito nos próximos meses" onClick=${() => go("comprar")} />
          <${NavRow} icon="conselhos" title="Conselhos" sub=${e.advice[0]?.title ?? "Aparecem quando houver gastos"} onClick=${() => go("conselhos")} /><//></div>
    </div>
  </div>`;
}

// MARK: Conselhos

const Done = ({ children }) => html`<p class="strong green" style=${{ display: "flex", gap: "8px" }}><${Icon} name="certo" />${children}</p>`;

function Action({ a }) {
  const e = S.engine, next = e.next, quiet = (text, to) => html`<button class="big quiet" onClick=${() => go(to)}>${text}</button>`;
  if (a.kind === "gap") {
    const kept = S.data.plans[next.key]?.reserve ?? 0, cuts = a.limits && FLEXIBLE.filter((c) => a.limits[c] < (e.limitsTotal > 0 ? limit(c) : e.average(c)));
    return html`${a.reserve && (kept >= a.reserve ? html`<${Done}>${`${brl0(kept)} já estão na reserva de ${next.name}`}<//>`
        : html`<button class="big" onClick=${() => change(`Reserva de ${next.name}: ${brl0(a.reserve)}`, (d) => { d.plans[next.key] = { ...emptyPlan(), ...d.plans[next.key], reserve: a.reserve }; })}>Guardar ${brl0(a.reserve)} de ${next.name}</button>`)}
      ${cuts?.length > 0 && html`<p class="strong small" style=${{ marginTop: "6px" }}>${a.reserve ? "Ou gaste menos, com estes limites:" : "Com estes limites, fecha:"}</p>
        <div>${cuts.map((c) => html`<div class="pair" key=${c}><span>${CATEGORIES[c]}</span><span><span class="muted">${brl0(e.limitsTotal > 0 ? limit(c) : e.average(c))} pra </span><b>${brl0(a.limits[c])}</b></span></div>`)}</div>
        <button class="big quiet" onClick=${() => {
          const had = e.limitsActive;
          change("Limites ajustados", (d) => {
            Object.assign(d.limits, a.limits);
            if (!had) d.settings.limitsFrom ??= next.start;
          });
        }}>Usar estes limites</button>`}
      ${!a.reserve && !cuts?.length && quiet("Rever as contas", "contas")}`;
  }
  if (a.kind === "billAmount") return html`<button class="big quiet" onClick=${() => change(`${billOf(a.billId).name}: ${brl0(a.amount)}`, (d) => { d.bills.find((b) => b.id === a.billId).amount = a.amount; })}>Usar ${brl0(a.amount)} no plano</button>`;
  if (a.kind === "outside") return quiet("Dizer o que foi", a.partner ? "parceiro" : "extrato/pessoas");
  if (a.kind === "freed") return quiet("Ver as dívidas", "cartoes");
  if (a.kind === "dayToDay") return html`<button class="big" onClick=${() => go("limites")}>Definir limites</button>`;
  if (a.kind === "topCategory") {
    const c = a.category, cut = round((e.average(c) * 2) / 3 / 5000) * 5000;
    if (limit(c) > 0 && limit(c) <= cut) return html`<${Done}>Seu limite já é ${brl0(limit(c))}<//>`;
    return html`<button class="big quiet" onClick=${() => {
      const had = e.limitsActive;
      change(`${CATEGORIES[c]} de ${next.name}: ${brl0(cut)}`, (d) => {
        d.limits[c] = cut;
        if (!had) d.settings.limitsFrom ??= next.start;
      });
    }}>Usar em ${next.name}</button>`;
  }
  if (a.kind === "oneOff") {
    const extra = incomeOf(a.incomeId)?.extras[next.key]?.amount ?? 0;
    if ((S.data.plans[next.key]?.reserve ?? 0) >= extra) return html`<${Done}>Já está na reserva de ${next.name}<//>`;
    return html`<button class="big" onClick=${() => change(`Reserva de ${next.name}: ${brl0(extra)}`, (d) => { d.plans[next.key] = { ...emptyPlan(), ...d.plans[next.key], reserve: extra }; })}>Pôr na reserva de ${next.name}</button>`;
  }
  if (a.kind === "dry") {
    return html`<div class="stack">${a.dry.map((x) => html`<div key=${x.cycle.key} class="strong" style=${{ display: "grid", gridTemplateColumns: "92px 1fr 62px", gap: "10px", alignItems: "center", fontSize: "15px" }}>
      <span>${x.cycle.title}</span><${Meter} value=${x.days / Math.max(x.cycle.length, 1)} tall="10" /><span style=${{ textAlign: "right" }}>${x.days === 1 ? "1 dia" : `${x.days} dias`}</span></div>`)}</div>`;
  }
  if (a.kind === "installments") return quiet("Ver parcelas", "cartoes");
  if (a.kind === "unlabeled") return quiet("Dizer o que foi", "parceiro");
  return quiet("Ver os gastos", `extrato/${a.category}`);
}

export function Advice() {
  const list = S.engine.advice;
  return html`<${Page} title="Conselhos" lead="Do maior pro menor efeito, com os números do seu extrato.">
    <section class="block" style=${{ marginTop: "20px" }}><div class="narrow">
      ${list.map((a, i) => html`<article class="advice" key=${a.kind + a.title} style=${{ animationDelay: `${Math.min(i, 6) * 70}ms` }}><h2>${a.title}</h2><p class="soft">${a.body}</p><${Action} a=${a} /></article>`)}
      ${!list.length && html`<p class="soft">Com um mês de gastos eu já consigo te dar conselhos.</p>`}
    </div></section><//>`;
}

// MARK: Posso comprar?

function words(amount, times, r) {
  if (!amount) return ["Digite o valor", "Eu comparo com a sobra dos próximos meses."];
  const parts = times > 1 ? `São ${times} parcelas de ${brl(r.installment)}. ` : "", first = r.months[0];
  if (r.verdict === "fits") return ["Cabe", `${parts}A sobra de ${first.cycle.name} fica em ${brl0(first.with)}.`];
  if (r.verdict === "tight") return ["Cabe, mas aperta", `${parts}Sobra pouca folga nos próximos meses.`];
  if (first.with >= 0) return ["Melhor não", `${parts}${first.cycle.title} cabe, mas os meses seguintes vão precisar dessa sobra.`];
  return ["Melhor não", `${parts}${first.cycle.title} ficaria ${brl0(-first.with)} no vermelho.`];
}

export function CanBuy() {
  const [amount, setAmount] = useState(0), [times, setTimes] = useState(1);
  const r = S.engine.canBuy(amount, times), [title, text] = words(amount, times, r), look = !amount || r.verdict === "tight" ? "" : r.verdict;
  return html`<${Page} title="Posso comprar?"><div class="block" style=${{ marginTop: "16px" }}><div class="buy">
    <div class="stack"><${BigMoney} label="Valor da compra" value=${amount} onChange=${setAmount} />
      <${Chips} kind="scroll" list=${[1, 2, 3, 6, 10, 12].map((n) => [n, n === 1 ? "À vista" : `${n}x`])} value=${times} onPick=${setTimes} /></div>
    <div><div class=${`verdict ${look}`} aria-live="polite" style=${{ marginTop: "16px" }}><${Icon} size="28" name=${!amount ? "duvida" : r.verdict === "no" ? "mao" : r.verdict === "tight" ? "alerta" : "certo"} />
      <div><h2>${title}</h2><p>${text}</p></div></div>
      <table style=${{ marginTop: "20px" }}><thead><tr><th>Sobra em</th><th>sem comprar</th><th>comprando</th></tr></thead><tbody>
        ${r.months.slice(0, 3).map((m) => html`<tr key=${m.cycle.key}><td>${m.cycle.title}</td><td>${brl0(m.without)}</td><td class=${m.with < 0 ? "red" : ""}><${Rolling} value=${m.with} /></td></tr>`)}</tbody></table></div>
  </div></div><//>`;
}
