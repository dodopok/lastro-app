// As folhas que abrem por cima: lançamento, conta, entrada, cartão, par, dinheiro, arquivo e confirmações.
import { CATEGORIES, CHOICES, FLEXIBLE, addStatement, brl, full, isOut, long, newId, recategorize, rule, stamp } from "../kit.js";
import { S, allowance, anchor, billOf, cardOf, catName, change, closeSheet, copy, incomeOf, partnerName, say } from "../state.js";
import { BigMoney, CategoryChips, Chip, Chips, DayPicker, Field, Icon, MoneyField, Problem, RulePicker, Sheet, Switch, SwitchRow, Tip, fieldText, html, money, pieces, useState } from "../ui.js";

const Label = ({ children }) => html`<p class="small strong soft" style=${{ marginBottom: "-6px" }}>${children}</p>`;
const Form = ({ onSave, disabled, children }) => html`<form class="stack wide" onSubmit=${(e) => { e.preventDefault(); if (!disabled) onSave(); }}>${children}<button class="big" disabled=${disabled}>Salvar</button></form>`;
/** Um rascunho em que cada campo muda sozinho. */
function useDraft(first) {
  const [v, set] = useState(first);
  return [v, (k) => (x) => set((o) => ({ ...o, [k]: x }))];
}
const put = (list, x) => {
  const i = list.findIndex((y) => y.id === x.id);
  if (i < 0) list.push(x); else list[i] = x;
};
/** O app em Swift não grava campo vazio como nulo. */
const tidy = (o) => Object.fromEntries(Object.entries(o).filter(([, v]) => v !== null && v !== undefined));

const FROM = { banco: "Lido no banco", aviso: "Chegou por aviso, espera o banco confirmar", manual: "Você anotou", arquivo: "Veio de um arquivo" };

function Transaction({ id }) {
  const t = S.data.transactions.find((x) => x.id === id), [similar, setSimilar] = useState(true);
  if (!t) return null;
  const n = S.data.transactions.filter((x) => x.title === t.title && x.id !== t.id && !x.edited && !x.billId).length, card = cardOf(t.cardId);
  const options = isOut(t) ? [...CHOICES, ...(S.data.partner ? ["parceiro"] : []), "proprias"] : ["renda", "proprias", ...FLEXIBLE];
  return html`<${Sheet} title=${t.title}>${(close) => html`<div><p class=${`t1 ${isOut(t) ? "" : "green"}`} style=${{ fontSize: "42px" }}>${isOut(t) ? "" : "+ "}${brl(Math.abs(t.amount))}</p>
      <p class="mono small">${t.raw}</p><p class="small muted">${full(t.day)}. ${FROM[t.source]}${card ? `, cartão ${card.name}` : ""}</p></div>
    ${t.refundPairId ? html`<${Tip}><p>Compra e estorno se cancelam, então nenhum dos dois conta.</p><//>` : html`<h3 class="t2" style=${{ fontSize: "17px" }}>Categoria</h3>
      ${n > 0 && html`<div class="pair" style=${{ border: 0 }}><span>${n === 1 ? "Mudar também o outro igual" : `Mudar também os outros ${n} iguais`}</span><${Switch} on=${similar} label="Mudar também os iguais" onChange=${setSimilar} /></div>`}
      <${CategoryChips} options=${options} value=${t.category} onPick=${(c) => c !== t.category && change(`${t.title}: ${catName(c)}`, (d) => recategorize(d, t.id, c, similar && n > 0))} />
      <${SwitchRow} title="Contar no mês" on=${!t.ignored} onChange=${(on) => change(on ? "Voltou pra conta" : "Fora da conta", (d) => { d.transactions.find((x) => x.id === t.id).ignored = !on; })} />`}
    <button class="big" onClick=${close}>Pronto</button>
    ${t.source === "manual" && html`<button class="big danger" onClick=${() => { change("Gasto apagado", (d) => { d.transactions = d.transactions.filter((x) => x.id !== t.id); }); close(); }}>Apagar</button>`}`}<//>`;
}

