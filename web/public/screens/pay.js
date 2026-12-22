// Pagar as contas: no dia do salário, uma por uma, com o Pix pronto para colar no banco.
import { addDays, brl, brl0, cap, isByHand, long, pay, sum } from "../kit.js";
import { readPix, toCopy } from "../pix.js";
import { S, billOf, change, copy, go, openSheet, payables } from "../state.js";
import { Loose } from "./mail.js";
import { Block, Chips, Field, Hero, Icon, Lines, Meter, MoneyField, NavRow, Problem, Sheet, Tile, fieldText, html, money, useState } from "../ui.js";

/** A última que foi copiada. O iPhone pode recarregar a página enquanto a pessoa está no banco. */
const COPIED = "lastro-copiada";
const lastCopied = () => { try { return JSON.parse(sessionStorage.getItem(COPIED)); } catch { return null; } };
const keepCopied = (x) => { try { if (x) sessionStorage.setItem(COPIED, JSON.stringify(x)); else sessionStorage.removeItem(COPIED); } catch { /* sem espaço, segue sem lembrar */ } };

function PayRow({ x, on, onPick }) {
  return html`<button class="row" aria-pressed=${on == null ? null : String(on)} onClick=${onPick}><${Tile} icon=${x.b.cardId ? "fatura" : x.b.category} /><${Lines} title=${x.b.name} sub=${x.note} alert=${!x.ready && !x.waits} />
    <span class="amount">${brl(x.amount)}</span></button>`;
}

/** A conta da vez. Copiar, pagar no banco, voltar e marcar. */
function Turn({ x, copied, onCopy, onDone, onLater }) {
  const { b } = x, was = copied?.id === x.id, [text, setText] = useState(fieldText(was ? copied.amount : x.amount)), [editing, setEditing] = useState(false);
  const amount = money(text) ?? 0, code = toCopy(x.pix, { name: b.name, amount });
  const paid = () => {
    change(`${b.name}: paga`, (d) => { pay(d, { billId: b.id, month: x.cycle.key, amount, day: S.engine.today }); });
    onDone();
  };
  return html`<article class="turn asking"><header><${Tile} icon=${b.cardId ? "fatura" : b.category} /><div><h2 class="t2">${b.name}</h2><p class="small muted">${x.cycle !== S.engine.current ? `Ficou de ${x.cycle.name}. ` : ""}${x.note}</p></div></header>
    ${editing ? html`<${MoneyField} label="Valor que vai pagar, em R$" value=${text} onInput=${setText} />`
      : html`<p class="value">${brl(amount)}<button class="link" onClick=${() => setEditing(true)}>Mudar valor</button></p>`}
    ${code ? html`<button class=${`big${was ? " quiet" : ""}`} disabled=${!amount} onClick=${() => { copy(code.text, code.withAmount ? `Pix de ${brl(amount)} copiado` : "Código copiado"); onCopy({ id: x.id, amount }); }}><${Icon} name="copiar" />${was ? "Copiar de novo" : code.kind === "boleto" ? "Copiar código de barras" : code.withAmount ? `Copiar Pix de ${brl(amount)}` : "Copiar Pix"}</button>`
      : html`<button class="big quiet" onClick=${() => openSheet("pix", b.id)}><${Icon} name="chave" />Guardar o Pix</button>`}
    <button class=${`big${was || !code ? "" : " quiet"}`} disabled=${!amount} onClick=${paid}><${Icon} name="certo" />Já paguei</button>
    <p class="small soft" aria-live="polite">${was ? "Copiado. Cole no Pix copia e cola do banco, confira o nome e o valor, e volte aqui." : code ? "No banco, confira pra quem vai antes de confirmar." : x.waits ? "Quando ela chegar, o código aparece aqui. Pagou por outro caminho? Marque e eu já desconto do saldo." : "Boleto no seu CPF costuma aparecer sozinho no app do banco, em Boletos ou DDA. Pague por lá e marque aqui."}</p>
    ${onLater && html`<button class="big plain" onClick=${onLater}>Deixar pra depois</button>`}</article>`;
}

