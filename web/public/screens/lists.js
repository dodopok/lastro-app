// Extrato e Contas.
import { addDays, brl, brl0, counts, full, isByHand, isFlexible, isOut, itemNumber, key, long, markPaid, sum, unmarkPaid, CATEGORIES } from "../kit.js";
import { S, catName, change, go, openSheet, partnerName, payables, swap } from "../state.js";
import { AddRow, Block, Chips, Icon, Lines, Segments, Tile, TxRow, html, useState } from "../ui.js";

const FIXED = ["casa", "familia", "dividas", "parcelas", "igreja", "saude", "fatura"];

export function Statement({ filter = "tudo", month }) {
  const e = S.engine, [search, setSearch] = useState(""), [shown, setShown] = useState(200);
  const cycle = e.cycles.find((c) => c.key === month) ?? e.current, to = (f, m) => swap(`extrato/${f}${m && m !== e.current.key ? `/${m}` : ""}`);
  const filters = [["tudo", "Tudo"], ["dia", "Dia a dia"], ["contas", "Contas"], ...(S.data.partner ? [["parceiro", partnerName()]] : []), ["entradas", "Entradas"]];
  if (!filters.some(([k]) => k === filter) && filter in CATEGORIES) filters.unshift([filter, catName(filter)]);
  const passes = (t) => filter === "tudo" || (filter === "dia" ? isFlexible(t.category) : filter === "contas" ? FIXED.includes(t.category) || !!t.billId
    : t.category === (filter === "entradas" ? "renda" : filter));
  const q = key(search), list = e.transactions(cycle).filter((t) => passes(t) && (!q || key(`${t.title} ${catName(t.category)} ${t.raw}`).includes(q)));
  const spent = (l) => sum(l.filter((t) => counts(t) && t.category !== "renda"), (t) => -t.amount), days = Map.groupBy(list.slice(0, shown), (t) => t.day);
  const name = (d) => (d === e.today ? "Hoje" : d === addDays(e.today, -1) ? "Ontem" : full(d));
  return html`<div class="page">
    <header class="top"><h1 class="t1" tabindex="-1">Extrato</h1><button class="round" aria-label="Anotar gasto em dinheiro" onClick=${() => openSheet("dinheiro")}><${Icon} name="mais" size="22" /></button></header>
    <div class="block stack" style=${{ marginTop: "14px" }}>
      <div class="two"><label class="search"><${Icon} name="busca" /><input type="search" aria-label="Buscar" placeholder="Buscar" value=${search} onInput=${(ev) => setSearch(ev.currentTarget.value)} /></label>
        <label class="field" style=${{ flex: "0 0 124px" }}><span class="sr">Mês</span><select value=${cycle.key} onChange=${(ev) => to(filter, ev.currentTarget.value)}>
          ${[...e.withData].reverse().map((c) => html`<option key=${c.key} value=${c.key}>${c.title}</option>`)}</select></label></div>
      <${Chips} kind="scroll" list=${filters} value=${filter} onPick=${(f) => to(f, cycle.key)} />
      <p class="small muted" aria-live="polite">${list.length === 1 ? "1 lançamento" : `${list.length} lançamentos`} em ${cycle.name}. Saíram ${brl(spent(list))}</p>
      ${filter === "entradas" && html`<${AddRow} title="Recebi e ainda não apareceu" onClick=${() => openSheet("recebi")} />`}
      <div>${[...days].map(([day, items]) => html`<section key=${day}><header class="day"><h2>${name(day)}</h2>${spent(items) > 0 && html`<span class="muted">${brl(spent(items))}</span>`}</header>
        ${items.map((t) => html`<${TxRow} key=${t.id} t=${t} />`)}</section>`)}</div>
      ${list.length > shown && html`<button class="big quiet" onClick=${() => setShown(shown + 200)}>Mostrar mais</button>`}
      ${!list.length && html`<p class="soft" style=${{ padding: "40px 0", textAlign: "center" }}>${S.data.transactions.length ? "Nada aqui neste mês. Tente outro nome ou volte pra Tudo." : "Quando o banco estiver ligado, seus gastos aparecem aqui."}</p>`}
    </div></div>`;
}

// MARK: Contas

const itemsNote = (b, c) => {
  const list = b.items.filter((x) => itemNumber(x, c.key));
  return list.length === 1 ? list[0].title : `${list.length} compras neste mês`;
};

