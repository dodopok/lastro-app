// Conferir: uma pergunta por vez, com a resposta mais provável já em destaque.
import { amountIn, answer, brl, brl0, CATEGORIES, full, isOut, label, long, questionKind } from "../kit.js";
import { S, allowance, billOf, catName, change, go, incomeOf, partnerName } from "../state.js";
import { CategoryChips, Icon, Switch, html, still, useEffect, useRef, useState } from "../ui.js";

const option = (title, detail, toast, more = {}) => ({ title, detail, toast, ...more });

/** O texto e as respostas de cada tipo de pergunta. */
function ask(t) {
  const d = S.data, v = Math.abs(t.amount), kind = questionKind(t);
  if (kind === "bill") {
    const b = billOf(t.question.bill.billId), name = b?.name ?? "essa conta", category = b?.category ?? "compras";
    return { title: `Isso é ${name}?`, detail: `O combinado é ${brl(b?.amount ?? 0)} e saíram ${brl(v)}.`, options: [
      option(`Sim, é ${name}`, "Marca a conta como paga", `${name}: pago`, { primary: true, billId: b?.id }),
      option("Não, é outra coisa", `Fica em ${CATEGORIES[category]}, separado da conta`, "Ficou separado", { category })] };
  }
  if (kind === "incomeChange") {
    const i = incomeOf(t.question.incomeChange.incomeId), name = i?.name ?? "essa entrada", usual = i ? amountIn(i, S.engine.next.key) : 0;
    return { title: `${name} mudou de valor?`, detail: `O combinado é ${brl(usual)} e caíram ${brl(v)}.`, once: true, options: [
      option("Sim, agora é esse valor", "Vale deste mês em diante", `${name}: ${brl(v)}`, { primary: true, incomeId: i?.id, change: "always" }),
      option("Só desta vez", "No mês que vem volta ao combinado", `${name}: diferente só neste mês`, { incomeId: i?.id, change: "once" }),
      option("É outro dinheiro", "Soma na renda, separado do salário", "Entrou como renda", { category: "renda" })] };
  }
  if (kind === "partnerPix") return partner(t, v);
  if (kind === "split") {
    const n = t.question.split.count;
    return { title: "Foi uma vaquinha?", detail: `Chegaram ${n} Pix de ${brl(v)} em ${long(t.day)}.`, shown: v * n, once: true, options: [
      option("Sim, só passou por mim", "Não conta como renda nem como gasto", "Fora da renda", { primary: true, category: "proprias" }),
      option("Não, é renda minha", "Soma na renda do mês", "Entrou como renda", { category: "renda" })] };
  }
  if (kind === "incoming") {
    return { title: "O que é esse dinheiro?", detail: "Não bate com nenhuma das suas entradas.", options: [
      option("É renda", "Soma na renda do mês", "Entrou como renda", { primary: true, category: "renda" }),
      option("Não é renda", "Empréstimo, devolução ou dinheiro seu", "Fora da renda", { category: "proprias" })] };
  }
  const near = d.bills.filter((b) => Math.abs(b.amount - v) * 100 <= b.amount * 10).slice(0, 2);
  return { title: "Foi com o quê?", detail: "Escolha uma categoria. Eu lembro dela da próxima vez.", categories: true,
    options: near.map((b) => option(`É a conta ${b.name}`, `O valor é parecido: ${brl(b.amount)}`, `${b.name}: pago`, { billId: b.id })) };
}

/** Pix para o par: o palpite é a conta de valor mais próximo. */
function partner(t, v) {
  const d = S.data, b = allowance(), ranked = [];
  if (b) ranked.push([option("Mesada", `Combinado: ${brl0(b.amount)}`, "Pix marcado como mesada", { label: label.mesada() }), Math.abs(b.amount - v)]);
  for (const c of d.cards) {
    const bill = d.bills.find((x) => x.cardId === c.id);
    ranked.push([option(`Fatura ${c.name}`, bill ? `Previsto: ${brl0(bill.amount)}. O gasto é cada compra` : "O gasto é cada compra", `Pix marcado como fatura ${c.name}`,
      { label: label.fatura(c.id) }), bill ? Math.abs(bill.amount - v) : Infinity]);
  }
  ranked.sort((x, y) => (x[1] === y[1] ? 0 : x[1] - y[1]));
  const options = ranked.map((r) => r[0]), sure = ranked.length > 0 && ranked[0][1] * 100 <= v * 12;
  options.splice(sure ? 1 : 0, 0, option("Gasto da casa", "Mercado, farmácia, o que for dos dois", "Pix marcado como casa", { label: label.casa() }));
  options[0].primary = true;
  return { title: `Esse Pix pra ${partnerName()} foi pra quê?`, detail: sure ? `O valor está perto de ${options[0].title.toLowerCase()}.` : "O valor não bate com a mesada nem com uma fatura.", options };
}

