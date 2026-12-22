// Senha e os primeiros passos.
import { addStatement, brl0, full, long, newId, rule } from "../kit.js";
import { S, anchor, api, change, enter, go, say } from "../state.js";
import { Chip, Field, Hero, Icon, MoneyField, Problem, Rolling, RulePicker, Strip, html, money, still, useEffect, useRef, useState } from "../ui.js";
import { FilePicker, NoticeGuide, PluggyForm } from "./banks.js";
import { BillList, IncomeList, LimitsEditor, StepBar } from "./month.js";

// MARK: Senha

export function Door() {
  const [creating, setCreating] = useState(S.phase === "criar"), [code, setCode] = useState(""), [password, setPassword] = useState(""), [problem, setProblem] = useState(""), [busy, setBusy] = useState(false);
  return html`<main class="cover petrol"><div class="col" style=${{ justifyContent: "center", maxWidth: "440px", paddingTop: "40px", paddingBottom: "40px" }}>
    <img src="/icon-180.png" width="64" height="64" alt="" style=${{ borderRadius: "16px", marginBottom: "24px" }} />
    <h1 class="t1">${creating ? "Crie sua senha" : "Lastro"}</h1><p class="soft" style=${{ margin: "10px 0 24px" }}>${creating ? "O código de início vale uma vez só. Depois você entra com a senha." : "Entre com a sua senha."}</p>
    <form class="stack" onSubmit=${async (e) => {
      e.preventDefault();
      setBusy(true);
      setProblem("");
      try {
        await api("POST", creating ? "/api/criar" : "/api/entrar", { code, password });
        await enter();
      } catch (x) {
        setProblem(x.message);
        setBusy(false);
      }
    }}><input class="sr" type="text" name="username" autocomplete="username" value="Lastro" tabindex="-1" aria-hidden="true" readonly />
      ${creating && html`<${Field} label=${html`<span class="soft">Código de início</span>`} autocapitalize="characters" spellcheck=${false} value=${code} onInput=${setCode} />`}
      <${Field} label=${html`<span class="soft">${creating ? "Senha, com 10 caracteres ou mais" : "Senha"}</span>`} type="password" autocomplete=${creating ? "new-password" : "current-password"} value=${password} onInput=${setPassword} />
      <div style=${{ "--red": "var(--orange-soft)" }}><${Problem} text=${problem} /></div>
      <button class="big orange" disabled=${busy || !password || creating && (!code || password.length < 10)}>${creating ? "Criar e entrar" : "Entrar"}</button></form>
    ${S.canCreate && S.ready && html`<button class="big plain" onClick=${() => { setCreating(!creating); setProblem(""); }}>${creating ? "Já tenho senha" : "Tenho um código novo"}</button>`}
    ${!creating && !S.canCreate && html`<p class="small" style=${{ marginTop: "20px" }}>Esqueceu a senha? Troque a variável LASTRO_CODE no Railway e volte aqui com o código novo.</p>`}
  </div></main>`;
}

// MARK: Primeiros passos

/** Um mês de exemplo: o salário cai e o saldo desce até o próximo. */
const MONTH = [92, 78, 64, 60, 55, 52, 49, 47, 43, 41, 38, 36, 33, 31, 29, 27, 26, 24, 22, 20, 19, 17, 15, 14, 12, 11, 9, 8].map((v) => v * 100_000);

