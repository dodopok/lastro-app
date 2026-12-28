// As peças que as telas repetem.
import { html, useEffect, useLayoutEffect, useRef, useState } from "./vendor/preact.js";
import { ICONS } from "./icons.js";
import { CATEGORIES, CHOICES, brl, brl0, counts, digits, isNeutral, isOut, parseMoney, rule, ruleKind, ruleNumber, ruleText, cap } from "./kit.js";
import { S, back, cardOf, catName, closeSheet, hideToast, openSheet } from "./state.js";

export { html, useEffect, useLayoutEffect, useRef, useState };
export const still = () => matchMedia("(prefers-reduced-motion: reduce)").matches;

export const Icon = ({ name, size = 20, spin }) => html`<svg class=${`icon${spin ? " spin" : ""}`} width=${size} height=${size} viewBox="0 0 24 24" aria-hidden="true"><path d=${ICONS[name]} /></svg>`;
export const Tile = ({ icon, ask, letter }) => html`<span class=${`tile${ask ? " ask" : ""}`} aria-hidden="true">${letter ?? html`<${Icon} name=${icon} />`}</span>`;
export const Lines = ({ title, sub, alert }) => html`<span class="lines"><b>${title}</b>${sub && html`<small style=${alert ? { color: "var(--orange-text)" } : null}>${sub}</small>`}</span>`;

// MARK: Dinheiro

/** Conta do valor antigo até o novo. */
export function useCount(value) {
  const [shown, set] = useState(value), at = useRef(value);
  useEffect(() => {
    const from = at.current, began = performance.now();
    if (from === value) return undefined;
    if (still()) {
      at.current = value;
      set(value);
      return undefined;
    }
    let id = requestAnimationFrame(function step(now) {
      const p = Math.min(1, Math.max(0, now - began) / 480);
      at.current = p === 1 ? value : Math.round(from + (value - from) * (1 - (1 - p) ** 3));
      set(at.current);
      if (p < 1) id = requestAnimationFrame(step);
    });
    return () => cancelAnimationFrame(id);
  }, [value]);
  return shown;
}

export function Hero({ value, mid, red }) {
  const v = useCount(value), [whole, cents] = digits(v).split(",");
  return html`<div class=${`hero${mid ? " mid" : ""}${red ? " red" : ""}`} role="img" aria-label=${brl(value)}>
    <span class="cur">${v < 0 ? "\u2212" : ""}R$</span>${whole}<span class="cent">,${cents}</span></div>`;
}
export const Rolling = ({ value }) => brl0(useCount(value));

// MARK: Estrutura

/** Uma tela que abre por cima de uma aba. */
export function Page({ title, lead, up, action, children }) {
  return html`<div class="page">
    <header class="top"><button class="round" aria-label="Voltar" onClick=${() => back(up)}><${Icon} name="volta" size="22" /></button>${action}</header>
    <div class="block" style=${{ marginTop: "10px" }}><h1 class="t1" tabindex="-1">${title}</h1></div>
    ${lead && html`<p class="lead">${lead}</p>`}
    ${children}
  </div>`;
}

export const Block = ({ title, note, link, onLink, children, top }) => html`<section class="block" style=${top == null ? null : { marginTop: `${top}px` }}>
  ${title && html`<header><h2 class="t2">${title}</h2>${link && html`<button class="link" onClick=${onLink}>${link}</button>`}</header>`}
  ${note && html`<p class="small">${note}</p>`}
  ${children}
</section>`;

export const NavRow = ({ icon, title, sub, onClick }) => html`<button class="row" onClick=${onClick}><${Tile} icon=${icon} /><${Lines} title=${title} sub=${sub} /><span class="muted"><${Icon} name="seta" size="18" /></span></button>`;
export const ActionRow = ({ icon, title, sub, danger, onClick }) => html`<button class=${`row${danger ? " red" : ""}`} onClick=${onClick}><${Tile} icon=${icon} /><${Lines} title=${title} sub=${sub} /></button>`;
export const AddRow = ({ title, onClick }) => html`<button class="row green" onClick=${onClick}><${Tile} icon="mais" /><${Lines} title=${title} /></button>`;
export const Pair = ({ name, value }) => html`<div class="pair"><span>${name}</span><b>${value}</b></div>`;
export const Facts = ({ list }) => html`<dl class="facts">${list.map(([k, v]) => html`<div key=${k}><dt>${k}</dt><dd>${brl0(v)}</dd></div>`)}</dl>`;
export const Tip = ({ children }) => html`<div class="tip">${children}</div>`;
export const Meter = ({ value, over, tall }) => html`<span class=${`meter${over ? " over" : ""}`} style=${tall ? { height: `${tall}px` } : null} aria-hidden="true"><i style=${{ width: `${Math.min(100, Math.max(0, value * 100))}%` }}></i></span>`;
export const Problem = ({ text }) => text && html`<p class="problem" role="alert"><${Icon} name="alerta" />${text}</p>`;

