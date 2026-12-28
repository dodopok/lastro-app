// Assinaturas: o calendário de parede, a lista do mês e de onde cada uma vem.
import { dayText } from "../assinaturas.js";
import { brl, brl0, digits, long, short } from "../kit.js";
import { S, api, bookChange, go, openSheet, say, subs } from "../state.js";
import { Block, Field, Icon, MoneyField, NavRow, Page, Problem, Sheet, html, money, still, useEffect, useRef, useState } from "../ui.js";

export const Mark = ({ s, size = 42, dim }) => html`<span class="mark" aria-hidden="true" style=${{ width: `${size}px`, height: `${size}px`, borderRadius: `${Math.round(size * 0.29)}px`, fontSize: `${Math.round(size * 0.45)}px`, background: s.color, color: s.ink, opacity: dim ? 0.45 : 1 }}>${s.letter}</span>`;
const value = (s, amount) => (amount === null ? s.original ?? "" : `${s.about ? "≈ " : ""}${brl(amount)}`);

/** O total com os números que rolam, como no hodômetro. */
function Odometer({ value: v }) {
  const text = digits(v).split("").reverse();
  return html`<div class="odo" role="img" aria-label=${brl(v)}><span class="cur">R$</span><span class="digits">${text.map((c, i) => html`<span key=${i} class=${i < 3 ? "cent" : ""}>${/\d/.test(c)
    ? html`<span class="dig" style=${{ transform: `translateY(${-60 * Number(c)}px)` }}>${"0123456789".split("").map((n) => html`<span key=${n}>${n}</span>`)}</span>` : c}</span>`)}</span></div>`;
}

function Cell({ day, list, by, today, landing, order, onPick }) {
  const n = Number(day.slice(8)), here = day === today;
  if (!list.length) return html`<div class="cell"><span class=${`num${here ? " now" : ""}`}>${n}</span></div>`;
  const first = by.get(list[0].sub), fail = list.some((x) => x.state === "recusada"), done = !fail && list.every((x) => x.state === "cobrada");
  const label = `Dia ${n}: ${list.map((x) => `${by.get(x.sub).name}, ${x.state}`).join("; ")}`;
  const fall = landing && { "--dx": `${((order * 97) % 300) - 150}px`, "--dy": `${-160 - ((order * 53) % 160)}px`, "--r": `${((order * 67) % 90) - 45}deg`, animationDelay: `${0.15 + order * 0.11}s` };
  return html`<div class="cell"><button class=${landing ? "land" : ""} style=${fall || null} aria-label=${label} onClick=${() => onPick(list)}>
    ${list.length > 1 && html`<i class="behind" style=${{ background: by.get(list[1].sub).color, opacity: done ? 0.45 : 1 }}></i>`}<i class="paper"></i><${Mark} s=${list.length > 2 ? { ...first, letter: list.length } : first} size="36" dim=${done} />
    <span class=${`badge${fail ? " fail" : here ? " now" : ""}`}>${done && html`<svg width="9" height="9" viewBox="0 0 12 12"><path d="M2 6.5l3 3 5-7" /></svg>`}${fail && html`<svg width="8" height="8" viewBox="0 0 12 12"><path d="M2 2l8 8M10 2l-8 8" /></svg>`}${n}</span></button></div>`;
}

function Leaf({ m, by, today, look = "", hidden, landing, now, nav, onPick }) {
  let order = 0;
  const days = Array.from({ length: m.days }, (_, i) => `${m.key}-${String(i + 1).padStart(2, "0")}`);
  return html`<div class=${`leaf ${look}`} aria-hidden=${hidden ? "true" : null} inert=${!!hidden}>
    <div class="leaftop"><h2>${m.title}</h2>${!now && html`<button class="today-pill" onClick=${nav.today}><span>Hoje</span></button>`}
      <button class="turner" aria-label="Mês anterior" disabled=${!nav.prev} onClick=${nav.prev}><${Icon} name="volta2" /></button><button class="turner" aria-label="Próximo mês" disabled=${!nav.next} onClick=${nav.next}><${Icon} name="seta" /></button></div>
    <div class="wd" aria-hidden="true">${"DSTQQSS".split("").map((x, i) => html`<span key=${i}>${x}</span>`)}</div>
    <div class="cells">${Array.from({ length: m.first }, (_, i) => html`<div key=${`v${i}`} class="cell"></div>`)}${days.map((d) => {
      const list = m.items.filter((x) => x.day === d);
      if (list.length) order += 1;
      return html`<${Cell} key=${d} day=${d} list=${list} by=${by} today=${today} landing=${landing} order=${order} onPick=${onPick} />`;
    })}</div></div>`;
}

