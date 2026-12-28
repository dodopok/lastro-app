// O desenho da tela Hoje: a curva do saldo até o próximo salário, o ritmo do mês e os próximos sete dias.
import { brl0, cap, full, long, short } from "../kit.js";
import { go } from "../state.js";
import { Icon, html, useLayoutEffect, useRef, useState } from "../ui.js";
import { Mark } from "./subs.js";

const TOP = 26, BASE = 152, HEIGHT = 178;

/** `picked` é o valor do "e se", ou nulo. Passar o dedo ou usar as setas lê um dia de cada vez. */
export function Curve({ o, spend, sel, onSel }) {
  const box = useRef(null), [w, setW] = useState(350);
  useLayoutEffect(() => {
    const seen = new ResizeObserver(([x]) => setW(Math.max(240, Math.round(x.contentRect.width))));
    seen.observe(box.current);
    return () => seen.disconnect();
  }, []);
  const n = o.days.length, less = spend ?? 0, values = o.days.map((d) => d.balance), after = values.map((v, i) => (i > o.now ? v - less : v));
  const hi = Math.max(1, ...values), lo = Math.min(0, ...values, ...after), x = (i) => (n < 2 ? 0 : (i / (n - 1)) * w), y = (v) => BASE - ((v - lo) / (hi - lo)) * (BASE - TOP);
  const line = (list, from, to) => list.slice(from, to + 1).map((v, i) => `${i ? "L" : "M"}${x(from + i).toFixed(1)} ${y(v).toFixed(1)}`).join("");
  const past = line(values, 0, o.now), zero = y(0), at = sel ?? o.now, end = after.at(-1), day = o.days[at], dayX = Math.min(w - 24, Math.max(24, x(at)));
  // O valor do fim fica embaixo da linha, ou em cima quando não cabe.
  const near = after.map(y).filter((_, i) => i >= o.now && x(i) > w - 80), endY = Math.max(...near) + 22 > BASE - 4 ? Math.min(...near) - 12 : Math.max(...near) + 22;
  const endName = `${o.nextName}, ${short(o.next)}`, wide = endName.length * 7.2;
  const read = (e) => {
    const r = box.current.getBoundingClientRect();
    onSel(Math.max(0, Math.min(n - 1, Math.round(((e.clientX - r.left) / r.width) * (n - 1)))));
  };
  const keys = (e) => {
    const to = { ArrowLeft: at - 1, ArrowDown: at - 1, ArrowRight: at + 1, ArrowUp: at + 1, Home: 0, End: n - 1 }[e.key];
    if (e.key === "Escape") onSel(null);
    if (to === undefined) return;
    e.preventDefault();
    onSel(Math.max(0, Math.min(n - 1, to)));
  };
  return html`<div class="curve" ref=${box} role="slider" tabindex="0" aria-label=${`Saldo dia a dia, de ${long(o.days[0].day)} a ${long(o.days.at(-1).day)}`} aria-valuemin="0" aria-valuemax=${n - 1} aria-valuenow=${at} aria-valuetext=${`${long(day.day)}: ${brl0(after[at])}`}
    onPointerDown=${read} onPointerMove=${read} onPointerLeave=${() => onSel(null)} onPointerCancel=${() => onSel(null)} onPointerUp=${(e) => e.pointerType === "touch" && onSel(null)} onBlur=${() => onSel(null)} onKeyDown=${keys}>
    <svg width=${w} height=${HEIGHT} viewBox=${`0 0 ${w} ${HEIGHT}`} aria-hidden="true">
      <line class="floor" x1="0" x2=${w} y1=${zero} y2=${zero} />
      <path class="area" d=${`${past}L${x(o.now)} ${zero}L0 ${zero}Z`} />
      ${less > 0 && html`<path class="ln was" d=${line(values, o.now, n - 1)} />`}
      <path class=${`ln next${less > 0 ? " try" : ""}`} d=${line(after, o.now, n - 1)} />
      <path class="ln past" d=${past} />
      ${o.days.map((d, i) => d.mark && html`<circle key=${d.day} class=${d.mark} cx=${x(i)} cy=${zero} r="3" />`)}
      <line class="hair" x1=${x(at)} x2=${x(at)} y1="8" y2=${BASE} /><circle class="knob" cx=${x(at)} cy=${y(after[at])} r="7" />
      ${at < n - 1 && html`<text class="end" x=${w} y=${endY} text-anchor="end">${brl0(end)}</text>`}
      ${dayX > 78 && html`<text x="0" y="172">${short(o.days[0].day)}</text>`}
      <text class="day" x=${dayX} y="172" text-anchor="middle">${at === o.now ? "hoje" : short(day.day)}</text>
      ${dayX < w - wide - 28 && html`<text x=${w} y="172" text-anchor="end">${endName}</text>`}
    </svg></div>`;
}

