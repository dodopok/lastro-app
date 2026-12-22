// Entradas, o par, cartões, dívidas e limites.
import { addMonths, amountIn, brl, brl0, counts, isOut, itemsDue, keyName, label, labelKey, long, monthName, nameCase, rule, short, sum, answer, ymd } from "../kit.js";
import { S, allowance, billOf, cardOf, change, go, incomeOf, openSheet } from "../state.js";
import { AddRow, Block, Chip, Chips, Facts, Hero, Lines, Meter, NavRow, Page, Pair, SwitchRow, Tip, html } from "../ui.js";
import { IncomeList, LimitsEditor } from "./month.js";

const Plain = ({ title, sub, value, alert }) => html`<div class="row"><${Lines} title=${title} sub=${sub} alert=${alert} />${value != null && html`<span class="amount">${brl(value)}</span>`}</div>`;

export function Incomes() {
  const { next, unclaimed } = S.engine;
  return html`<${Page} title="Entradas" lead=${`O que está ligado conta no plano de ${next.name}. Mudou o salário ou o emprego? Toque na entrada.`}><div class="grid">
    <${Block} top="20"><button class="big" style=${{ marginBottom: "16px" }} onClick=${() => openSheet("recebi")}>Recebi</button>${S.data.incomes.map((i) => html`<${Drift} key=${i.id} i=${i} />`)}<${IncomeList} cycle=${next} /><//>
    <${Block} title="O que o banco mostrou" note="Últimos recebimentos de cada uma.">${S.data.incomes.map((i) => {
      const got = S.data.transactions.filter((t) => t.incomeId === i.id && !t.ignored).slice(0, 3).reverse().map((t) => brl0(t.amount));
      return html`<${Plain} key=${i.id} title=${i.name} sub=${got.join(", ") || "Ainda não apareceu"} />`;
    })}<//>
    ${unclaimed.length > 0 && html`<${Block} title="Chegou mais de uma vez" note="Se é uma renda sua, eu passo a reconhecer. Se é empréstimo ou devolução, deixe como está.">${unclaimed.slice(0, 5).map((u) => {
      const name = nameCase(u.pattern.replace(/^TRANSFERENCIA RECEBIDA - /, ""));
      return html`<button class="row" key=${u.pattern} onClick=${() => openSheet("entrada", { name, matchers: [u.pattern.replace(/^TRANSFERENCIA RECEBIDA - /, "")], variable: true, tolerance: 0, rule: rule.day(ymd(u.list[0].day)[2]) })}>
        <${Lines} title=${name} sub=${`${u.list.length} vezes, a última em ${long(u.list[0].day)}`} /><span class="amount">${brl(u.total)}</span></button>`;
    })}<//>`}</div><//>`;
}

/** O banco mostrou outro valor duas vezes seguidas. */
function Drift({ i }) {
  const { next } = S.engine, now = S.engine.drift(i);
  if (now === null) return null;
  return html`<${Tip}><p><b>${i.name}</b> está em ${brl(amountIn(i, next.key))}, mas os dois últimos vieram diferentes. O mais recente foi <b>${brl(now)}</b>.</p>
    <button class="big quiet" onClick=${() => change(`${i.name}: ${brl(now)} a partir de ${next.name}`, (d) => { const x = d.incomes.find((y) => y.id === i.id); x.changes = { ...x.changes, [next.key]: now }; })}>Usar ${brl(now)}</button><//>`;
}