export const Switch = ({ on, label, onChange }) => html`<button class="switch" role="switch" aria-checked=${String(!!on)} aria-label=${label} onClick=${() => onChange(!on)}><i></i></button>`;
export const SwitchRow = ({ title, sub, on, onChange }) => html`<div class="row"><${Lines} title=${title} sub=${sub} /><${Switch} on=${on} label=${title} onChange=${onChange} /></div>`;

export const Chip = ({ on, onClick, children }) => html`<button type="button" class="chip" aria-pressed=${String(!!on)} onClick=${onClick}>${children}</button>`;
export const Chips = ({ list, value, onPick, kind = "" }) => html`<div class=${`chips ${kind}`}>${list.map(([k, name]) => html`<${Chip} key=${k} on=${k === value} onClick=${() => onPick(k)}>${name}<//>`)}</div>`;

/** Escolha entre poucos, com o fundo que desliza. */
export const Segments = ({ options, selected, onPick }) => html`<div class="seg">
  <i style=${{ width: `calc((100% - 8px) / ${options.length})`, transform: `translateX(${selected * 100}%)` }}></i>
  ${options.map((o, i) => html`<button key=${i} aria-pressed=${String(i === selected)} onClick=${() => onPick(i)}>${o}</button>`)}
</div>`;

// MARK: Campos

export const Field = ({ label, value, onInput, area, ...rest }) => html`<label class="field">${label}
  ${area ? html`<textarea rows="3" value=${value} onInput=${(e) => onInput(e.currentTarget.value)} ...${rest}></textarea>`
    : html`<input value=${value} onInput=${(e) => onInput(e.currentTarget.value)} autocomplete="off" ...${rest} />`}</label>`;
export const MoneyField = (p) => html`<${Field} inputmode="decimal" placeholder="0,00" ...${p} />`;
/** O texto de um valor dentro de um campo. */
export const fieldText = (c) => (c ? digits(c) : "");
export const money = (text) => (text.trim() ? parseMoney(text.replace("R$", "")) : null);
/** "ENEL, LUZ" vira duas pistas. */
export const pieces = (s) => s.split(",").map((x) => x.trim()).filter((x) => x.length >= 2);

export function StepperRow({ title, sub, icon, value, step, max = Infinity, onChange }) {
  const [draft, setDraft] = useState(null);
  const put = (v) => onChange(Math.max(0, Math.min(v, Math.max(max, 0))));
  const commit = () => {
    if (draft !== null) {
      const v = money(draft);
      if (v !== null || !draft.trim()) put(v ?? 0);
    }
    setDraft(null);
  };
  return html`<div class="stepper"><${Tile} icon=${icon} /><${Lines} title=${title} sub=${sub} />
    <div class="ctl">
      <button aria-label=${`Diminuir ${title}`} disabled=${value <= 0} onClick=${() => put(Math.ceil(value / step) * step - step)}><${Icon} name="menos" /></button>
      <input aria-label=${title} inputmode="decimal" value=${draft ?? brl0(value)} onFocus=${(e) => { setDraft(fieldText(value)); const el = e.currentTarget; requestAnimationFrame(() => el.select()); }}
        onInput=${(e) => setDraft(e.currentTarget.value)} onBlur=${commit} onKeyDown=${(e) => e.key === "Enter" && e.currentTarget.blur()} />
      <button aria-label=${`Aumentar ${title}`} disabled=${value >= max} onClick=${() => put(Math.floor(value / step) * step + step)}><${Icon} name="mais" /></button>
    </div></div>`;
}

export const DayPicker = ({ label, value, onChange }) => html`<div class="pair" style=${{ border: 0 }}><b>${label} ${value}</b><span class="stepper" style=${{ border: 0, padding: 0 }}><span class="ctl">
  <button type="button" aria-label=${`${label}: um dia antes`} disabled=${value <= 1} onClick=${() => onChange(value - 1)}><${Icon} name="menos" /></button>
  <button type="button" aria-label=${`${label}: um dia depois`} disabled=${value >= 31} onClick=${() => onChange(value + 1)}><${Icon} name="mais" /></button></span></span></div>`;

