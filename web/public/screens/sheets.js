// As folhas que abrem por cima: lançamento, conta, entrada, cartão, par, dinheiro, arquivo e confirmações.
import { CATEGORIES, CHOICES, FLEXIBLE, addDays, addStatement, amountIn, brl, cap, claim, full, isActive, isByHand, isOut, itemsDue, keyName, long, newId, noted, parseItems, recategorize, receive, rule, shiftKey, stamp, toPay } from "../kit.js";
import { readPix, toCopy } from "../pix.js";
import { PixForm } from "./pay.js";
import { S, allowance, anchor, billOf, cardOf, catName, change, closeSheet, copy, go, incomeOf, openSheet, partnerName, say } from "../state.js";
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
      <p class="mono small">${t.raw}</p><p class="small muted">${full(t.day)}. ${isByHand(t) ? "Você anotou, espera o banco confirmar" : FROM[t.source]}${card ? `, cartão ${card.name}` : ""}</p></div>
    ${t.refundPairId ? html`<${Tip}><p>Compra e estorno se cancelam, então nenhum dos dois conta.</p><//>` : html`<h3 class="t2" style=${{ fontSize: "17px" }}>Categoria</h3>
      ${n > 0 && html`<div class="pair" style=${{ border: 0 }}><span>${n === 1 ? "Mudar também o outro igual" : `Mudar também os outros ${n} iguais`}</span><${Switch} on=${similar} label="Mudar também os iguais" onChange=${setSimilar} /></div>`}
      <${CategoryChips} options=${options} value=${t.category} onPick=${(c) => c !== t.category && change(`${t.title}: ${catName(c)}`, (d) => recategorize(d, t.id, c, similar && n > 0))} />
      <${SwitchRow} title="Contar no mês" on=${!t.ignored} onChange=${(on) => change(on ? "Voltou pra conta" : "Fora da conta", (d) => { d.transactions.find((x) => x.id === t.id).ignored = !on; })} />`}
    <button class="big" onClick=${close}>Pronto</button>
    ${(t.source === "manual" || isByHand(t)) && html`<button class="big danger" onClick=${() => { change(isOut(t) ? "Gasto apagado" : "Recebimento apagado", (d) => { d.transactions = d.transactions.filter((x) => x.id !== t.id); }); close(); }}>Apagar</button>`}`}<//>`;
}