export function Partner() {
  const e = S.engine, c = e.current, p = S.data.partner;
  if (!p) return html`<${Page} title="Dividir com alguém" lead="Eu separo os Pix de vocês em mesada, fatura e casa."><${Block}><button class="big" onClick=${() => openSheet("parceiro")}>Começar</button><//><//>`;
  const pix = e.partnerPix(c), sent = pix.filter(isOut), out = sum(sent, (t) => -t.amount), back = sum(pix.filter((t) => !isOut(t)), (t) => t.amount), a = allowance();
  const blank = sum(sent.filter((t) => !t.label && !t.billId), (t) => -t.amount);
  // Os dois meses anteriores também contam na média, então dá para rotular os maiores.
  const older = e.withData.filter((x) => x !== c).slice(-2).flatMap((x) => e.partnerPix(x)).filter((t) => isOut(t) && !t.label && !t.billId && t.amount <= -10_000).sort((x, y) => x.amount - y.amount).slice(0, 12);
  const row = (t) => html`<div key=${t.id} style=${{ padding: "14px 0", borderTop: "1px solid var(--line)" }}>
      <div class="pair" style=${{ border: 0, minHeight: "32px" }}><b>${brl(-t.amount)}</b><span class="small muted">${long(t.day)}</span></div><${Chips} list=${chips} value=${labelKey(t.label)} onPick=${(k) => pick(t, k)} /></div>`;
  const chips = [["mesada", "Mesada"], ...S.data.cards.map((k) => [`fatura:${k.id}`, k.name]), ["casa", "Casa"]];
  const pick = (t, k) => change(null, (d) => {
    if (labelKey(t.label) !== k) return answer(d, t.id, { label: k === "mesada" ? label.mesada() : k === "casa" ? label.casa() : label.fatura(k.slice(7)) });
    const x = d.transactions.find((y) => y.id === t.id);
    delete x.label;
    delete x.billId;
    x.category = "parceiro";
    return undefined;
  });
  return html`<${Page} title=${p.name} lead=${`${sent.length} Pix desde ${long(c.start)}. Separo mesada, faturas e casa pra você não misturar.`}>
    <div class="block" style=${{ marginTop: "22px" }}><${Facts} list=${[["Você mandou", out], ["Voltou", back], ["Diferença", out - back]]} /></div>
    <div class="grid"><div><${Block} top="20"><${Plain} title="Mesada" sub=${`Combinado: ${brl0(a?.amount ?? 0)}`} value=${e.partnerSent("mesada", c)} />
      ${S.data.cards.map((k) => {
        const b = S.data.bills.find((x) => x.cardId === k.id);
        return html`<${Plain} key=${k.id} title=${`Fatura ${k.name}`} sub=${b ? `Previsto: ${brl0(b.amount)}` : "Sem valor previsto"} value=${e.partnerSent(`fatura:${k.id}`, c)} />`;
      })}<${Plain} title="Casa" sub="Gastos dos dois" value=${e.partnerSent("casa", c)} />
      ${blank > 0 && html`<${Plain} title="Sem rótulo" sub="Escolha em Pix do mês o que era" alert value=${blank} />`}<//>
    <${Block} title="Mesada">${a && html`<${NavRow} icon="parceiro" title="Valor da mesada" sub=${`${brl0(a.amount)} com ${incomeOf(a.incomeId)?.name ?? "nenhum salário"}`} onClick=${() => openSheet("conta", a.id)} />`}
      <${SwitchRow} title="Descontar o que passar" sub=${`Mesada de ${e.next.name}: ${brl0(a ? e.billAmount(a, e.next) : 0)}`} on=${p.discountOverflow} onChange=${(on) => change(null, (d) => { d.partner.discountOverflow = on; })} />
      <${NavRow} icon="pessoas" title="Nome e como aparece no banco" sub=${p.matchers.join(", ")} onClick=${() => openSheet("parceiro")} /><//></div>
    ${sent.length > 0 && html`<${Block} title="Pix do mês">${[...sent].sort((x, y) => x.amount - y.amount).slice(0, 12).map(row)}<//>`}
      ${older.length > 0 && html`<${Block} title="Meses anteriores, sem rótulo" note="Os maiores. Dizer o que foi deixa a média certa.">${older.map(row)}<//>`}</div><//>`;
}

function cardNote(c) {
  const inv = S.engine.invoice(c), b = S.data.bills.find((x) => x.cardId === c.id);
  if (inv?.purchases.length) return `Fatura aberta: ${brl0(inv.total)}, fecha dia ${ymd(inv.closes)[2]}`;
  return b ? `${brl0(b.amount)} previstos em ${S.engine.next.name}` : c.accountId ? "Sem compras nesta fatura" : "Ainda não está ligado";
}

function debtNote(b) {
  if (b.items?.length) {
    const t = S.engine.tab(b);
    return t.left > 0 ? `Faltam ${brl0(t.left)}, até ${keyName(t.end)} de ${t.end.slice(0, 4)}` : "Nada parcelado em aberto";
  }
  if (!(b.debtLeft > 0 && b.amount > 0)) return "Diga quanto falta pra eu calcular o fim";
  const n = Math.ceil(b.debtLeft / b.amount), end = S.engine.cycle(n);
  return `Faltam ${brl0(b.debtLeft)}, acaba em ${n === 1 ? "1 mês" : `${n} meses`}${n <= 12 ? `, ${end.name} de ${end.year}` : ""}`;
}