/** Cada categoria contra o combinado. O risco marca onde seria hoje. */
export function Rhythm({ r }) {
  const [all, setAll] = useState(false), shown = all ? r.lines : r.lines.slice(0, 4);
  return html`<p class="soft">${r.text} Você está <b class=${r.tone === "bom" ? "green" : "red"}>${r.strong}</b> do esperado pra esta altura do mês.</p>
    <div class="card pace">${shown.map((l) => html`<button key=${l.category} class="paceline" onClick=${() => go(`extrato/${l.category}`)}>
      <span><b>${l.name}</b><span class=${l.over ? "red" : ""}>${brl0(l.spent)}${l.limit > 0 ? ` de ${brl0(l.limit)}` : ""}</span></span>
      <span class=${`gauge${l.over ? " over" : ""}`} aria-hidden="true"><i style=${{ width: `${l.limit > 0 ? Math.min(100, (l.spent / l.limit) * 100) : 100}%` }}></i>${l.limit > 0 && html`<em style=${{ left: `${r.elapsed * 100}%` }}></em>`}</span></button>`)}
      <div class="pacefoot">${r.lines.length > 4 ? html`<button class="link" onClick=${() => setAll(!all)}>${all ? "Ver menos" : "Ver todas"}</button>` : html`<span></span>`}<small>O risco marca onde seria hoje</small></div></div>`;
}

/** Sete dias numa tira. Tocar num dia mostra o que cai e o que sai. */
export function Week({ days }) {
  const first = days.findIndex((d) => d.items.length), [on, setOn] = useState(Math.max(0, first)), day = days[on];
  return html`<div class="card week"><div class="weekdays">${days.map((d, i) => html`<button key=${d.day} aria-pressed=${String(i === on)} aria-label=${`${cap(full(d.day))}: ${d.items.map((x) => x.name).join(", ") || "nada marcado"}`} onClick=${() => setOn(i)}>
      <small>${d.label}</small><b>${d.number}</b><span class="dots">${d.items.slice(0, d.items.length > 3 ? 2 : 3).map((x) => html`<i key=${x.kind + x.id} class=${x.kind} style=${x.letter ? { background: x.color, color: x.ink } : null}>${x.letter ?? html`<${Icon} name=${x.icon} size="12" />`}</i>`)}${d.items.length > 3 && html`<i>+${d.items.length - 2}</i>`}</span></button>`)}</div>
    <div class="weeklist" aria-live="polite">${day.items.map((x) => html`<div key=${x.kind + x.id}><b>${x.name}</b><span class=${x.kind === "entrada" ? "green" : ""}>${x.amount === null ? "em dólar" : `${x.amount > 0 ? "+ " : ""}${brl0(Math.abs(x.amount))}`}</span></div>`)}${!day.items.length && html`<p class="soft">Nada marcado pra esse dia.</p>`}</div></div>`;
}

export function SubsCard({ r }) {
  if (!r) return html`<button class="subscard" onClick=${() => go("assinaturas")}><span class="titled"><h2>Assinaturas</h2><${Icon} name="seta" /></span><p>Veja num calendário tudo o que cobra sozinho todo mês.</p></button>`;
  const by = new Map(r.list.map((s) => [s.id, s])), icons = r.next.slice(0, 7);
  return html`<button class="subscard" onClick=${() => go("assinaturas")}><span class="titled"><h2>Assinaturas</h2><${Icon} name="seta" /></span>
    <p>${r.left > 0 ? html`Ainda saem <b>${brl0(r.left)}</b> em ${r.leftName}.` : `Nada mais sai em ${r.leftName}.`} ${r.nextText}</p>
    ${icons.length > 0 && html`<span class="peek">${icons.map((id) => html`<${Mark} key=${id} s=${by.get(id)} size="38" />`)}</span>`}</button>`;
}