function BillForm({ id }) {
  const saved = billOf(id), e = S.engine, c = e.current;
  const [b, set] = useDraft(() => {
    const x = saved ?? { id: newId(), name: "", category: "casa", amount: 0, matchers: [], marks: {}, incomeId: anchor()?.id };
    return { ...x, value: fieldText(x.amount), left: fieldText(x.debtLeft), hint: x.matchers.join(", "), pix: x.pix ?? "" };
  });
  const s = saved && e.state(saved, c), amount = money(b.value);
  const status = !s ? "Entra no plano de todo mês." : s.kind === "paid" ? s.day ? `Paga em ${long(s.day)}: ${brl(s.amount)}` : `Você marcou como paga em ${c.name}` : `${s.kind === "skipped" ? "Pulada" : "Em aberto"} em ${c.name}`;
  return html`<${Sheet} title=${saved?.name ?? "Nova conta"} sub=${status}>${(close) => {
    const mark = (m, text) => { change(text, (d) => { d.bills.find((x) => x.id === id).marks[c.key] = m; }); close(); };
    return html`${s?.kind === "open" && html`<div class="stack"><div class="two">${saved.pix && html`<button class="big" onClick=${() => { copy(saved.pix, "Pix copiado"); close(); }}><${Icon} name="copiar" />Copiar Pix</button>`}
        <button class=${`big${saved.pix ? " quiet" : ""}`} onClick=${() => mark("paid", `${saved.name}: paga`)}>Já paguei</button></div><button class="big plain" onClick=${() => mark("skipped", `${saved.name} pulada em ${c.name}`)}>Pular em ${c.name}</button></div>`}
      <${Form} disabled=${!b.name.trim() || amount === null} onSave=${() => {
        const { value, left, hint, ...rest } = b, debt = b.category === "dividas" ? money(left) : null;
        change(`${b.name.trim()}: ${brl(amount)}`, (d) => put(d.bills, tidy({ ...rest, name: b.name.trim(), amount, debtLeft: debt || null, matchers: pieces(hint), pix: b.pix.trim() || null })));
        close();
      }}><${Field} label="Nome" placeholder="Internet, aluguel, escola" value=${b.name} onInput=${set("name")} /><${MoneyField} label="Valor em R$" value=${b.value} onInput=${set("value")} />
        ${S.data.incomes.length > 0 && html`<${Label}>Pagar com qual salário<//><${Chips} list=${S.data.incomes.map((i) => [i.id, i.name])} value=${b.incomeId} onPick=${(i) => set("incomeId")(i === b.incomeId ? null : i)} />`}
        <${Label}>Categoria<//><${CategoryChips} options=${b.category === "parceiro" ? [...CHOICES, "parceiro"] : CHOICES} value=${b.category} onPick=${set("category")} />
        ${b.category === "dividas" && html`<${MoneyField} label="Quanto falta no total, em R$" value=${b.left} onInput=${set("left")} />`}
        ${S.data.cards.length > 0 && html`<${Label}>É a fatura de um cartão?<//><${Chips} list=${[[null, "Não"], ...S.data.cards.map((k) => [k.id, k.name])]} value=${b.cardId ?? null} onPick=${set("cardId")} />`}
        <${Field} label="Como aparece no extrato" placeholder="Parte do nome, ex.: TELEFONICA" value=${b.hint} onInput=${set("hint")} /><${Field} label="Pix ou código pra pagar" placeholder="Opcional" value=${b.pix} onInput=${set("pix")} /><//>
      ${saved && html`<button class="big danger" onClick=${() => { change(`${saved.name} apagada`, (d) => {
        d.bills = d.bills.filter((x) => x.id !== id);
        if (d.partner?.allowanceBillId === id) delete d.partner.allowanceBillId;
      }); close(); }}>Apagar conta</button>`}`;
  }}<//>`;
}