export function Cards() {
  const e = S.engine, d = S.data, debts = d.bills.filter((b) => b.category === "dividas" && !b.cardId), parts = new Map();
  for (const t of e.transactions(e.current)) if (t.category === "parcelas" && counts(t)) parts.set(t.title, (parts.get(t.title) ?? 0) - t.amount);
  return html`<${Page} title="Cartões e dívidas"><div class="grid"><div><${Block} title="Cartões" top="16">
      ${d.cards.map((c) => html`<${NavRow} key=${c.id} icon="fatura" title=${c.name} sub=${cardNote(c)} onClick=${() => go(`cartao/${c.id}`)} />`)}<${AddRow} title="Outro cartão" onClick=${() => openSheet("cartao")} /><//>
    <${Block} top="20"><${Tip}><p>Pagar a fatura <b>não conta como gasto</b>. O gasto é cada compra do cartão, então nada entra duas vezes.</p><//><//></div>
    <div><${Block} title="Parcelas no Pix e boleto" top="16" note=${parts.size ? `Levam ${brl0(e.average("parcelas"))} por mês, em média.` : "Nenhuma neste mês."}>${[...parts].sort((a, b) => b[1] - a[1]).map(([k, v]) => html`<${Pair} key=${k} name=${k} value=${brl(v)} />`)}<//>
    <${Block} title="Dívidas" note=${debts.length ? `${brl0(sum(debts, (b) => e.billAmount(b, e.next)))} em ${e.next.name}.` : "Nenhuma conta marcada como dívida."}>${debts.map((b) => html`<button class="row" key=${b.id} onClick=${() => go(`divida/${b.id}`)}><${Lines} title=${b.name} sub=${debtNote(b)} /><span class="amount">${brl(e.billAmount(b, e.next))}</span></button>`)}<//></div></div><//>`;
}

/** O que falta pagar a alguém, compra por compra, e o que já foi mandado. */
export function Debt({ id }) {
  const b = billOf(id), e = S.engine;
  if (!b) return html`<${Page} title="Dívida" lead="Esta conta foi apagada." up="cartoes" />`;
  const t = e.tab(b), has = b.items?.length > 0, top = Math.max(...t.months.map((m) => m.amount), 1), open = t.items.filter((x) => x.left > 0 || !x.item.count), done = t.items.filter((x) => x.item.count && !x.left);
  const row = ({ item: x, done: n, left, end }) => html`<button class="row" key=${x.id} onClick=${() => openSheet("compra", { bill: id, item: x.id })}>
    <${Lines} title=${x.title} sub=${!x.count ? "Todo mês" : left > 0 ? x.count === 1 ? `Uma vez só, em ${keyName(end)}` : `${n === 0 ? "Nenhuma" : n} de ${x.count} ${n > 1 ? "pagas" : "paga"}, faltam ${brl(left)} até ${keyName(end)}` : `${x.count === 1 ? "Paga" : `As ${x.count} pagas`}`} /><span class=${`amount${left > 0 || !x.count ? "" : " off"}`}>${brl(x.amount)}</span></button>`;
  const add = html`<div class="stack" style=${{ marginTop: "16px" }}><button class="big quiet" onClick=${() => openSheet("colar", id)}>Colar uma lista</button><button class="big plain" onClick=${() => openSheet("compra", { bill: id })}>Anotar uma compra</button></div>`;
  return html`<${Page} title=${b.name} up="cartoes"><div class="grid"><div>
    ${has ? html`<section class="block" style=${{ marginTop: "16px" }}><p class="strong soft">Falta pagar</p><${Hero} value=${t.left} mid />
        <p class="soft" style=${{ marginTop: "8px" }}>${t.end ? `Acaba em ${keyName(t.end)} de ${t.end.slice(0, 4)}. ` : ""}${`Em ${keyName(t.from)} são ${brl(itemsDue(b, t.from))}.`}</p>
        ${Math.abs(t.difference) >= 100 && html`<div style=${{ marginTop: "14px" }}><${Tip}><p>${t.difference < 0 ? `Você mandou ${brl(-t.difference)} a menos do que as parcelas pediam.` : `Você mandou ${brl(t.difference)} a mais do que as parcelas pediam.`}</p><//></div>`}</section>
      <${Block} title="Próximos meses" note="Em reais."><div class="cols" style=${{ gridTemplateColumns: `repeat(${t.months.length}, 1fr)`, gap: "8px" }}>${t.months.map((m) => html`<div key=${m.key}><span>${brl0(m.amount).replace(/^R\$\s*/, "")}</span><i style=${{ height: `${Math.max(3, (m.amount / top) * 96)}px` }}></i><span class="muted">${keyName(m.key).slice(0, 3)}</span></div>`)}</div><//>
      <${Block} title="Compras" note="A cada mês pago, eu avanço as parcelas sozinho.">${open.map(row)}${add}<//>
      ${done.length > 0 && html`<${Block} title="Já quitadas">${done.map(row)}<//>`}`
    : html`<${Block} top="16"><${Tip}><p>Anote cada compra com o número de parcelas. Eu mostro quanto falta, até quando vai e quanto cai em cada mês.</p><//>${add}<//>`}</div>
    <div><${Block} title="O que você já mandou" note=${t.sent.length ? `${brl(t.total)} em ${t.sent.length === 1 ? "1 pagamento" : `${t.sent.length} pagamentos`} que o banco mostrou.` : "O banco ainda não mostrou nenhum pagamento."}>${t.sent.map((x) => html`<${Plain} key=${x.id} title=${long(x.day)} sub=${x.title === b.name ? null : x.title} value=${-x.amount} />`)}<//>
    <${Block} top="16"><button class="big plain" onClick=${() => openSheet("conta", id)}>Editar a conta</button><//></div></div><//>`;
}