/** Quando cai: dia útil do começo, do fim ou dia fixo. */
export function RulePicker({ value, onChange }) {
  const presets = [rule.businessDay(1), rule.businessDay(5), rule.fromEnd(2), rule.fromEnd(1)], fixed = ruleKind(value) === "day";
  return html`<div class="field"><span>Quando cai</span><div class="chips" style=${{ color: "var(--ink)" }}>
    ${presets.map((r) => html`<${Chip} key=${ruleText(r)} on=${ruleText(r) === ruleText(value)} onClick=${() => onChange(r)}>${cap(ruleText(r))}<//>`)}
    <${Chip} on=${fixed} onClick=${() => fixed || onChange(rule.day(5))}>${fixed ? cap(ruleText(value)) : "Um dia fixo"}<//>
  </div>${fixed && html`<${DayPicker} label="Dia" value=${ruleNumber(value)} onChange=${(n) => onChange(rule.day(n))} />`}</div>`;
}

export const CategoryChips = ({ value, options = CHOICES, onPick }) => html`<${Chips} list=${options.map((c) => [c, catName(c)])} value=${value} onPick=${onPick} />`;

/** Valor grande. No celular tem teclas; no computador digita direto. */
export function BigMoney({ value, onChange, label }) {
  const show = (c) => (c ? brl(c) : ""), type = (d) => onChange(Math.min(Number(d.replace(/\D/g, "").slice(0, 9) || 0), 99_999_999));
  return html`<div class="stack"><input class="typed" aria-label=${label} inputmode="none" autocomplete="off" placeholder="R$ 0,00" value=${show(value)}
      onInput=${(e) => { type(e.currentTarget.value); e.currentTarget.value = show(value); }} />
    <div class="keys">${["1", "2", "3", "4", "5", "6", "7", "8", "9", "00", "0", "←"].map((k) => html`<button key=${k} type="button" aria-label=${k === "←" ? "Apagar" : k}
      onClick=${() => (k === "←" ? onChange(Math.floor(value / 10)) : type(`${value || ""}${k}`))}>${k}</button>`)}</div></div>`;
}

// MARK: Linhas de dados

function subtitle(t) {
  if (t.refundPairId) return isOut(t) ? "Estornada, não conta" : "Estorno, não conta";
  if (t.ignored) return "Fora da conta";
  const parts = [isNeutral(t.category) ? `${CATEGORIES[t.category]}, não conta` : catName(t.category)], card = cardOf(t.cardId);
  if (card) parts.push(card.name);
  if (t.installments > 1) parts.push(`${t.installment ?? 1} de ${t.installments}`);
  if (t.source === "aviso") parts.push("esperando o banco");
  return parts.join(" · ");
}

export const TxRow = ({ t }) => html`<button class="row" onClick=${() => openSheet("lancamento", t.id)}>
  <${Tile} icon=${t.category} ask=${!!t.question} /><${Lines} title=${t.title} sub=${subtitle(t)} />
  <span class=${`amount ${!counts(t) ? "off" : isOut(t) ? "" : "green"}`}>${isOut(t) ? "" : "+ "}${brl(Math.abs(t.amount))}</span></button>`;

export function CategoryRow({ line: l, onClick }) {
  const over = l.over > 0, note = over ? `${brl0(l.over)} acima ${l.isLimit ? "do limite" : "da média"}` : `Ainda ${brl0(-l.over)} ${l.isLimit ? "livres" : "abaixo da média"}`;
  return html`<button class="row cat" onClick=${onClick}><${Tile} icon=${l.category} /><span class="lines">
    <span style=${{ display: "flex", gap: "6px", alignItems: "baseline" }}><b style=${{ flex: 1 }}>${CATEGORIES[l.category]}</b><b>${brl0(l.spent)}</b><small>${l.isLimit ? "de" : "média"} ${brl0(l.reference)}</small></span>
    <${Meter} value=${l.progress} over=${over} /><small style=${over ? { color: "var(--red)" } : null}>${note}</small></span></button>`;
}

/** O saldo de cada dia do mês. */
export function Strip({ values, days }) {
  const top = Math.max(...values, 1);
  return html`<div class="strip" role="img" aria-label=${`Saldo por dia. Hoje: ${brl(values.at(-1) ?? 0)}`}>${Array.from({ length: days }, (_, i) => {
    const v = values[i], kind = v === undefined ? "off" : i === values.length - 1 ? "now" : v < 10_000 ? "low" : "";
    return html`<i key=${i} class=${kind} style=${{ height: `${v === undefined ? 8 : Math.max(6, (v / top) * 100)}%`, animationDelay: `${i * 12}ms` }}></i>`;
  })}</div>`;
}

// MARK: Folhas e aviso

export const Toast = () => S.toast && html`<div class="toast" role="status" key=${S.toast.id}><span>${S.toast.text}</span>${S.toast.undo && html`<button onClick=${() => {
  const { undo } = S.toast;
  hideToast();
  undo();
}}>Desfazer</button>`}</div>`;

/** `children` recebe a função que fecha com a animação de saída. */
export function Sheet({ title, sub, children }) {
  const ref = useRef(null);
  useLayoutEffect(() => {
    ref.current.showModal();
    document.documentElement.style.overflow = "hidden";
    return () => { document.documentElement.style.overflow = ""; };
  }, []);
  const close = () => {
    const el = ref.current;
    if (!el || still()) return closeSheet();
    const to = innerWidth >= 900 ? "translateX(100%)" : "translateY(100%)";
    el.animate([{ transform: "none" }, { transform: to }], { duration: 200, easing: "ease-in", fill: "forwards" }).finished.then(closeSheet, closeSheet);
    return undefined;
  };
  return html`<dialog class="sheet" ref=${ref} aria-label=${title} onCancel=${(e) => { e.preventDefault(); close(); }} onClick=${(e) => e.target === ref.current && close()}>
    <div class="in"><header><div><h2>${title}</h2>${sub && html`<p class="small muted">${sub}</p>`}</div><button class="round" aria-label="Fechar" onClick=${close}><${Icon} name="fechar" /></button></header>
    ${children(close)}</div><${Toast} /></dialog>`;
}
