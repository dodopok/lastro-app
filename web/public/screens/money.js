// Entradas, o par, cartões, dívidas e limites.
import { addMonths, brl, brl0, counts, isOut, label, labelKey, long, monthName, short, sum, answer, ymd } from "../kit.js";
import { S, allowance, cardOf, change, go, incomeOf, openSheet } from "../state.js";
import { AddRow, Block, Chip, Chips, Facts, Hero, Lines, Meter, NavRow, Page, Pair, SwitchRow, Tip, html } from "../ui.js";
import { IncomeList, LimitsEditor } from "./month.js";

const Plain = ({ title, sub, value, alert }) => html`<div class="row"><${Lines} title=${title} sub=${sub} alert=${alert} />${value != null && html`<span class="amount">${brl(value)}</span>`}</div>`;

export function Incomes() {
  const { next } = S.engine;
  return html`<${Page} title="Entradas" lead=${`O que está ligado conta no plano de ${next.name}.`}><div class="grid">
    <${Block} top="20"><${IncomeList} cycle=${next} /><//>
    <${Block} title="O que o banco mostrou" note="Últimos recebimentos de cada uma.">${S.data.incomes.map((i) => {
      const got = S.data.transactions.filter((t) => t.incomeId === i.id && !t.ignored).slice(0, 3).reverse().map((t) => brl0(t.amount));
      return html`<${Plain} key=${i.id} title=${i.name} sub=${got.join(", ") || "Ainda não apareceu"} />`;
    })}<//></div><//>`;
}

export function Partner() {
  const e = S.engine, c = e.current, p = S.data.partner;
  if (!p) return html`<${Page} title="Dividir com alguém" lead="Eu separo os Pix de vocês em mesada, fatura e casa."><${Block}><button class="big" onClick=${() => openSheet("parceiro")}>Começar</button><//><//>`;
  const pix = e.partnerPix(c), sent = pix.filter(isOut), out = sum(sent, (t) => -t.amount), back = sum(pix.filter((t) => !isOut(t)), (t) => t.amount), a = allowance();
  const blank = sum(sent.filter((t) => !t.label && !t.billId), (t) => -t.amount);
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
    ${sent.length > 0 && html`<${Block} title="Pix do mês">${[...sent].sort((x, y) => x.amount - y.amount).slice(0, 12).map((t) => html`<div key=${t.id} style=${{ padding: "14px 0", borderTop: "1px solid var(--line)" }}>
      <div class="pair" style=${{ border: 0, minHeight: "32px" }}><b>${brl(-t.amount)}</b><span class="small muted">${long(t.day)}</span></div><${Chips} list=${chips} value=${labelKey(t.label)} onPick=${(k) => pick(t, k)} /></div>`)}<//>`}</div><//>`;
}

function cardNote(c) {
  const inv = S.engine.invoice(c), b = S.data.bills.find((x) => x.cardId === c.id);
  if (inv?.purchases.length) return `Fatura aberta: ${brl0(inv.total)}, fecha dia ${ymd(inv.closes)[2]}`;
  return b ? `${brl0(b.amount)} previstos em ${S.engine.next.name}` : c.accountId ? "Sem compras nesta fatura" : "Ainda não está ligado";
}

function debtNote(b) {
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
    <${Block} title="Dívidas" note=${debts.length ? `${brl0(sum(debts, (b) => b.amount))} por mês.` : "Nenhuma conta marcada como dívida."}>${debts.map((b) => html`<button class="row" key=${b.id} onClick=${() => openSheet("conta", b.id)}><${Lines} title=${b.name} sub=${debtNote(b)} /><span class="amount">${brl(b.amount)}</span></button>`)}<//></div></div><//>`;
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