function BillForm({ id }) {
  const saved = billOf(id), e = S.engine, c = saved ? e.pending(saved) : e.current;
  const [b, set] = useDraft(() => {
    const x = saved ?? { id: newId(), name: "", category: "casa", amount: 0, matchers: [], marks: {}, incomeId: anchor()?.id };
    return { ...x, value: fieldText(x.amount), left: fieldText(x.debtLeft), hint: x.matchers.join(", "), pix: x.pix ?? "" };
  });
  const s = saved && e.state(saved, c), amount = money(b.value);
  const status = !s ? "Entra no plano de todo mês." : s.kind === "paid" ? s.day ? `Paga em ${long(s.day)}: ${brl(s.amount)}` : `Você marcou como paga em ${c.name}` : `${s.kind === "skipped" ? "Pulada" : "Em aberto"} em ${c.name}`;
  return html`<${Sheet} title=${saved?.name ?? "Nova conta"} sub=${status}>${(close) => {
    const mark = (m, text) => { change(text, (d) => { d.bills.find((x) => x.id === id).marks[c.key] = m; }); close(); };
    return html`${s?.kind === "open" && html`<div class="stack"><div class="two">${saved.pix && html`<button class="big" onClick=${() => {
          const code = toCopy(saved.pix, { name: saved.name, amount: e.billAmount(saved, c) });
          copy(code?.text ?? saved.pix, code?.withAmount ? `Pix de ${brl(e.billAmount(saved, c))} copiado` : "Pix copiado");
          close();
        }}><${Icon} name="copiar" />Copiar Pix</button>`}
        <button class=${`big${saved.pix ? " quiet" : ""}`} onClick=${() => mark("paid", `${saved.name}: paga`)}>Já paguei</button></div><button class="big plain" onClick=${() => mark("skipped", `${saved.name} pulada em ${c.name}`)}>Pular em ${c.name}</button></div>`}
      <${Form} disabled=${!b.name.trim() || amount === null} onSave=${() => {
        const { value, left, hint, ...rest } = b, debt = b.category === "dividas" ? money(left) : null;
        change(`${b.name.trim()}: ${brl(amount)}`, (d) => put(d.bills, tidy({ ...rest, name: b.name.trim(), amount, debtLeft: debt || null, matchers: pieces(hint), pix: readPix(b.pix)?.save ?? (b.pix.trim() || null) })));
        close();
      }}><${Field} label="Nome" placeholder="Internet, aluguel, escola" value=${b.name} onInput=${set("name")} />${b.items?.length ? html`<p class="small soft">${`O valor vem das compras: ${brl(itemsDue(b, S.engine.next.key))} em ${S.engine.next.name}.`}</p>` : html`<${MoneyField} label="Valor em R$" value=${b.value} onInput=${set("value")} />`}
        ${S.data.incomes.length > 0 && html`<${Label}>Pagar com qual salário<//><${Chips} list=${S.data.incomes.filter((i) => i.id === b.incomeId || isActive(i, e.next.key)).map((i) => [i.id, i.name])} value=${b.incomeId} onPick=${(i) => set("incomeId")(i === b.incomeId ? null : i)} />`}
        <${Label}>Categoria<//><${CategoryChips} options=${b.category === "parceiro" ? [...CHOICES, "parceiro"] : CHOICES} value=${b.category} onPick=${set("category")} />
        ${b.dueDay ? html`<${DayPicker} label="Vence dia" value=${b.dueDay} onChange=${set("dueDay")} /><button type="button" class="big plain" onClick=${() => set("dueDay")(null)}>Sem dia certo</button>`
          : html`<button type="button" class="big quiet" onClick=${() => set("dueDay")(10)}>Avisar antes de vencer</button>`}
        ${b.category === "dividas" && !b.items?.length && html`<${MoneyField} label="Quanto falta no total, em R$" value=${b.left} onInput=${set("left")} />`}
        ${S.data.cards.length > 0 && html`<${Label}>É a fatura de um cartão?<//><${Chips} list=${[[null, "Não"], ...S.data.cards.map((k) => [k.id, k.name])]} value=${b.cardId ?? null} onPick=${set("cardId")} />`}
        <${Field} label="Como aparece no extrato" placeholder="Parte do nome, ex.: TELEFONICA" value=${b.hint} onInput=${set("hint")} /><${Field} label="Pix ou código pra pagar" placeholder="Opcional" value=${b.pix} onInput=${set("pix")} /><//>
      ${saved?.category === "dividas" && !saved.cardId && html`<button class="big quiet" onClick=${() => { close(); go(`divida/${id}`); }}>Ver compras e parcelas</button>`}
      ${saved && html`<button class="big danger" onClick=${() => { change(`${saved.name} apagada`, (d) => {
        d.bills = d.bills.filter((x) => x.id !== id);
        if (d.partner?.allowanceBillId === id) delete d.partner.allowanceBillId;
      }); close(); }}>Apagar conta</button>`}`;
  }}<//>`;
}

/** Os meses que dá para escolher: o atual e os próximos. */
const months = (from, n) => Array.from({ length: n }, (_, i) => shiftKey(from, i));
const monthLabel = (k) => `${cap(keyName(k))}${k.slice(0, 4) === S.engine.current.key.slice(0, 4) ? "" : ` de ${k.slice(0, 4)}`}`;
const MonthField = ({ label, value, list, name = monthLabel, onPick }) => html`<label class="field">${label}<select value=${value} onChange=${(e) => onPick(e.currentTarget.value)}>${list.map((k) => html`<option key=${k} value=${k}>${name(k)}</option>`)}</select></label>`;

