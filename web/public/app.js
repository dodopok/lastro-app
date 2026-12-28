// A moldura: escolhe a tela pelo endereço, desenha o menu e mantém tudo atualizado.
import { render } from "./vendor/preact.js";
import { S, freshDay, isDirty, onDraw, partnerName, redraw, refresh, route, start, walked } from "./state.js";
import { Icon, Toast, html, useEffect, useRef, useState } from "./ui.js";
import { Advice, CanBuy, Today } from "./screens/today.js";
import { Review } from "./screens/review.js";
import { Bills, Statement } from "./screens/lists.js";
import { Pay } from "./screens/pay.js";
import { Month, Prepare } from "./screens/month.js";
import { Cards, Debt, Incomes, Limits, OneCard, Partner } from "./screens/money.js";
import { Banks, Connect, ConnectPartner, Notices, Settings } from "./screens/banks.js";
import { Invoices } from "./screens/mail.js";
import { Door, Onboarding } from "./screens/start.js";
import { Sources, Subscriptions } from "./screens/subs.js";
import { Sheets } from "./screens/sheets.js";

const SCREENS = {
  hoje: Today, extrato: ({ args }) => html`<${Statement} filter=${args[0]} month=${args[1]} />`, contas: Bills, mes: ({ args }) => html`<${Month} month=${args[0]} />`,
  conselhos: Advice, comprar: CanBuy, entradas: Incomes, parceiro: Partner, cartoes: Cards, cartao: ({ args }) => html`<${OneCard} id=${args[0]} />`, divida: ({ args }) => html`<${Debt} id=${args[0]} />`, limites: Limits,
  avisos: Notices, bancos: Banks, conectar: Connect, ajustes: Settings, conferir: Review, preparar: Prepare, pagar: Pay, faturas: Invoices, assinaturas: Subscriptions, fontes: Sources, "chaves-par": ConnectPartner,
};
const TABS = [["hoje", "Hoje"], ["extrato", "Extrato"], ["contas", "Contas"], ["mes", "Mês"]];
/** Em que aba do celular cada tela mora. */
const HOME = { pagar: "contas", faturas: "contas", assinaturas: "hoje", fontes: "hoje", entradas: "mes", parceiro: "mes", cartoes: "mes", cartao: "mes", divida: "mes" };
const NAMES = { assinaturas: "Assinaturas", fontes: "De onde vêm as assinaturas", "chaves-par": "Chaves de outra pessoa", pagar: "Pagar as contas", faturas: "Faturas por e-mail", conselhos: "Conselhos", comprar: "Posso comprar?", entradas: "Entradas", cartoes: "Cartões e dívidas", limites: "Limites", bancos: "Bancos e regras", avisos: "Gastos na hora", conectar: "Ligar o Meu Pluggy", ajustes: "Ajustes", conferir: "Conferir", preparar: "Preparar o mês", cartao: "Cartão", divida: "Dívida" };

function Side({ now }) {
  const n = S.engine.questions.length, item = (k, name, icon, count) => html`<a key=${k} href=${`#/${k}`} aria-current=${now === k ? "page" : null}><${Icon} name=${icon} />${name}${count > 0 && html`<span class="dot">${count}</span>`}</a>`;
  return html`<nav class="side" aria-label="Menu"><span class="brand">Lastro</span>${item("hoje", "Hoje", "hoje")}${n > 0 && item("conferir", "Conferir", "certo", n)}${item("extrato", "Extrato", "extrato")}${item("contas", "Contas", "contas")}${item("mes", "Mês", "mes")}<hr />
    ${item("pagar", "Pagar as contas", "copiar")}${item("assinaturas", "Assinaturas", "calendario")}${item("comprar", "Posso comprar?", "comprar")}${item("conselhos", "Conselhos", "conselhos")}${item("limites", "Limites", "limites")}${item("entradas", "Entradas", "renda")}${S.data.partner && item("parceiro", partnerName(), "parceiro")}${item("cartoes", "Cartões e dívidas", "fatura")}<hr />
    ${item("bancos", "Bancos e regras", "bancos")}${item("ajustes", "Ajustes", "ajustes")}
    <p class="state">${S.offline ? "Sem conexão" : S.saving || isDirty() ? "Gravando…" : "Tudo gravado"}</p></nav>`;
}

function Inside() {
  const [name, ...args] = route(), Screen = SCREENS[name] ?? Today, box = useRef(null), first = useRef(true), path = [name, (name === "cartao" || name === "divida") && args[0]].join("/");
  useEffect(() => {
    document.title = name === "hoje" ? "Lastro" : `${NAMES[name] ?? TABS.find((t) => t[0] === name)?.[1] ?? (name === "parceiro" ? partnerName() : "Hoje")} · Lastro`;
    if (first.current) {
      first.current = false;
      return;
    }
    scrollTo(0, 0);
    box.current.querySelector("h1")?.focus({ preventScroll: true });
  }, [path]);
  const cover = name === "conferir" || name === "preparar", here = HOME[name] ?? (TABS.some((t) => t[0] === name) ? name : "hoje");
  return html`<div class="shell">${!cover && html`<${Side} now=${name === "cartao" || name === "divida" ? "cartoes" : name in SCREENS ? name : "hoje"} />`}
    ${S.offline && html`<p class="offline" role="status">${isDirty() ? "Sem conexão. Suas mudanças vão assim que ela voltar." : "Sem conexão. Você está vendo os últimos dados."}</p>`}
    <main ref=${box} key=${path}><${Screen} args=${args} /></main>
    ${!cover && html`<nav class="tabs" aria-label="Abas">${TABS.map(([k, t]) => html`<a key=${k} href=${`#/${k}`} aria-current=${here === k ? "page" : null}><${Icon} name=${k} size="23" />${t}</a>`)}</nav>`}</div>`;
}

function App() {
  const [, tick] = useState(0);
  onDraw(() => tick((n) => n + 1));
  const { phase } = S;
  return html`${phase === "abrindo" ? html`<div class="loading"><${Icon} name="sincronizar" size="28" spin /><span class="sr">Abrindo</span></div>` : phase !== "dentro" ? html`<${Door} />` : S.data.settings.onboarded ? html`<${Inside} />` : html`<${Onboarding} />`}
    ${phase === "dentro" && html`<${Sheets} />`}${!S.sheet && html`<${Toast} />`}`;
}

render(html`<${App} />`, document.getElementById("app"));

addEventListener("hashchange", () => {
  walked();
  S.sheet = null;
  freshDay();
  redraw();
});
navigator.serviceWorker?.addEventListener("message", (e) => { if (e.data?.go) location.hash = e.data.go; });
addEventListener("online", refresh);
document.addEventListener("visibilitychange", () => document.visibilityState === "visible" && refresh());
setInterval(() => document.visibilityState === "visible" && refresh(), 60_000);
addEventListener("beforeunload", (e) => { if (isDirty()) e.preventDefault(); });

const open = () => start().catch(() => setTimeout(open, 3000));
open();