function IncomeForm({ id }) {
  const saved = incomeOf(id), { next } = S.engine;
  const [i, set] = useDraft(() => {
    const x = saved ?? { id: newId(), name: "", amount: 0, rule: rule.businessDay(5), matchers: [], enabled: true, tolerance: 40, extras: {} }, extra = x.extras[next.key];
    return { ...x, value: fieldText(x.amount), hint: x.matchers.join(", "), extra: fieldText(extra?.amount), reason: extra?.reason ?? "" };
  });
  const amount = money(i.value);
  return html`<${Sheet} title=${saved?.name ?? "Nova entrada"}>${(close) => html`<${Form} disabled=${!i.name.trim() || amount === null} onSave=${() => {
      const { value, hint, extra, reason, ...rest } = i, more = money(extra), extras = { ...i.extras };
      if (more > 0) extras[next.key] = { amount: more, reason: reason.trim() || "extra" }; else delete extras[next.key];
      change(`${i.name.trim()}: ${brl(amount)}`, (d) => {
        put(d.incomes, tidy({ ...rest, name: i.name.trim(), amount, matchers: pieces(hint), extras }));
        d.settings.anchorIncomeId ??= i.id;
      });
      close();
    }}><${Field} label="Nome" placeholder="Salário, aluguel que recebo" value=${i.name} onInput=${set("name")} /><${MoneyField} label="Valor em R$" value=${i.value} onInput=${set("value")} />
      <${RulePicker} value=${i.rule} onChange=${set("rule")} /><${MoneyField} label=${`Vem algo a mais só em ${next.name}? Em R$`} value=${i.extra} onInput=${set("extra")} />
      ${money(i.extra) > 0 && html`<${Field} label="O que é" placeholder="13º, férias, bônus" value=${i.reason} onInput=${set("reason")} />`}
      <${Field} label="Como aparece no extrato" placeholder="Parte do nome de quem paga" value=${i.hint} onInput=${set("hint")} /><//>
    ${saved && html`<button class="big danger" onClick=${() => { change(`${saved.name} apagada`, (d) => {
      d.incomes = d.incomes.filter((x) => x.id !== id);
      for (const b of d.bills) if (b.incomeId === id) delete b.incomeId;
      if (d.settings.anchorIncomeId === id) { delete d.settings.anchorIncomeId; if (d.incomes[0]) d.settings.anchorIncomeId = d.incomes[0].id; }
    }); close(); }}>Apagar entrada</button>`}`}<//>`;
}

function CardForm({ id }) {
  const saved = cardOf(id);
  const [c, set] = useDraft(() => {
    const x = saved ?? { id: newId(), name: "", matchers: [] };
    return { ...x, knows: x.closingDay != null, closingDay: x.closingDay ?? 25, dueDay: x.dueDay ?? 5, limit: fieldText(x.cap), hint: x.matchers.join(", ") };
  });
  return html`<${Sheet} title=${saved?.name ?? "Novo cartão"}>${(close) => html`<${Form} disabled=${!c.name.trim()} onSave=${() => {
      const { knows, limit, hint, ...rest } = c;
      change(`${c.name.trim()} salvo`, (d) => put(d.cards, tidy({ ...rest, name: c.name.trim(), closingDay: knows ? c.closingDay : null, dueDay: knows ? c.dueDay : null, cap: money(limit) || null, matchers: pieces(hint) })));
      close();
    }}><${Field} label="Nome" placeholder="Nubank, Itaú, Atacadão" value=${c.name} onInput=${set("name")} />
      <div><${SwitchRow} title="Sei quando fecha e vence" on=${c.knows} onChange=${set("knows")} />${c.knows && html`<${DayPicker} label="Fecha dia" value=${c.closingDay} onChange=${set("closingDay")} /><${DayPicker} label="Vence dia" value=${c.dueDay} onChange=${set("dueDay")} />`}</div>
      <${MoneyField} label="Teto por fatura, em R$" placeholder="Opcional" value=${c.limit} onInput=${set("limit")} /><${Field} label="Como o pagamento aparece no extrato" placeholder="Ex.: NU PAGAMENTOS" value=${c.hint} onInput=${set("hint")} /><//>
    ${saved && html`<button class="big danger" onClick=${() => { change(`${saved.name} apagado`, (d) => {
      d.cards = d.cards.filter((x) => x.id !== id);
      for (const b of d.bills) if (b.cardId === id) delete b.cardId;
    }); close(); }}>Apagar cartão</button>`}`}<//>`;
}