function IncomeForm({ id: from }) {
  const id = typeof from === "string" ? from : null, saved = incomeOf(id), e = S.engine, { current, next } = e;
  const [i, set] = useDraft(() => {
    const x = saved ?? { id: newId(), name: "", amount: 0, rule: rule.businessDay(5), matchers: [], enabled: true, tolerance: 40, extras: {}, ...from }, extra = x.extras[next.key];
    return { ...x, value: fieldText(amountIn(x, next.key)), hint: x.matchers.join(", "), extra: fieldText(extra?.amount), reason: extra?.reason ?? "", since: next.key };
  });
  const [leaving, setLeaving] = useState(null), amount = i.variable ? money(i.value) ?? 0 : money(i.value), changed = saved && !i.variable && amount !== null && amount !== amountIn(saved, next.key);
  /** O salário do fim do mês abre o mês seguinte, então a data diz mais que o nome. */
  const payLabel = (k) => {
    const c = e.cycles.find((x) => x.key === k);
    if (!c) return monthLabel(k);
    const day = long(e.payday(i, c));
    return `${cap(day)}${day.endsWith(keyName(k)) ? "" : `, no plano de ${keyName(k)}`}`;
  };
  const old = saved && Object.entries(saved.changes ?? {}).sort().map(([k, v]) => `${brl(v)} desde ${monthLabel(k).toLowerCase()}`), gone = saved?.until, before = !saved && i.replaces ? incomeOf(i.replaces) : null;
  const sub = before ? `Entra no lugar de ${before.name}. As contas que ${before.name} pagava passam pra cá.` : gone ? `Conta até ${monthLabel(gone).toLowerCase()}.` : saved?.from > current.key ? `Começa em ${monthLabel(saved.from).toLowerCase()}.` : null;
  return html`<${Sheet} title=${saved?.name ?? "Nova entrada"} sub=${sub}>${(close) => html`<${Form} disabled=${!i.name.trim() || amount === null} onSave=${() => {
      const { value, hint, extra, reason, since, ...rest } = i, more = i.variable ? 0 : money(extra), extras = { ...i.extras }, matchers = pieces(hint);
      if (more > 0) extras[next.key] = { amount: more, reason: reason.trim() || "extra" }; else delete extras[next.key];
      const x = tidy({ ...rest, name: i.name.trim(), matchers, extras, variable: i.variable || null });
      if (!saved || i.variable) x.amount = amount;
      else if (changed && since === "sempre") { x.amount = amount; delete x.changes; } else if (changed) x.changes = { ...Object.fromEntries(Object.entries(saved.changes ?? {}).filter(([k]) => k < since)), [since]: amount };
      const news = !saved || matchers.join() !== saved.matchers.join() || !!saved.variable !== !!i.variable;
      change(changed && since !== "sempre" ? `${x.name}: ${brl(amount)} a partir de ${keyName(since)}` : i.variable ? `${x.name} salva` : `${x.name}: ${brl(amount)}`, (d) => {
        put(d.incomes, x);
        if (news) claim(d, d.incomes.find((y) => y.id === x.id));
        d.settings.anchorIncomeId ??= i.id;
      });
      close();
    }}><${Field} label="Nome" placeholder="Salário, assinaturas do meu app" value=${i.name} onInput=${set("name")} />
      <${SwitchRow} title="O valor varia" sub="Só entra no plano depois que cair" on=${i.variable} onChange=${(on) => set("variable")(on)} />
      ${!i.variable && html`<${MoneyField} label="Valor em R$" value=${i.value} onInput=${set("value")} />`}
      ${changed && html`<div class="stack" style=${{ gap: "10px" }}><${Label}>${`Era ${brl(amountIn(saved, next.key))}. O novo valor vale a partir de:`}<//><${Chips} list=${[...months(current.key, 4).map((k) => [k, payLabel(k)]), ["sempre", "Sempre foi esse"]]} value=${i.since} onPick=${set("since")} /></div>`}
      ${!i.variable && old?.length > 0 && html`<p class="small muted">${`Começou em ${brl(saved.amount)}. Depois: ${old.join(", ")}.`}</p>`}
      ${!saved && i.from && html`<${MonthField} label="Começa a contar em" value=${i.from} list=${months(current.key, 13)} onPick=${set("from")} />`}
      <${RulePicker} value=${i.rule} onChange=${set("rule")} />
      ${!i.variable && html`<${MoneyField} label=${`Vem algo a mais só em ${next.name}? Em R$`} value=${i.extra} onInput=${set("extra")} />`}
      ${!i.variable && money(i.extra) > 0 && html`<${Field} label="O que é" placeholder="13º, férias, bônus" value=${i.reason} onInput=${set("reason")} />`}
      <${Field} label="Como aparece no extrato" placeholder="Parte do nome de quem paga" value=${i.hint} onInput=${set("hint")} /><//>
    ${saved && !i.variable && !gone && leaving === null && html`<button class="big quiet" onClick=${() => setLeaving(current.key)}>Saí deste emprego</button>`}
    ${leaving !== null && html`<div class="stack"><${MonthField} label="Último pagamento que você recebe de lá" value=${leaving} list=${months(current.key, 7)} name=${payLabel} onPick=${setLeaving} />
      <p class="small soft">${`Até lá nada muda. De ${keyName(shiftKey(leaving, 1))} em diante ${saved.name} sai do plano, e o que já caiu continua no histórico.`}</p>
      <button class="big" onClick=${() => {
        change(`${saved.name} conta até ${keyName(leaving)}`, (d) => { d.incomes.find((x) => x.id === id).until = leaving; });
        openSheet("entrada", { replaces: id, from: shiftKey(leaving, 1), rule: saved.rule });
      }}>Salvar e pôr o novo emprego</button>
      <button class="big quiet" onClick=${() => { change(`${saved.name} conta até ${keyName(leaving)}`, (d) => { d.incomes.find((x) => x.id === id).until = leaving; }); close(); }}>Salvar, ainda não tenho outro</button></div>`}
    ${gone && html`${!S.data.incomes.some((x) => x.replaces === id) && html`<button class="big quiet" onClick=${() => openSheet("entrada", { replaces: id, from: shiftKey(gone, 1), rule: saved.rule })}>Pôr quem entrou no lugar</button>`}
      <button class="big quiet" onClick=${() => { change(`${saved.name} voltou`, (d) => { delete d.incomes.find((x) => x.id === id).until; }); close(); }}>Voltar a contar</button>`}
    ${saved && html`<button class="big danger" onClick=${() => { change(`${saved.name} apagada`, (d) => {
      d.incomes = d.incomes.filter((x) => x.id !== id);
      for (const x of d.incomes) if (x.replaces === id) delete x.replaces;
      for (const b of d.bills) if (b.incomeId === id) delete b.incomeId;
      for (const t of d.transactions) if (t.incomeId === id) delete t.incomeId;
      if (d.settings.anchorIncomeId === id) { delete d.settings.anchorIncomeId; if (d.incomes[0]) d.settings.anchorIncomeId = d.incomes[0].id; }
    }); close(); }}>Apagar entrada</button>`}`}<//>`;
}