/** Folhas presas numa espiral. Virar o mês enrola a folha pra cima. */
function Wall({ r, at, onTurn }) {
  const [from, setFrom] = useState(null), [landing, setLanding] = useState(true), timer = useRef(null), by = new Map(r.list.map((s) => [s.id, s])), { today } = S.engine;
  useEffect(() => {
    const t = setTimeout(() => setLanding(false), 2600);
    return () => { clearTimeout(t); clearTimeout(timer.current); };
  }, []);
  const turn = (to) => {
    if (from !== null || to === at || !r.months[to]) return;
    setLanding(false);
    if (!still()) {
      setFrom(at);
      timer.current = setTimeout(() => setFrom(null), 800);
    }
    onTurn(to);
  };
  const pick = (list) => openSheet("assinatura", list), leaf = (i, look, hidden) => html`<${Leaf} key=${r.months[i].key} m=${r.months[i]} by=${by} today=${today} look=${look} hidden=${hidden} landing=${landing && !hidden} now=${i === r.now} onPick=${pick}
    nav=${{ today: () => turn(r.now), prev: i > 0 ? () => turn(i - 1) : null, next: i < r.months.length - 1 ? () => turn(i + 1) : null }} />`;
  const ahead = from !== null && at > from, start = useRef(null);
  return html`<div class="wall" onPointerDown=${(e) => { start.current = e.pointerType === "touch" ? [e.clientX, e.clientY] : null; }} onPointerUp=${(e) => {
      if (!start.current) return;
      const dx = e.clientX - start.current[0], dy = e.clientY - start.current[1];
      start.current = null;
      if (Math.abs(dx) > 60 && Math.abs(dx) > Math.abs(dy) * 1.5) turn(at + (dx < 0 ? 1 : -1));
    }}><i class="sheet2"></i><i class="sheet1"></i>
    ${from === null ? leaf(at, "") : ahead ? [leaf(at, ""), leaf(from, "peel", true)] : [leaf(from, "", true), leaf(at, "peel back")]}
    ${from !== null && html`<div class="rollbox"><div class=${`roll${ahead ? "" : " back"}`}></div></div>`}
    <div class="rings" aria-hidden="true">${Array.from({ length: 13 }, (_, i) => html`<span key=${i}></span>`)}</div></div>`;
}

function MonthList({ r, m }) {
  const [byValue, setByValue] = useState(false), by = new Map(r.list.map((s) => [s.id, s])), past = m.key < S.engine.today.slice(0, 7), list = m.items.filter((x) => x.state === (past ? "cobrada" : "prevista"));
  const shown = byValue ? [...list].sort((a, b) => (b.amount ?? 0) - (a.amount ?? 0)) : list;
  return html`<section class="block"><header><h2 class="t2">${past ? "Cobradas" : "Próximas"}</h2>${list.length > 1 && html`<button class="sort" aria-label=${`Ordem: ${byValue ? "por valor" : "por data"}. Trocar`} onClick=${() => setByValue(!byValue)}>${byValue ? "Por valor" : "Por data"}</button>`}</header>
    ${!shown.length && html`<p class="soft">${past ? `Nenhuma cobrança em ${m.name}.` : `Nada mais sai em ${m.name}.`}</p>`}
    <div class=${shown.length ? "card" : ""}>${shown.map((x) => { const s = by.get(x.sub); return html`<button class="row" key=${x.sub + x.day} onClick=${() => openSheet("assinatura", [x])}><${Mark} s=${s} />
      <span class="lines"><b>${s.name}</b><small>${dayText(x.day, S.engine.today)}</small></span><span class="price"><b>${value(s, x.amount)}</b>${s.note && !past && html`<small>${s.note}</small>`}</span></button>`; })}</div></section>`;
}