function BillRow({ b, c, isNext }) {
  const e = S.engine, s = e.state(b, c), open = s.kind === "open", locked = s.kind === "paid" && !!s.day && !e.payments(b, c).every(isByHand), last = open && !b.note ? e.lastPaid(b) : null;
  const sub = s.kind === "skipped" ? "Pulada neste mês" : s.kind === "paid" ? s.day ? `Paga em ${long(s.day)}` : "Você marcou como paga"
    : b.items?.length ? itemsNote(b, c) : b.note ?? (last ? `Em ${last.cycle.name}: ${brl(last.amount)}` : "Ainda não apareceu no banco");
  const toggle = () => change(open ? `${b.name}: paga` : `${b.name} voltou pra lista`, (d) => {
    if (open) markPaid(d, b.id, c.key, { day: e.today }); else unmarkPaid(d, b.id, c.key, e.today);
  });
  return html`<div class="hoverable" style=${{ display: "flex", alignItems: "center", borderTop: "1px solid var(--line)" }}>
    <button class="row" style=${{ border: 0, flex: 1, minWidth: 0 }} onClick=${() => openSheet("conta", b.id)}><${Tile} icon=${b.cardId ? "fatura" : b.category} /><${Lines} title=${b.name} sub=${sub} />
      <span class=${`amount${open ? "" : " off"}`}>${brl(s.kind === "paid" ? s.amount : e.billAmount(b, c))}</span></button>
    ${!isNext && html`<button class="check" role="checkbox" aria-checked=${String(!open)} disabled=${locked} aria-label=${`${b.name}: paga`} onClick=${toggle}><i><${Icon} name="certo" size="16" /></i></button>`}</div>`;
}

/** Deixa claro que o grupo é de contas, e não o valor do salário. */
const payWith = (name) => (name.startsWith("Salário") ? `Pagar com o s${name.slice(1)}` : `Pagar com ${name}`);

export function Bills() {
  const e = S.engine, [pick, setPick] = useState(null), old = e.carried, isNext = pick ?? !(old || e.open(e.current).length), c = isNext ? e.next : e.current, { incomes } = S.data, bills = e.bills(c);
  const open = isNext ? bills.filter((b) => b.marks[c.key] !== "skipped") : e.open(c), done = isNext ? [] : bills.filter((b) => e.state(b, c).kind !== "open");
  const late = isNext || !old ? [] : old.bills, count = open.length + late.length, all = sum(open, (b) => e.billAmount(b, c)) + sum(late, (b) => e.billAmount(b, old.cycle));
  const group = (i, list) => {
    if (!list.length) return null;
    const total = sum(list, (b) => e.billAmount(b, c)), left = i ? e.incomeAmount(i, c) - total : 0, day = i && long(e.payday(i, c));
    const count = `${list.length === 1 ? "1 conta" : `${list.length} contas`}, ${brl(total)} no total.`;
    const note = !i ? `${count} Toque numa conta pra dizer qual salário paga.` : !isNext ? `${count} ${e.receivedFrom(i, c) > 0 ? "O dinheiro já caiu." : `O dinheiro cai em ${day}.`}`
      : `${count} Caem ${brl0(e.incomeAmount(i, c))} em ${day} e ${left < 0 ? `faltam ${brl0(-left)}` : `sobram ${brl0(left)}`}.`;
    return html`<section class="block" key=${i?.id ?? "sem"}><header><h2 class="t2">${i ? payWith(i.name) : "Sem salário escolhido"}</h2></header>
      <p class=${`small${isNext && left < 0 ? " red" : ""}`} style=${isNext && left < 0 ? { color: "var(--red)" } : null}>${note}</p>${list.map((b) => html`<${BillRow} key=${b.id} b=${b} c=${c} isNext=${isNext} />`)}</section>`;
  };
  return html`<div class="page"><header class="dark head"><div class="top" style=${{ padding: 0 }}><h1 class="t1" tabindex="-1">Contas</h1><button class="round" aria-label="Nova conta" onClick=${() => openSheet("conta")}><${Icon} name="mais" size="22" /></button></div>
      <p class="t2" style=${{ marginTop: "10px" }}>${count ? `${count === 1 ? "1 conta" : `${count} contas`}, ${brl0(all)}` : bills.length ? `Tudo pago em ${c.name}` : "Nenhuma conta ainda"}</p>
      <p class="soft" style=${{ margin: "4px 0 16px" }}>${isNext ? "Cada salário paga um grupo de contas. Pra trocar, toque na conta." : "Marque o que já pagou, e eu desconto do saldo. O banco confirma sozinho depois."}</p>
      <div class="narrow"><${Segments} options=${[e.current.title, e.next.title]} selected=${isNext ? 1 : 0} onPick=${(i) => setPick(i === 1)} /></div>
      ${!isNext && payables().now.length > 0 && html`<button class="big white narrow" style=${{ marginTop: "14px" }} onClick=${() => go("pagar")}><${Icon} name="copiar" />Pagar uma por uma</button>`}</header>
    <div class="grid">${late.length > 0 && html`<${Block} title=${`Ficou de ${old.cycle.name}`} note="O salário virou o mês antes de você pagar.">${late.map((b) => html`<${BillRow} key=${b.id} b=${b} c=${old.cycle} />`)}<//>`}${[...incomes].sort((a, b) => (e.payday(a, c) < e.payday(b, c) ? -1 : e.payday(a, c) > e.payday(b, c) ? 1 : 0)).map((i) => group(i, open.filter((b) => e.payer(b, c)?.id === i.id)))}${group(null, open.filter((b) => !e.payer(b, c)))}
    ${done.length > 0 && html`<${Block} title="Já resolvidas">${done.map((b) => html`<${BillRow} key=${b.id} b=${b} c=${c} />`)}<//>`}</div>
    <${Block} top="16"><${AddRow} title="Outra conta" onClick=${() => openSheet("conta")} /><//></div>`;
}