// MARK: Compras de uma dívida em parcelas

/** Troca a lista de compras e guarda na conta o valor do mês que vem. */
const saveItems = (d, id, edit) => {
  const b = d.bills.find((x) => x.id === id), { from } = S.engine.tab(b);
  b.items = edit(b.items ?? []);
  if (!b.items.length) { delete b.items; delete b.itemsFrom; return; }
  b.itemsFrom ??= from;
  delete b.debtLeft;
  b.amount = itemsDue(b, from) || b.amount;
};

function ItemForm({ id: { bill, item } }) {
  const b = billOf(bill), saved = b?.items?.find((x) => x.id === item), { from } = S.engine.tab(b);
  const [x, set] = useDraft(() => {
    const y = saved ?? { id: newId(), title: "", count: 1, first: from };
    return { ...y, value: fieldText(y.amount), monthly: !y.count, count: String(y.count ?? 1), now: String(Math.max(1, itemsMonth(y, from))) };
  });
  const amount = money(x.value), count = Number(x.count), now = Number(x.now), good = x.title.trim() && amount > 0 && (x.monthly || (count >= 1 && count <= 99 && now >= 1 && now <= count + 1));
  const ended = !x.monthly && now === count + 1;
  return html`<${Sheet} title=${saved?.title ?? "Nova compra"} sub=${b.name}>${(close) => html`<${Form} disabled=${!good} onSave=${() => {
      const y = tidy({ id: x.id, title: x.title.trim(), amount, count: x.monthly ? null : count, first: x.monthly ? x.first : shiftKey(from, 1 - now), note: x.note });
      change(`${y.title}: ${brl(amount)}`, (d) => saveItems(d, bill, (list) => (saved ? list.map((z) => (z.id === y.id ? y : z)) : [...list, y])));
      close();
    }}><${Field} label="O que foi" placeholder="Geladeira, passagem, assinatura" value=${x.title} onInput=${set("title")} /><${MoneyField} label="Valor de cada parcela, em R$" value=${x.value} onInput=${set("value")} />
      <${SwitchRow} title="Vem todo mês" sub="Assinatura, sem data pra acabar" on=${x.monthly} onChange=${set("monthly")} />
      ${!x.monthly && html`<div class="two"><${Field} label="Em quantas vezes" inputmode="numeric" value=${x.count} onInput=${set("count")} /><${Field} label=${`Parcela de ${keyName(from)}`} inputmode="numeric" value=${x.now} onInput=${set("now")} /></div>
        ${good && html`<p class="small soft">${ended ? "Já está paga." : `${now - 1 === 0 ? "Nenhuma paga ainda" : now === 2 ? "1 já paga" : `${now - 1} já pagas`}. ${count - now + 1 === 1 ? "Falta 1" : `Faltam ${count - now + 1}`}, ${brl((count - now + 1) * amount)}.`}</p>`}`}<//>
    ${saved && html`<button class="big danger" onClick=${() => { change(`${saved.title} apagada`, (d) => saveItems(d, bill, (list) => list.filter((z) => z.id !== item))); close(); }}>Apagar compra</button>`}`}<//>`;
}
const itemsMonth = (x, month) => (Number(month.slice(0, 4)) - Number(x.first.slice(0, 4))) * 12 + Number(month.slice(5, 7)) - Number(x.first.slice(5, 7)) + 1;