export function Subscriptions() {
  const r = subs(), [key, setKey] = useState(null), add = html`<button class="round white" aria-label="Adicionar assinatura" onClick=${() => openSheet("novaAssinatura")}><${Icon} name="mais" /></button>`;
  const receipts = S.server.mail?.receipts, by = new Map((r?.list ?? []).map((s) => [s.id, s]));
  if (!r) return html`<${Page} title="Assinaturas" lead="Ainda não achei nenhuma. Os recibos do seu e-mail trazem quase todas de uma vez."><${Block} top="20"><div class="stack narrow"><button class="big" onClick=${() => go("fontes")}>Trazer do e-mail</button><button class="big quiet" onClick=${() => openSheet("novaAssinatura")}>Anotar à mão</button></div><//><//>`;
  const found = r.months.findIndex((m) => m.key === key), at = found < 0 ? r.now : found, m = r.months[at];
  return html`<${Page} title="Assinaturas" action=${add}>
    <div class="subsgrid"><div><div class="subtotal" aria-live="polite"><${Odometer} value=${m.total} /><p>${m.label}</p></div><${Wall} r=${r} at=${at} onTurn=${(i) => setKey(r.months[i].key)} /></div>
    <div><${MonthList} r=${r} m=${m} />
      <${Block} top="20"><div class="petrol-card"><h2>${`${brl0(r.perMonth)} por mês, ${brl0(r.perYear)} por ano`}</h2>${r.limitText && html`<p>${r.limitText}</p>`}${r.unknown > 0 && html`<p>${r.unknown === 1 ? "Falta somar 1 em dólar, que ainda não tem cotação." : `Falta somar ${r.unknown} em dólar, que ainda não têm cotação.`}</p>`}</div><//>
      ${r.failed.length > 0 && html`<${Block} title="Cobrança recusada" note="Tentaram cobrar e o cartão não passou. Se não usa mais, é a hora de cancelar."><div class="card">${r.failed.map((f) => html`<div class="row" key=${f.sub}><${Mark} s=${by.get(f.sub)} /><span class="lines"><b>${by.get(f.sub).name}</b><small>${f.text}</small></span>
        <button class=${`choose${f.off ? "" : " hot"}`} onClick=${() => bookChange({ acao: f.off ? "voltar" : "parar", id: f.sub })}>${f.off ? "Desfazer" : "Não uso"}</button></div>`)}</div><//>`}
      ${r.yearly.length > 0 && html`<${Block} title="Uma vez por ano"><div class="card">${r.yearly.map((id) => { const s = by.get(id); return html`<button class="row" key=${id} onClick=${() => openSheet("assinatura", [{ sub: id, day: s.next, amount: s.amount, state: "prevista" }])}><${Mark} s=${s} /><span class="lines"><b>${s.name}</b><small>${long(s.next)} de ${s.next.slice(0, 4)}</small></span><b>${value(s, s.amount)}</b></button>`; })}</div><//>`}
      <${Block} top="24"><${NavRow} icon="fatura" title="De onde vêm as assinaturas" sub=${receipts ? "Falta alguma? Veja como trazer" : "Ligue os recibos do e-mail pra achar as que faltam"} onClick=${() => go("fontes")} /><//></div></div><//>`;
}

// MARK: Folhas

/** Troca o nome que veio na cobrança pelo do serviço. */
function Rename({ s }) {
  const [text, setText] = useState(null);
  if (text === null) return html`<button class="big quiet" onClick=${() => setText(s.name)}>Mudar nome</button>`;
  return html`<form class="stack wide" onSubmit=${async (e) => {
    e.preventDefault();
    if (await bookChange({ acao: "nomear", id: s.id, nome: text })) setText(null);
  }}><${Field} label="Nome do serviço" maxlength="40" value=${text} onInput=${setText} /><button class="big">Salvar nome</button></form>`;
}

export function SubSheet({ id: list }) {
  const r = subs(), by = new Map((r?.list ?? []).map((s) => [s.id, s])), shown = list.filter((x) => by.has(x.sub));
  if (!shown.length) return null;
  const verb = { cobrada: "Cobrada em", prevista: "Sai em", recusada: "Recusada em" };
  return html`<${Sheet} title=${shown.length === 1 ? by.get(shown[0].sub).name : dayText(shown[0].day, S.engine.today)}>${(close) => shown.map((x) => {
    const s = by.get(x.sub);
    return html`<section class="subsheet" key=${x.sub + x.day}><div class="row" style=${{ border: 0, padding: 0 }}><${Mark} s=${s} size="52" /><span class="lines"><b>${s.name}</b><small>${verb[x.state]} ${short(x.day)}</small></span><b class="bigprice">${value(s, x.amount)}</b></div>
      <dl class="card">${s.facts.map((f) => html`<div class="pair" key=${f.name}><dt>${f.name}</dt><dd>${f.value}</dd></div>`)}</dl>
      ${!s.hand && html`<${Rename} s=${s} />`}
      ${s.hand ? html`<button class="big danger" onClick=${async () => { close(); if (await bookChange({ acao: "apagar", id: s.hand })) say(`${s.name}: apagada`); }}>Apagar</button>`
        : s.state === "fora" ? html`<button class="big quiet" onClick=${() => { close(); bookChange({ acao: "voltar", id: s.id }); }}>Voltei a usar</button>`
          : s.state !== "parada" && html`<button class="big quiet" onClick=${async () => { close(); if (await bookChange({ acao: "parar", id: s.id })) say(`${s.name} saiu da conta. Lembre de cancelar no serviço`, () => bookChange({ acao: "voltar", id: s.id })); }}>Não uso mais</button>`}</section>`;
  })}<//>`;
}