function BankCard({ t, shown, accept, skip }) {
  const [x, setX] = useState(0), from = useRef(null), node = useRef(null);
  const end = () => {
    const to = x;
    from.current = null;
    setX(0);
    if (to > 110) accept?.run(); else if (to < -110) skip?.();
  };
  return html`<div class="bank" ref=${node} style=${{ position: "relative", touchAction: "pan-y", transform: x ? `translateX(${x}px) rotate(${still() ? 0 : x / 28}deg)` : "none", transition: from.current === null ? "transform .3s var(--spring)" : "none" }}
    onPointerDown=${(e) => { if (e.pointerType !== "mouse") { from.current = e.clientX; node.current.setPointerCapture(e.pointerId); } }}
    onPointerMove=${(e) => { if (from.current !== null) setX(e.clientX - from.current); }} onPointerUp=${end} onPointerCancel=${() => { from.current = null; setX(0); }}>
    ${Math.abs(x) > 24 && (x > 0 ? accept : skip) && html`<span class="chip" aria-hidden="true" style=${{ position: "absolute", top: "12px", [x > 0 ? "left" : "right"]: "12px", background: x > 0 ? "var(--petrol)" : "var(--muted)", color: "#fff", display: "grid", placeItems: "center" }}>${x > 0 ? accept.title : "Ver depois"}</span>`}
    <span class="small strong muted">${t.source === "aviso" ? "Chegou por aviso" : "O banco mandou"}</span>
    <strong>${isOut(t) ? "" : "+ "}${brl(shown)}</strong><span class="mono small">${t.raw}</span><span class="small muted">${full(t.day)}</span></div>`;
}

const Finished = () => {
  const { next } = S.engine, done = S.data.plans[next.key]?.done;
  return html`<div class="col" style=${{ justifyContent: "center" }}><span class="seal"><${Icon} name="certo" size="34" /></span>
    <h1 class="t1 late" style=${{ marginTop: "24px", fontSize: "38px" }} tabindex="-1">Tudo bate com o banco</h1><p class="soft late" style=${{ margin: "12px 0 32px" }}>Agora dá pra planejar ${next.name} em cima do que você gasta de verdade.</p>
    <button class="big" onClick=${() => go("preparar")}>${done ? "Rever" : "Preparar"} ${next.name}</button><button class="big plain" onClick=${() => go("hoje")}>Voltar pra Hoje</button></div>`;
};

export function Review() {
  const all = S.engine.questions, [skipped, setSkipped] = useState([]), [remember, setRemember] = useState(true), [leaving, setLeaving] = useState(null);
  const total = useRef(all.length), title = useRef(null);
  const queue = [...all.filter((t) => !skipped.includes(t.id)), ...skipped.map((id) => all.find((t) => t.id === id)).filter(Boolean)], t = queue[0];
  useEffect(() => title.current?.focus({ preventScroll: true }), [t?.id]);
  // O que falta manda na conta, então desfazer devolve a pergunta para a fila.
  total.current = Math.max(total.current, all.length);
  const answered = total.current - all.length;

  const leave = (to, then) => {
    if (leaving) return;
    setLeaving(to);
    setTimeout(() => {
      setLeaving(null);
      then();
    }, still() ? 0 : 230);
  };
  const skip = () => leave("-60%", () => setSkipped((s) => [...s.filter((id) => id !== t.id), t.id]));
  const give = (o, once) => leave("60%", () => {
    setSkipped((s) => s.filter((id) => id !== t.id));
    change(o.toast, (d) => answer(d, t.id, { ...o, remember: remember && !once }));
  });
  const a = t && ask(t), first = a?.options.find((o) => o.primary);
  return html`<div class="cover">
    <div class="bar"><div class="col"><button class="round" aria-label="Fechar" onClick=${() => go("hoje")}><${Icon} name="fechar" /></button>
      <span class="bars" style=${{ "--now": "var(--orange)" }} aria-hidden="true">${Array.from({ length: Math.min(Math.max(total.current, 1), 24) }, (_, i) => {
        const at = (i / Math.min(Math.max(total.current, 1), 24)) * total.current;
        return html`<i key=${i} class=${!t || at < answered ? "done" : i === Math.floor((answered / total.current) * Math.min(total.current, 24)) ? "now" : ""}></i>`;
      })}</span>
      ${t && html`<span class="small strong muted">${Math.min(answered + 1, total.current)} de ${total.current}</span>`}</div></div>
    ${!t ? html`<${Finished} />` : html`<div class=${`col asking${leaving ? " gone" : ""}`} key=${t.id} style=${leaving ? { "--to": leaving } : null}>
      <${BankCard} t=${t} shown=${a.shown ?? Math.abs(t.amount)} accept=${first && { title: first.title, run: () => give(first, a.once) }} skip=${queue.length > 1 ? skip : null} />
      <h1 class="t1" style=${{ fontSize: "28px", marginTop: "26px" }} tabindex="-1" ref=${title}>${a.title}</h1><p class="soft" style=${{ margin: "8px 0 20px" }}>${a.detail}</p>
      <div class="stack" style=${{ paddingBottom: "40px" }}>
        ${!a.once && html`<div class="pair" style=${{ border: 0 }}><span>Fazer igual da próxima vez</span><${Switch} on=${remember} label="Fazer igual da próxima vez" onChange=${setRemember} /></div>`}
        ${a.categories && html`<${CategoryChips} onPick=${(c) => give({ category: c, toast: `Foi pra ${catName(c)}` })} />`}
        ${a.options.map((o) => html`<button key=${o.title} class=${`option${o.primary ? " first" : ""}`} onClick=${() => give(o, a.once)}><b>${o.title}</b><small>${o.detail}</small></button>`)}
        ${queue.length > 1 && html`<button class="big plain" onClick=${skip}>Ver depois</button>`}
      </div></div>`}
  </div>`;
}