export function OneCard({ id }) {
  const c = cardOf(id), e = S.engine;
  if (!c) return html`<${Page} title="Cartão" lead="Este cartão foi apagado." up="cartoes" />`;
  const inv = e.invoice(c), who = [["casa", "Casa"], ["eu", "Você"], ["parceiro", S.data.partner?.name ?? "Outra pessoa"]], used = c.cap > 0 && inv ? inv.total / c.cap : null;
  const bars = inv ? e.committed(c) : [], top = Math.max(...bars, 1);
  return html`<${Page} title=${c.name} up="cartoes">${inv ? html`<div class="grid"><div><section class="block" style=${{ marginTop: "16px" }}><p class="strong soft">Fatura aberta</p><${Hero} value=${inv.total} mid />
      <p class="soft" style=${{ marginTop: "8px" }}>Fecha dia ${short(inv.closes)} e vence dia ${short(inv.due)}. Compra feita depois do fechamento só pesa na próxima.</p>
      ${used !== null && html`<div style=${{ marginTop: "14px" }}><${Meter} value=${used} over=${used > 1} tall="8" /><p class="small muted" style=${{ marginTop: "8px" }}>${Math.round(used * 100)}% do teto combinado de ${brl0(c.cap)}</p></div>`}</section>
    <${Block} title="Já comprometido" note="A fatura aberta e as parcelas que ainda vêm."><div class="cols">${bars.map((v, i) => html`<div key=${i}><span>${brl0(v)}</span><i style=${{ height: `${Math.max(3, (v / top) * 96)}px` }}></i><span class="muted">${monthName(addMonths(`${inv.due.slice(0, 7)}-01`, i)).slice(0, 3)}</span></div>`)}</div><//></div>
    ${inv.purchases.length > 0 && html`<${Block} title="Quem gastou" note="Toda compra começa em Casa. Toque se foi só de um."><${Facts} list=${who.map(([k, n]) => [n, sum(inv.purchases.filter((t) => (t.spender ?? "casa") === k && counts(t)), (t) => -t.amount)])} />
      <div style=${{ marginTop: "14px" }}>${inv.purchases.map((t) => html`<div key=${t.id} style=${{ padding: "6px 0 14px", borderTop: "1px solid var(--line)" }}><button class="row" style=${{ border: 0 }} onClick=${() => openSheet("lancamento", t.id)}>
        <${Lines} title=${t.title} sub=${long(t.day) + (t.installments > 1 ? `, ${t.installment ?? 1} de ${t.installments}` : "")} /><span class="amount">${brl(-t.amount)}</span></button>
        <div class="chips fill">${who.map(([k, n]) => html`<${Chip} key=${k} on=${(t.spender ?? "casa") === k} onClick=${() => change(null, (d) => { d.transactions.find((x) => x.id === t.id).spender = k; })}>${n}<//>`)}</div></div>`)}</div><//>`}</div>`
    : html`<${Block} top="16"><${Tip}><p>Diga o dia em que a fatura fecha e vence pra eu montar a fatura aberta.</p><button class="big quiet" onClick=${() => openSheet("cartao", c.id)}>Completar o cartão</button><//><//>`}
    <${Block} top="24"><div class="narrow">${!c.accountId && html`<button class="big" onClick=${() => go(S.server.pluggy ? "bancos" : "conectar")}>Ligar este cartão</button>`}<button class="big plain" onClick=${() => openSheet("cartao", c.id)}>Editar o cartão</button></div><//><//>`;
}

export function Limits() {
  const e = S.engine;
  return html`<${Page} title="Limites" lead=${e.limitsActive ? `Valem agora, em ${e.current.name}, e nos próximos meses.` : `Valem a partir de ${long(e.next.start)}, quando ${e.next.name} começa.`}>
    <${Block} top="20"><div class="narrow"><${LimitsEditor} />${!e.limitsActive && e.limitsTotal > 0 && html`<button class="big quiet" style=${{ marginTop: "20px" }} onClick=${() => change("Limites valendo", (d) => { d.settings.limitsFrom = e.current.start; })}>Começar a valer hoje</button>`}</div><//><//>`;
}