export function NewSub() {
  const [nome, setName] = useState(""), [text, setText] = useState(""), [day, setDay] = useState(""), [problem, setProblem] = useState(""), dia = /^\s*([1-9]|[12]\d|3[01])\s*$/.test(day) ? Number(day) : null;
  return html`<${Sheet} title="Nova assinatura">${(close) => html`<form class="stack wide" onSubmit=${async (e) => {
    e.preventDefault();
    const valor = money(text);
    if (!nome.trim() || !valor || !dia) return setProblem("Preencha o nome, o valor e um dia de 1 a 31.");
    try {
      S.server = await api("POST", "/api/assinaturas", { acao: "anotar", nome, valor, dia });
      close();
      say(`${nome.trim()} entrou no calendário`);
    } catch (x) { setProblem(x.message); }
    return undefined;
  }}><${Field} label="Nome" placeholder="Netflix" value=${nome} onInput=${setName} /><div class="two"><${MoneyField} label="Valor por mês" value=${text} onInput=${setText} /><${Field} label="Dia da cobrança" inputmode="numeric" placeholder="1 a 31" value=${day} onInput=${setDay} /></div>
    <${Problem} text=${problem} /><button class="big">Adicionar</button></form>`}<//>`;
}

// MARK: De onde vêm

export function Sources() {
  const r = subs(), m = S.server.mail, p = S.server.pluggy, on = !!m?.receipts;
  return html`<${Page} title="De onde vêm as assinaturas" up="assinaturas"><div class="grid"><div>
    <${Block} top="20"><div class="petrol-card"><small>${on ? "Ligado" : "Dá pra ligar já"}</small><h2>Recibos no seu e-mail</h2>
      <p>Apple, Google e quase todo serviço mandam o recibo pra você, mesmo quando o cartão é de outra pessoa. O recibo traz o valor, a próxima data e o final do cartão.</p>
      ${r?.cards.length > 0 && html`<div class="endings">${r.cards.map((c) => html`<div key=${c.last4}><b>Final ${c.last4}</b><span>${c.text}</span></div>`)}</div>`}
      <p>Usa o mesmo script das suas faturas. Ele roda na sua conta Google, e o Lastro não vê os e-mails.</p>
      <button class="big white" onClick=${() => go("faturas")}>${on ? "Ver a ligação" : m ? "Trocar pelo script novo" : "Ligar os recibos"}</button></div><//></div>
    <div><${Block} title="Cartões de outra pessoa" top="24" note="O Pluggy aceita um CPF por conta. Quem é dono do cartão cria a conta dele no Meu Pluggy, conecta os bancos e gera as chaves. O Lastro lê só os cartões, nunca a conta nem o saldo.">
      <${NavRow} icon="chave" title=${S.server.par ? "Segundas chaves ligadas" : "Ligar as chaves de outra pessoa"} sub=${S.server.par ? "Trocar ou desligar" : p ? "Peça a autorização dela antes" : "Ligue primeiro o seu Meu Pluggy"} onClick=${() => go(p ? "chaves-par" : "conectar")} /><//>
    <${Block} title="Sem ligar nada"><${NavRow} icon="baixar" title="Fatura do cartão em arquivo" sub="OFX ou CSV, em Ajustes. Eu acho o que se repete" onClick=${() => go("ajustes")} /><${NavRow} icon="mais" title="Anotar à mão" sub="Nome, valor e dia" onClick=${() => openSheet("novaAssinatura")} /><//></div></div><//>`;
}