function PasteItems({ id }) {
  const b = billOf(id), { from } = S.engine.tab(b), [text, setText] = useState(""), found = parseItems(text, from);
  return html`<${Sheet} title="Colar a lista" sub=${`Uma compra por linha. A parcela escrita é a de ${keyName(from)}.`}>${(close) => html`<${Field} area label="Compras" rows="7" placeholder=${"Geladeira 3/10 249,90\nPassagem 1/4 180,00\nStreaming todo mês 21,90"} value=${text} onInput=${setText} />
    ${found.length > 0 && html`<div>${found.map((x, n) => html`<div class="pair" key=${n}><span>${x.title}<small class="muted">${` ${x.count ? `${itemsMonth(x, from)} de ${x.count}` : "todo mês"}`}</small></span><b>${brl(x.amount)}</b></div>`)}</div>`}
    <button class="big" disabled=${!found.length} onClick=${() => { change(found.length === 1 ? "1 compra anotada" : `${found.length} compras anotadas`, (d) => saveItems(d, id, (list) => [...list, ...found])); close(); }}>${found.length ? `Anotar ${found.length === 1 ? "1 compra" : `${found.length} compras`}` : "Anotar"}</button>`}<//>`;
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

/** Dinheiro que já caiu na conta e o Meu Pluggy ainda não mostrou. */
function Received() {
  const e = S.engine, dues = new Map(S.data.incomes.filter((i) => i.enabled && (isActive(i, e.current.key) || isActive(i, e.next.key))).map((i) => [i.id, e.due(i)]));
  // Primeiro o que tem valor certo e cai mais perto de hoje.
  const list = S.data.incomes.filter((i) => dues.has(i.id))
    .sort((a, b) => !!a.variable - !!b.variable || dues.get(a.id).gap - dues.get(b.id).gap || dues.get(b.id).amount - dues.get(a.id).amount);
  const [id, setId] = useState(list[0]?.id ?? null), [amount, setAmount] = useState(list[0] ? dues.get(list[0].id).amount : 0), [name, setName] = useState(""), [day, setDay] = useState(e.today);
  const income = incomeOf(id), found = amount > 0 && noted(S.data, { incomeId: id, amount, day });
  return html`<${Sheet} title="Recebi" sub="Anote o que já caiu na conta. Quando o banco mostrar, eu junto os dois.">${(close) => html`<${Label}>De onde veio<//>
    <${Chips} kind="scroll" list=${[...list.map((i) => [i.id, i.name]), [null, "Outro"]]} value=${id} onPick=${(k) => { setId(k); setAmount(k ? dues.get(k).amount : 0); }} />
    ${!income && html`<${Field} label="O que é" placeholder="Venda, serviço, reembolso" value=${name} onInput=${setName} />`}
    <${BigMoney} label="Quanto caiu" value=${amount} onChange=${setAmount} />
    <p class="small soft">${income ? "Se souber o valor exato, melhor. Se não, o banco corrige depois." : "Ponha o valor exato, com centavos. É por ele que eu reconheço quando o banco mostrar."}</p>
    <${Chips} list=${[[e.today, "Hoje"], [addDays(e.today, -1), "Ontem"]]} value=${day} onPick=${setDay} />
    ${found && html`<${Tip}><p>${`${found.same ? "Já está anotado" : "Já tem um recebimento perto deste dia"}: ${found.t.title}, ${brl(found.t.amount)} em ${long(found.t.day)}.${found.same ? "" : " Só anote se for outro depósito."}`}</p><//>`}
    <button class="big" disabled=${!amount || found?.same} onClick=${() => {
      change(`${income?.name ?? (name.trim() || "Recebimento")}: ${brl(amount)}`, (d) => { receive(d, { amount, incomeId: id, name: name.trim(), day }); });
      // Salário na conta: a hora de pagar é agora, antes de gastar.
      if (income && toPay(S.engine).now.length) go("pagar");
      close();
    }}>${found && !found.same ? "Anotar mais um" : "Anotar"}</button>`}<//>`;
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
    }}>${c.list && html`<ul class="soft" style=${{ margin: 0, paddingLeft: "20px", display: "grid", gap: "8px" }}>${c.list.map((x) => html`<li key=${x}>${x}</li>`)}</ul>`}<p class="soft">${c.text}</p>${c.password && html`<${Field} label="Sua senha" type="password" autocomplete="current-password" value=${password} onInput=${setPassword} />`}<${Problem} text=${problem} />
      <button class=${`big${c.calm ? "" : " danger"}`} style=${c.calm ? null : { background: "var(--red-soft)", color: "var(--red-ink)", minHeight: "56px" }} disabled=${busy || c.password && !password}>${c.action}</button><button type="button" class="big plain" onClick=${close}>Cancelar</button></form>`}<//>`;
}

const KINDS = { lancamento: Transaction, conta: BillForm, entrada: IncomeForm, compra: ItemForm, colar: PasteItems, cartao: CardForm, parceiro: PartnerForm, dinheiro: Cash, recebi: Received, pix: PixForm, arquivo: Statement, confirmar: Confirm };
const sheetKey = ({ kind, id }) => (id && typeof id === "object" ? `${kind}:${id.id ?? id.item ?? `novo ${id.replaces ?? id.name ?? id.bill}`}` : `${kind}:${id}`);
export const Sheets = () => S.sheet && html`<${KINDS[S.sheet.kind]} key=${sheetKey(S.sheet)} id=${S.sheet.id} />`;