function Welcome({ next }) {
  const [day, setDay] = useState(still() ? 14 : 1);
  useEffect(() => {
    if (day >= 14) return undefined;
    const id = setTimeout(() => setDay(day + 1), 95);
    return () => clearTimeout(id);
  }, [day]);
  const take = (f) => {
    change(null, (d) => {
      if (!f.data) return void addStatement(d, f.entries, { balance: f.balance });
      for (const k of Object.keys(d)) delete d[k];
      Object.assign(d, f.data);
      d.settings.onboarded = false;
      return undefined;
    });
    say(`${S.data.transactions.length} lançamentos no lugar`);
    next();
  };
  return html`<div class="col" style=${{ justifyContent: "center", paddingTop: "32px", paddingBottom: "32px" }}><p class="strong soft">Pode gastar hoje</p><${Hero} value=${14_200 - day * 262} />
    <div style=${{ marginTop: "20px" }}><${Strip} values=${MONTH.slice(0, day)} days=${28} /><div class="ends"><span>Salário</span><span>Próximo</span></div></div>
    <h1 class="t1 late" style=${{ fontSize: "36px", marginTop: "32px" }} tabindex="-1">Um número por dia, até o próximo salário</h1><p class="soft late" style=${{ margin: "12px 0 28px" }}>O Lastro lê seu banco, separa as contas e diz quanto sobra pra hoje.</p>
    <div class="stack late"><${FilePicker} onFile=${take}>${(open) => html`<button class="big orange" onClick=${open}>Abrir meu arquivo de início</button>`}<//><button class="big plain" onClick=${next}>Começar do zero</button></div></div>`;
}

const Head = ({ title, sub }) => html`<h1 class="t1" style=${{ fontSize: "28px" }} tabindex="-1">${title}</h1><p class="soft" style=${{ margin: "8px 0 20px" }}>${sub}</p>`;
/** O conteúdo de um passo com o botão preso embaixo. */
const Step = ({ title, sub, foot, children }) => html`<div class="col" style=${{ paddingTop: "14px", paddingBottom: "28px" }}><${Head} title=${title} sub=${sub} />${children}</div><div class="foot"><div class="col">${foot}</div></div>`;
const Next = ({ onClick, quiet, disabled, children = "Continuar" }) => html`<button class=${`big${quiet ? " quiet" : ""}`} disabled=${disabled} onClick=${onClick}>${children}</button>`;

function Salary({ next }) {
  const [name, setName] = useState(""), [value, setValue] = useState(""), [when, setWhen] = useState(rule.businessDay(5)), who = name.trim();
  if (S.data.incomes.length) {
    const c = S.engine.next;
    return html`<${Step} title="É isso que entra?" sub=${`Seu mês começa quando cai o ${anchor()?.name ?? "salário"}. O próximo é ${full(c.start).toLowerCase()}.`} foot=${html`<${Next} onClick=${next}>Está certo<//>`}><${IncomeList} cycle=${c} /><//>`;
  }
  return html`<${Step} title="Quando cai seu salário?" sub="Seu mês começa nesse dia, não no dia 1º. É a data que manda no resto." foot=${html`<${Next} disabled=${!who || !(money(value) > 0)} onClick=${() => {
      const id = newId();
      change(null, (d) => {
        d.incomes = [{ id, name: `Salário ${who}`, amount: money(value), rule: when, matchers: [who], tolerance: 40, enabled: true, extras: {} }];
        d.settings.anchorIncomeId = id;
      });
    }} />`}><div class="stack wide"><${Field} label="Quem paga" placeholder="Nome da empresa" value=${name} onInput=${setName} /><${MoneyField} label="Quanto cai, em R$" value=${value} onInput=${setValue} /><${RulePicker} value=${when} onChange=${setWhen} /></div><//>`;
}

const COMMON = [["Aluguel", "casa"], ["Condomínio", "casa"], ["Luz", "casa"], ["Água", "casa"], ["Gás", "casa"], ["Internet", "casa"], ["Celular", "casa"], ["Escola", "familia"], ["Plano de saúde", "saude"], ["Academia", "saude"], ["Empréstimo", "dividas"], ["Financiamento", "dividas"]];