export function Pay() {
  const e = S.engine, { now, waiting: late, later, paid, soon, loose } = payables(), [pick, setPick] = useState(null), [skipped, setSkipped] = useState([]), [copied, setCopied] = useState(lastCopied);
  const keep = (c) => { keepCopied(c); setCopied(c); };
  const queue = now.filter((x) => !skipped.includes(x.id)), turn = [...now, ...late].find((x) => x.id === pick) ?? now.find((x) => x.id === copied?.id) ?? queue[0] ?? now[0];
  const left = sum(now, (x) => x.amount), gone = sum(paid, (x) => x.amount), waiting = sum(later, (g) => sum(g.list, (x) => x.amount)) + sum(late, (x) => x.amount), rest = now.filter((x) => x !== turn);
  const start = (x) => { setPick(x.id); scrollTo({ top: 0, behavior: "smooth" }); };
  return html`<div class="page"><header class="dark head"><h1 class="t1" tabindex="-1">Pagar as contas</h1>
      ${now.length > 0 ? html`<p class="soft strong" style=${{ marginTop: "14px" }}>Falta pagar</p><${Hero} mid value=${left} />
          <p class="soft" style=${{ margin: "8px 0 14px" }}>${paid.length ? `${paid.length === 1 ? "1 já foi" : `${paid.length} já foram`}, ${brl(gone)}. ` : ""}${now.length === 1 ? "Só mais 1." : `São ${now.length}, uma por vez.`}</p><div class="narrow onlight"><${Meter} tall="8" value=${gone / Math.max(gone + left, 1)} /></div>`
        : paid.length + late.length > 0 ? html`<p class="soft strong" style=${{ marginTop: "14px" }}>${later.length + late.length ? "Por enquanto, tudo pago. Pode gastar por dia" : "Tudo pago. Pode gastar por dia"}</p><${Hero} mid value=${e.safe.perDay} />
          <p class="soft" style=${{ marginTop: "8px" }}>${`Até ${long(addDays(e.next.start, -1))}.${waiting > 0 ? ` Já separei ${brl0(waiting)} pro que ainda falta.` : ""}`}</p>`
          : html`<p class="soft" style=${{ margin: "10px 0 16px" }}>Quando o salário cair, as contas dele aparecem aqui.</p><div class="narrow"><button class="big white" onClick=${() => openSheet("recebi")}>Recebi</button></div>`}</header>
    <div class="grid"><div>
      ${turn && html`<${Block} top="20"><${Turn} key=${turn.id} x=${turn} copied=${copied} onCopy=${keep} onDone=${() => { keep(null); setPick(null); }}
        onLater=${rest.length > 0 && (() => { const list = [...skipped.filter((k) => k !== turn.id), turn.id]; keep(null); setPick(null); setSkipped(list.length >= now.length ? [turn.id] : list); })} /><//>`}
      ${rest.length > 0 && html`<${Block} title="As próximas">${rest.map((x) => html`<${PayRow} key=${x.id} x=${x} onPick=${() => start(x)} />`)}<//>`}
      ${late.length > 0 && html`<${Block} title="Esperam a fatura" note="O valor já está separado. Eu aviso quando o código chegar.">${late.map((x) => html`<${PayRow} key=${x.id} x=${x} onPick=${() => start(x)} />`)}<//>`}
      ${later.map((g) => html`<${Block} key=${g.income.id} title=${`Esperam ${g.income.name}`} note=${`Cai em ${long(g.day)}. Já separei estas do que pode gastar.`}>${g.list.map((x) => html`<${PayRow} key=${x.id} x=${x} onPick=${() => openSheet("pix", x.b.id)} />`)}<//>`)}</div>
      <div>${loose.length > 0 && html`<${Loose} list=${loose} />`}${soon.length > 0 && html`<${Block} title=${`Prepare ${e.next.name}`} note=${`O próximo salário está previsto pra ${long(e.next.start)}. Toque numa conta e guarde o Pix uma vez. No dia, é só copiar.`}>${soon.map((x) => html`<${PayRow} key=${x.id} x=${x} onPick=${() => openSheet("pix", x.b.id)} />`)}<//>`}
      ${paid.length > 0 && html`<${Block} title="Já pagas">${paid.map((x) => html`<button class="row" key=${x.id} onClick=${() => (x.by ? openSheet("lancamento", x.by.id) : openSheet("conta", x.b.id))}><${Tile} icon="certo" /><${Lines} title=${x.b.name} sub=${!x.by ? "Você marcou como paga" : isByHand(x.by) ? "Espera o banco confirmar" : `Paga em ${long(x.by.day)}`} /><span class="amount off">${brl(x.amount)}</span></button>`)}<//>`}
      <${Block}><${NavRow} icon="fatura" title="Faturas por e-mail" sub=${S.server.mail ? "Ligado" : "Traga o código e o valor sozinho"} onClick=${() => go("faturas")} /><//></div></div></div>`;
}

const WHAT = { fixo: "Código fixo. Troco o valor pra você a cada mês.", chave: "Monto o copia e cola com o valor de cada mês.", fatura: "Este código é de uma fatura só. No mês que vem, precisa de outro.", boleto: "Código de barras de uma conta só. No mês que vem, precisa de outro." };

/** Guarda a chave de quem recebe. Serve para todos os meses. */
export function PixForm({ id }) {
  const b = billOf(id), [text, setText] = useState(b?.pix ?? ""), [pick, setPick] = useState(null);
  if (!b) return null;
  const p = readPix(text), chosen = p?.kind === "duvida" ? p.options.find((o) => o.kind === pick) : p, long = text.trim().startsWith("000201");
  return html`<${Sheet} title=${`Pix: ${b.name}`} sub="Cole a chave ou um copia e cola.">${(close) => html`<form class="stack wide" onSubmit=${(ev) => {
      ev.preventDefault();
      if (!chosen) return;
      change(`Pix de ${b.name} guardado`, (d) => { d.bills.find((x) => x.id === id).pix = chosen.save; });
      close();
    }}><${Field} area label="Chave Pix ou código" placeholder="CPF, celular, e-mail, chave aleatória ou copia e cola" autocapitalize="none" autocorrect="off" spellcheck=${false} value=${text} onInput=${(v) => { setText(v); setPick(null); }} />
      ${p?.kind === "duvida" && html`<p class="small strong soft">Este número serve pros dois. Qual é?</p><${Chips} list=${p.options.map((o) => [o.kind, o.name])} value=${pick} onPick=${setPick} />`}
      ${chosen && html`<div class="tip"><b>${cap(chosen.name)}</b><p class="small">${WHAT[chosen.kind] ?? WHAT.chave}</p></div>`}
      ${!p && text.trim().length > 5 && html`<${Problem} text=${long ? "Esse código está incompleto. Copie de novo, inteiro." : "Não reconheci essa chave. Confira se está completa."} />`}
      <button class="big" disabled=${!chosen}>Guardar</button></form>
    ${b.pix && html`<button class="big danger" onClick=${() => { change(`Pix de ${b.name} apagado`, (d) => { delete d.bills.find((x) => x.id === id).pix; }); close(); }}>Apagar o Pix</button>`}`}<//>`;
}