function PartnerForm() {
  const p = S.data.partner, bill = allowance(), [v, set] = useDraft(() => ({ name: p?.name ?? "", hint: p?.matchers.join(", ") ?? "", value: "" }));
  return html`<${Sheet} title=${p ? partnerName() : "Dividir com alguém"} sub="Eu separo os Pix de vocês em mesada, fatura e casa.">${(close) => html`<${Form} disabled=${!v.name.trim()} onSave=${() => {
      const name = v.name.trim(), amount = money(v.value);
      change(`${name} salvo`, (d) => {
        d.partner = { discountOverflow: false, ...d.partner, name, matchers: pieces(v.hint) };
        if (bill || !amount) return;
        const b = tidy({ id: newId(), name: `Mesada: ${name}`, category: "parceiro", amount, matchers: [], marks: {}, incomeId: d.settings.anchorIncomeId });
        d.bills.push(b);
        d.partner.allowanceBillId = b.id;
      });
      close();
    }}><${Field} label="Nome" placeholder="Como você chama" value=${v.name} onInput=${set("name")} /><${Field} label="Nome completo no Pix" placeholder="Como aparece no extrato" value=${v.hint} onInput=${set("hint")} />
      ${!bill && html`<${MoneyField} label="Mesada por mês, em R$" placeholder="Opcional" value=${v.value} onInput=${set("value")} />`}<//>
    ${p && html`<button class="big danger" onClick=${() => { change("Separação desligada", (d) => { delete d.partner; }); close(); }}>Parar de dividir</button>`}`}<//>`;
}

function Cash() {
  const [amount, setAmount] = useState(0), [category, setCategory] = useState("restaurantes");
  return html`<${Sheet} title="Gasto em dinheiro" sub="Pix, débito e cartão chegam pelo banco.">${(close) => html`<${BigMoney} label="Quanto foi" value=${amount} onChange=${setAmount} /><${CategoryChips} options=${FLEXIBLE} value=${category} onPick=${setCategory} />
    <button class="big" disabled=${!amount} onClick=${() => {
      change(`${brl(amount)} em ${CATEGORIES[category]}`, (d) => {
        d.transactions.unshift({ id: newId(), day: S.engine.today, amount: -amount, title: CATEGORIES[category], raw: "Dinheiro", category, source: "manual", ignored: false, edited: true, createdAt: stamp() });
      });
      close();
    }}>Salvar</button>`}<//>`;
}

/** Um extrato ou uma fatura que a pessoa acabou de escolher. */
function Statement({ id: f }) {
  const [card, setCard] = useState(null);
  return html`<${Sheet} title=${f.entries.length === 1 ? "1 lançamento no arquivo" : `${f.entries.length} lançamentos no arquivo`} sub=${f.name}>${(close) => html`<${Label}>De onde é?<//>
    <div class="chips"><${Chip} on=${!card} onClick=${() => setCard(null)}>Minha conta<//>${S.data.cards.map((c) => html`<${Chip} key=${c.id} on=${card === c.id} onClick=${() => setCard(c.id)}>Cartão ${c.name}<//>`)}</div>
    <p class="soft small">O que já está aqui não entra de novo.</p><button class="big" onClick=${() => {
      let r;
      change(null, (d) => { r = addStatement(d, f.entries, { balance: f.balance, cardId: card }); });
      say(!r.added ? "Nada novo nesse arquivo" : r.added === 1 ? "1 lançamento novo" : `${r.added} lançamentos novos`);
      close();
    }}>Trazer</button>`}<//>`;
}

/** Pergunta antes do que não tem volta. `id` traz os textos e a ação, que pode pedir a senha. */
function Confirm({ id: c }) {
  const [password, setPassword] = useState(""), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  return html`<${Sheet} title=${c.title}>${(close) => html`<form class="stack wide" onSubmit=${async (e) => {
      e.preventDefault();
      setBusy(true);
      try {
        await c.run(password);
        closeSheet();
      } catch (x) {
        setProblem(x.message);
        setBusy(false);
      }
    }}><p class="soft">${c.text}</p>${c.password && html`<${Field} label="Sua senha" type="password" autocomplete="current-password" value=${password} onInput=${setPassword} />`}<${Problem} text=${problem} />
      <button class="big danger" style=${{ background: "var(--red-soft)", color: "var(--red-ink)", minHeight: "56px" }} disabled=${busy || c.password && !password}>${c.action}</button><button type="button" class="big plain" onClick=${close}>Cancelar</button></form>`}<//>`;
}

const KINDS = { lancamento: Transaction, conta: BillForm, entrada: IncomeForm, cartao: CardForm, parceiro: PartnerForm, dinheiro: Cash, arquivo: Statement, confirmar: Confirm };
export const Sheets = () => S.sheet && html`<${KINDS[S.sheet.kind]} key=${S.sheet.kind + (S.sheet.id?.id ?? S.sheet.id)} id=${S.sheet.id} />`;