function Fixed({ next }) {
  const { bills, transactions } = S.data, none = !bills.length;
  return html`<${Step} title=${none ? "O que você paga todo mês?" : "Estas contas estão certas?"} sub=${none ? "Toque nas que você tem. O valor você põe depois de tocar." : "Eu separo esse dinheiro antes de dizer quanto dá pra gastar."}
      foot=${html`<${Next} quiet=${none} onClick=${next}>${none ? "Pular por enquanto" : "Continuar"}<//>`}>
    ${!transactions.length && html`<div class="chips" style=${{ marginBottom: "18px" }}>${COMMON.filter((x) => !bills.some((b) => b.name === x[0])).map(([name, category]) => html`<${Chip} key=${name} onClick=${() => change(null, (d) => {
      d.bills.push({ id: newId(), name, category, amount: 0, matchers: [], marks: {}, ...(anchor() && { incomeId: anchor().id }) });
    })}>+ ${name}<//>`)}</div>`}
    ${bills.some((b) => !b.amount) && html`<p class="strong small" style=${{ color: "var(--orange-text)", marginBottom: "8px" }}>Toque em cada uma pra pôr o valor.</p>`}<${BillList} cycle=${S.engine.next} /><//>`;
}

function Daily({ next }) {
  const e = S.engine, { left } = e.forecast(e.next);
  return html`<${Step} title="Quanto vai pro dia a dia?" sub=${e.flexAverage > 0 ? `Você gasta ${brl0(e.flexAverage)} por mês, em média. Os limites valem a partir de ${long(e.next.start)}.` : "Mercado, delivery, transporte e saídas. Dá pra mudar quando quiser."}
    foot=${html`<div class="pair" style=${{ border: 0 }}><span class="soft">Sobra em ${e.next.name}</span><b class=${`t2${left < 0 ? " red" : ""}`}><${Rolling} value=${left} /></b></div><${Next} onClick=${next} />`}><${LimitsEditor} /><//>`;
}

const Alerts = ({ next }) => html`<${Step} title="Gastos na hora, de graça" sub="O aviso do banco chega no iPhone e o Lastro anota em segundos." foot=${html`<${Next} onClick=${next} /><button class="big plain" onClick=${next}>Faço isso depois</button>`}><${NoticeGuide} /><//>`;
const Bank = ({ next }) => html`<${Step} title="Ligue o Meu Pluggy" sub="Algumas vezes por dia ele lê seus bancos, confirma os avisos e completa o que faltou." foot=${!S.server.pluggy && html`<button class="big plain" onClick=${next}>Faço isso depois</button>`}><${PluggyForm} done=${next} /><//>`;

function Done() {
  const e = S.engine, n = e.questions.length, money = S.data.accounts.length > 0, [value, setValue] = useState(0);
  useEffect(() => { setValue(e.safe.perDay); }, []);
  return html`<div class="col" style=${{ justifyContent: "center" }}><span class="seal orange"><${Icon} name="certo" size="34" /></span>
    ${money ? html`<h1 class="strong soft" style=${{ font: "600 17px/1.4 Texto", marginTop: "26px" }} tabindex="-1">Hoje dá pra gastar</h1><${Hero} value=${value} />` : html`<h1 class="t1" style=${{ fontSize: "40px", marginTop: "26px" }} tabindex="-1">Tudo pronto</h1>`}
    <p class="soft late" style=${{ margin: "12px 0 32px" }}>${n === 0 ? "Assim que o primeiro gasto chegar, ele aparece aqui." : n === 1 ? "Tenho 1 pergunta rápida pra deixar tudo certo." : `Tenho ${n} perguntas rápidas pra deixar tudo certo.`}</p>
    <button class="big white" onClick=${() => { change(null, (d) => { d.settings.onboarded = true; }); go("hoje"); }}>Começar</button></div>`;
}

const STEPS = [Welcome, Salary, Fixed, Daily, Alerts, Bank, Done];

export function Onboarding() {
  // Quem já tem dados e parou no meio continua de onde faz sentido.
  const [step, setStep] = useState(() => (S.data.incomes.length || S.data.transactions.length ? 1 : 0)), [back, setBack] = useState(false), box = useRef(null), Now = STEPS[step], dark = step === 0 || step === STEPS.length - 1;
  const move = (by) => { setBack(by < 0); setStep(step + by); };
  useEffect(() => {
    box.current.scrollTo(0, 0);
    box.current.querySelector("h1")?.focus({ preventScroll: true });
  }, [step]);
  return html`<main class=${`cover${dark ? " petrol" : ""}`} ref=${box}>${!dark && html`<${StepBar} step=${step - 1} count=${5} onBack=${() => move(-1)} />`}
    <div key=${step} class=${`slide${back ? " back" : ""}`} style=${{ flex: 1, display: "flex", flexDirection: "column" }}><${Now} next=${() => move(1)} /></div></main>`;
}
