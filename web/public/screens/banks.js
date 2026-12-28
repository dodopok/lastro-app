// Gastos na hora, bancos, Meu Pluggy e ajustes.
import { mergeData, brl, brl0, identify, long, ofxBalance, parseCSV, parseNotice, parseOFX, readData, unlinkedCards, dayOf, ymd } from "../kit.js";
import { S, api, anchor, catName, change, copy, go, openSheet, partnerName, pull, redraw, say } from "../state.js";
import { ActionRow, AddRow, Block, Field, Icon, Lines, NavRow, Page, Problem, SwitchRow, Tile, html, useEffect, useRef, useState } from "../ui.js";

const WHEN = new Intl.DateTimeFormat("pt-BR", { timeZone: "America/Sao_Paulo", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" });
const when = (s) => WHEN.format(new Date(s));
const news = (n) => (!n ? "Tudo em dia. Nada novo nos bancos" : n === 1 ? "1 lançamento novo" : `${n} lançamentos novos`);

async function sync() {
  if (S.syncing) return;
  S.syncing = true;
  redraw();
  try {
    const { result, ...server } = await api("POST", "/api/sync");
    S.server = server;
    await pull();
    say(result.error ?? news(result.added));
  } catch (e) {
    say(e.message);
  } finally {
    S.syncing = false;
    redraw();
  }
}

// MARK: Gastos na hora

export function NoticeGuide() {
  const [text, setText] = useState("Compra aprovada no débito: R$ 72,57 em IFD*CANTINA DA PRACA"), [read, setRead] = useState(null), [token, setToken] = useState(null), [busy, setBusy] = useState(false);
  const url = `${location.origin}/api/aviso`, hit = read && identify(read.party), cat = hit ? hit.category ?? (read.kind === "pixRecebido" ? "renda" : "pessoas") : "delivery";
  const create = async () => {
    setBusy(true);
    try {
      const { token: t } = await api("POST", "/api/chave-avisos");
      setToken(t);
      S.server = { ...S.server, notices: true };
    } catch (e) { say(e.message); }
    setBusy(false);
  };
  const Code = ({ children, name }) => html`<div class="code"><span class="mono">${children}</span><button type="button" class="round" aria-label=${`Copiar ${name}`} onClick=${() => copy(children, `${name}: copiado`)}><${Icon} name="copiar" /></button></div>`;
  return html`<div class="stack wide narrow">
    <div class="sample" key=${read ? read.amount : "exemplo"}><small>${read ? "Eu li assim" : "Exemplo de aviso do banco"}</small><p class="strong">${read ? text : "Compra de R$ 72,57 no débito, iFood"}</p>
      <div class="row"><${Tile} icon=${cat} /><${Lines} title=${hit?.title || "iFood"} sub=${`Anotado em ${catName(cat)}`} /><span class="amount">${brl(read?.amount ?? 7257)}</span></div></div>
    <ol class="steps" style=${{ margin: 0, padding: 0 }}>
      <li><h3>Ligue os avisos do banco</h3><p>No app do banco, ative os avisos de compra no débito e de Pix.</p></li>
      <li><h3>Crie a chave dos avisos</h3><p>Ela só serve pra anotar gastos. Não abre nem mostra os seus dados.</p>
        ${token ? html`<${Code} name="Endereço">${url}<//><${Code} name="Chave">${`Bearer ${token}`}<//><p>A chave aparece só agora. Copie antes de sair daqui.</p>`
          : html`<button class="big quiet" disabled=${busy} onClick=${create}><${Icon} name="chave" />${S.server.notices ? "Criar outra chave" : "Criar a chave"}</button>${S.server.notices && html`<p>Já existe uma. Criar outra desliga a antiga.</p>`}`}</li>
      <li><h3>Crie a automação no iPhone</h3><ul><li>No Atalhos, toque em Automação e no +.</li><li>Escolha <b>Notificação</b> e o app do seu banco.</li><li>Marque <b>Executar Imediatamente</b>.</li>
        <li>Adicione a ação <b>Obter Conteúdo de URL</b> e cole o endereço.</li><li>Em Método, escolha <b>POST</b>. Em Cabeçalhos, crie <b>Authorization</b> e cole a chave.</li>
        <li>Em Corpo, escolha <b>JSON</b> e crie dois textos: <b>titulo</b>, com o título da notificação, e <b>texto</b>, com o corpo dela.</li></ul><p>O gatilho Notificação existe a partir do iOS 27.</p></li>
      <li><h3>Compras por aproximação</h3><p>Se os cartões estão na Carteira do iPhone, crie outra automação com o gatilho <b>Carteira</b> e a mesma ação. No JSON, use <b>valor</b>, <b>loja</b> e <b>cartao</b>.</p></li>
    </ol>
    <form class="stack" onSubmit=${(e) => { e.preventDefault(); const n = parseNotice(text); setRead(n); if (!n) say("Não achei uma compra nem um Pix nesse texto"); }}><h2 class="t2">Testar com um aviso</h2><p class="soft">Cole um aviso do seu banco e veja o que eu entendo. Nada é gravado.</p>
      <${Field} area label="Texto do aviso" value=${text} onInput=${setText} /><button class="big quiet">Testar</button></form></div>`;
}

const OUTCOME = { anotado: ["certo", "Anotado"], repetido: ["igual", "Já estava aqui"], ignorado: ["menos", "Não era gasto"] };

export const Notices = () => html`<${Page} title="Gastos na hora" lead="O banco avisa no iPhone e o Lastro anota em segundos. É de graça.">
  <${Block} top="20"><${NoticeGuide} /><//>
  ${S.data.notices.length > 0 && html`<${Block} title="Últimos avisos"><div class="narrow">${S.data.notices.slice(0, 8).map((n) => html`<div class="row" key=${n.id}><span class="muted"><${Icon} name=${OUTCOME[n.outcome][0]} /></span><${Lines} title=${n.text} sub=${`${OUTCOME[n.outcome][1]}, ${when(n.at)}`} /></div>`)}</div><//>`}
  <${Block} title="Se um aviso falhar" note="O Meu Pluggy confere tudo depois. Ele completa o que faltou e não repete o que já entrou." /><//>`;

// MARK: Bancos e regras

function linkCard(a, id) {
  change("Cartão ligado", (d) => {
    const c = d.cards.find((x) => x.id === id), days = { ...(a.closingDay && { closingDay: a.closingDay }), ...(a.dueDay && { dueDay: a.dueDay }) };
    if (c) Object.assign(c, { accountId: a.id }, days); else d.cards.push({ id: crypto.randomUUID().toUpperCase(), name: a.name, matchers: [], accountId: a.id, ...days });
  }, { undo: false });
  setTimeout(sync, 1500);
}

export function Banks() {
  const d = S.data, p = S.server.pluggy, loose = unlinkedCards(d);
  const bank = (id, name, sub, on) => html`<div class="row" key=${id}><${Tile} letter=${name.slice(0, 1)} /><${Lines} title=${name} sub=${sub} /><span class="small strong" style=${{ color: on ? "var(--green)" : "var(--orange-text)" }}>${on ? "Ligado" : "Falta"}</span></div>`;
  return html`<${Page} title="Bancos e regras"><div class="grid"><div>
    <${Block} title="Como atualiza" top="16"><${NavRow} icon="avisos" title="Na hora" sub="Avisos do banco no iPhone" onClick=${() => go("avisos")} />
      <${NavRow} icon="sincronizar" title="Algumas vezes por dia" sub=${!p ? "Ligue o Meu Pluggy" : p.at ? `Lido em ${when(p.at)}` : "Ainda não leu nada"} onClick=${() => go("conectar")} />
      ${p && html`<button class="big quiet" style=${{ marginTop: "12px" }} disabled=${S.syncing} onClick=${sync}><${Icon} name="sincronizar" spin=${S.syncing} />${S.syncing ? "Buscando nos bancos…" : "Atualizar agora"}</button>`}
      <div style=${{ marginTop: "10px" }}><${Problem} text=${p?.error} /></div><//>
    ${loose.length > 0 && html`<${Block} title="Que cartão é este?" note="O Meu Pluggy trouxe estes cartões. Diga qual é qual pra eu ler as compras.">${loose.map((a) => html`<label class="field" key=${a.id} style=${{ marginBottom: "14px" }}>${a.name}
      <select value="" onChange=${(e) => e.currentTarget.value && linkCard(a, e.currentTarget.value === "novo" ? null : e.currentTarget.value)}><option value="">Escolher</option>${d.cards.filter((c) => !c.accountId).map((c) => html`<option key=${c.id} value=${c.id}>${c.name}</option>`)}<option value="novo">É um cartão novo</option></select></label>`)}<//>`}
    <${Block} title="Contas e cartões">${d.accounts.filter((a) => a.kind === "conta").map((a) => bank(a.id, a.name, `Saldo${a.itemId ? "" : " do arquivo"}: ${brl(a.balance)}`, !!a.itemId))}
      ${d.cards.map((c) => bank(c.id, c.name, c.accountId ? "Cartão, lido pelo Meu Pluggy" : "Cartão, sem leitura automática", !!c.accountId))}<${AddRow} title=${p ? "Ligar outro banco" : "Ligar pelo Meu Pluggy"} onClick=${() => go("conectar")} />
      ${p && html`<${NavRow} icon="chave" title="Cartões de outra pessoa" sub=${S.server.par ? "Chaves ligadas" : "Com as chaves dela no Meu Pluggy"} onClick=${() => go("chaves-par")} />`}<//></div>
    <div><${Block} title="O que eu aprendi" top="16" note=${d.rules.length ? null : "Quando você marcar \"fazer igual da próxima vez\", a regra aparece aqui."}>${d.rules.map((r) => html`<div class="row" key=${r.id}><span style=${{ flex: 1 }}>${r.text}</span>
      <button class="round" aria-label=${`Esquecer a regra: ${r.text}`} onClick=${() => change("Regra esquecida", (x) => { x.rules = x.rules.filter((y) => y.id !== r.id); })}><${Icon} name="fechar" size="18" /></button></div>`)}<//>
    ${p && html`<${Block} top="20">${d.items.filter((i) => i.consentExpiresAt && i.consentExpiresAt < "2100").map((i) => { const day = dayOf(new Date(i.consentExpiresAt)); return html`<p class="small muted" key=${i.id}>${i.name}: autorização até ${long(day)} de ${ymd(day)[0]}</p>`; })}
      <button class="big danger" onClick=${() => openSheet("confirmar", { id: "desligar", title: "Desligar o Meu Pluggy?", text: "Os lançamentos ficam. Só param de chegar novos.", action: "Desligar", async run() {
        S.server = await api("DELETE", "/api/pluggy");
        await pull();
        say("Meu Pluggy desligado");
      } })}>Desligar o Meu Pluggy</button><//>`}</div></div><//>`;
}

// MARK: Meu Pluggy

/** Com `par`, são as chaves da outra pessoa do casal. */
export function PluggyForm({ done, par = false }) {
  const p = par ? S.server.par : S.server.pluggy, [id, setId] = useState(p?.clientId ?? ""), [secret, setSecret] = useState(""), [items, setItems] = useState(p?.items.join("\n") ?? "");
  const [busy, setBusy] = useState(false), [problem, setProblem] = useState(""), [finished, setFinished] = useState(false), e = S.engine;
  const ids = items.split(/[\s,;]+/).filter(Boolean), same = p && id.trim() === p.clientId;
  if (finished) {
    const figure = (n, text) => html`<div class="row"><span class="t1" style=${{ minWidth: "62px", fontSize: "44px" }}>${n}</span><b>${text}</b></div>`;
    return html`<div class="narrow stack wide slide"><h2 class="t1">Bancos ligados</h2><div>${figure(e.understood, "entendi sozinho neste mês")}${figure(e.questions.length, "precisam de você")}${figure(unlinkedCards(S.data).length, "cartões pra identificar em Bancos")}</div><button class="big" onClick=${done}>Continuar</button></div>`;
  }
  return html`<form class="narrow stack wide" onSubmit=${async (ev) => {
      ev.preventDefault();
      setBusy(true);
      setProblem("");
      try {
        const { result, ...server } = await api("POST", "/api/pluggy", { clientId: id, clientSecret: secret, items: ids, ...(par && { par: true }) });
        S.server = server;
        await pull();
        setFinished(true);
        if (result.error) say(result.error);
      } catch (x) { setProblem(x.message); }
      setBusy(false);
    }}><ol class="steps" style=${{ margin: 0, padding: 0 }}>
      <li><h3>${par ? "A outra pessoa conecta os bancos" : "Conecte seus bancos lá"}</h3><p>${par ? "No site do Meu Pluggy, ela cria a conta com o CPF dela e autoriza cada banco." : "No site do Meu Pluggy, entre e autorize cada banco. Cartão de outra pessoa entra pelas chaves dela, em Bancos e regras."}</p><a class="big quiet" href="https://meu.pluggy.ai" target="_blank" rel="noopener noreferrer">Abrir o Meu Pluggy<${Icon} name="fora" /></a></li>
      <li><h3>Ligue o Acesso à API</h3><p>No menu Acesso à API, ative e escolha quais bancos o Lastro pode ler.</p></li>
      <li><h3>Cole os códigos aqui</h3><div class="stack"><${Field} label="Client ID" placeholder="Código do Meu Pluggy" spellcheck=${false} value=${id} onInput=${setId} />
        <${Field} label="Client Secret" type="password" autocomplete="new-password" placeholder=${same ? "Já guardado. Preencha só se mudou" : "Código secreto"} value=${secret} onInput=${setSecret} />
        <${Field} area label="IDs dos bancos" placeholder="Cole todos, um por linha" spellcheck=${false} value=${items} onInput=${setItems} /></div></li></ol>
    <${Problem} text=${problem} /><button class="big" disabled=${busy || !id.trim() || !(secret.trim() || same) || !ids.length}>${busy && html`<${Icon} name="sincronizar" spin />`}${busy ? "Lendo os bancos…" : "Ligar"}</button>
    <p class="small muted">Os códigos ficam criptografados no seu servidor. O Lastro só lê: não vê sua senha do banco e não move dinheiro.</p></form>`;
}

export const Connect = () => html`<${Page} title="Ligar o Meu Pluggy" lead="Você faz isso uma vez. Depois os gastos chegam sozinhos, todo dia." up="bancos"><${Block} top="24"><${PluggyForm} done=${() => go("bancos")} /><//><//>`;

export function ConnectPartner() {
  const off = () => openSheet("confirmar", { id: "desligar-par", title: "Desligar as chaves da outra pessoa?", text: "Os lançamentos ficam. Só param de chegar novos.", action: "Desligar", async run() {
    S.server = await api("DELETE", "/api/pluggy?par=1");
    await pull();
    say("Chaves desligadas");
    go("bancos");
  } });
  return html`<${Page} title="Chaves de outra pessoa" lead="Pra ler os cartões de quem divide as contas com você." up="bancos"><${Block} top="20"><div class="tip narrow"><b>Antes de ligar</b><p class="small">Só ligue com a autorização dela. As regras do plano grátis do Pluggy falam dos próprios dados, então confirme com eles que os cartões dela podem aparecer aqui.</p><p class="small">Daqui entram só os cartões. A conta e o saldo dela ficam de fora.</p></div><//>
    <${Block} top="24"><${PluggyForm} par done=${() => go("bancos")} />${S.server.par && html`<button class="big danger" onClick=${off}>Desligar</button>`}<//><//>`;
}

// MARK: Arquivos

/** Lê um arquivo do Lastro, OFX ou CSV sem mudar nada ainda. */
export async function readFile(file) {
  const raw = await file.arrayBuffer();
  let text = new TextDecoder().decode(raw);
  // Banco antigo ainda exporta em Latin-1.
  if (text.includes("\uFFFD")) text = new TextDecoder("windows-1252").decode(raw);
  let data = null;
  try {
    const raw = JSON.parse(text);
    data = readData(raw.ajustes ? raw.data : raw);
    // Um arquivo de ajustes muda só o que é diferente entre `base` e `data`. O resto fica como está aqui.
    if (data && raw.ajustes && S.data.settings.onboarded) return { data, patch: { base: readData(raw.base), notes: raw.ajustes } };
  } catch { /* não é JSON */ }
  if (data && (data.transactions.length || data.bills.length || data.incomes.length)) return { data };
  const ofx = text.includes("<STMTTRN>"), entries = ofx ? parseOFX(text) : parseCSV(text);
  if (!entries.length) throw new Error("Não achei lançamentos nesse arquivo. Aceito o arquivo do Lastro, OFX e CSV.");
  return { id: file.name + file.lastModified, name: file.name, entries, balance: ofx ? ofxBalance(text) : null };
}

/** Um seletor de arquivo escondido. `open` vem pelo filho. */
export function FilePicker({ onFile, children }) {
  const input = useRef(null);
  return html`${children(() => input.current.click())}<input ref=${input} type="file" hidden accept=".json,.ofx,.csv,.txt,application/json,text/csv" onChange=${async (e) => {
    const el = e.currentTarget, f = el.files[0];
    if (!f) return;
    try { onFile(await readFile(f)); } catch (x) { say(x.message); }
    el.value = "";
  }} />`;
}

function exportAll() {
  const a = document.createElement("a"), url = URL.createObjectURL(new Blob([JSON.stringify(S.data, null, 2)], { type: "application/json" }));
  a.href = url;
  a.download = `Lastro ${S.engine.today}.json`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

// MARK: Ajustes

const DEVICE = { web: "Navegador", app: "App do iPhone", aviso: "Avisos pelo Atalhos", fatura: "Faturas do Gmail" };

function Devices() {
  const [list, setList] = useState([]), load = () => api("GET", "/api/aparelhos").then((r) => setList(r.list), (e) => say(e.message));
  useEffect(() => { load(); }, []);
  return html`${list.map((s) => html`<div class="row" key=${s.id}><${Tile} icon=${s.kind === "web" ? "servicos" : s.kind === "app" ? "celular" : "avisos"} /><${Lines} title=${s.kind === "app" ? s.name : DEVICE[s.kind]} sub=${s.me ? "Este aqui" : `Visto em ${when(s.seen)}`} />
    ${!s.me && html`<button class="link" onClick=${() => api("DELETE", `/api/aparelhos?id=${s.id}`).then(load, (e) => say(e.message))}>Tirar</button>`}</div>`)}`;
}

function Password() {
  const [open, setOpen] = useState(false), [old, setOld] = useState(""), [fresh, setFresh] = useState(""), [problem, setProblem] = useState("");
  if (!open) return html`<${ActionRow} icon="chave" title="Trocar a senha" sub="Tira os outros aparelhos" onClick=${() => setOpen(true)} />`;
  return html`<form class="stack slide" style=${{ padding: "16px 0" }} onSubmit=${async (e) => {
      e.preventDefault();
      try {
        await api("POST", "/api/senha", { old, password: fresh });
        setOpen(false);
        say("Senha trocada");
      } catch (x) { setProblem(x.message); }
    }}><${Field} label="Senha de agora" type="password" autocomplete="current-password" value=${old} onInput=${setOld} /><${Field} label="Senha nova, com 10 caracteres ou mais" type="password" autocomplete="new-password" value=${fresh} onInput=${setFresh} />
    <${Problem} text=${problem} /><button class="big quiet" disabled=${!old || fresh.length < 10}>Trocar</button></form>`;
}

/** Avisos no celular. No iPhone, só funciona com o Lastro na Tela de Início. */
function Push() {
  const [on, setOn] = useState(null), [busy, setBusy] = useState(false), works = "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
  useEffect(() => { if (works) api("GET", "/api/push").then((r) => setOn(r), () => {}); }, []);
  if (!works) {
    const phone = /iPhone|iPad/.test(navigator.userAgent);
    return html`<div class="tip" style=${{ marginTop: "12px" }}><b>${phone ? "Ponha o Lastro na Tela de Início" : "Este navegador não recebe avisos"}</b><p class="small">${phone ? "No Safari, toque em Compartilhar e em Adicionar à Tela de Início. Abra por esse ícone, entre com a sua senha e volte aqui pra ligar os avisos." : "Abra o Lastro no iPhone ou em outro navegador pra ligar."}</p></div>`;
  }
  const flip = async (want) => {
    setBusy(true);
    try {
      if (want) {
        // A permissão precisa sair direto do toque.
        if (await Notification.requestPermission() !== "granted") throw new Error("Os avisos do Lastro estão bloqueados. Libere nos Ajustes do aparelho.");
        await navigator.serviceWorker.register("/sw.js");
        const place = await navigator.serviceWorker.ready, old = await place.pushManager.getSubscription();
        const subscription = old ?? await place.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: on.key });
        await api("POST", "/api/push", { subscription: subscription.toJSON() });
      } else {
        await api("DELETE", "/api/push");
        await (await (await navigator.serviceWorker.getRegistration())?.pushManager.getSubscription())?.unsubscribe();
      }
      setOn({ ...on, on: want });
      say(want ? "Avisos ligados neste aparelho" : "Avisos desligados");
    } catch (e) { say(e.message); } finally { setBusy(false); }
  };
  return html`<${SwitchRow} title="Avisar neste aparelho" sub=${busy ? "Só um instante" : "Conta vencendo, salário, limite e resumo da semana"} on=${on?.on} onChange=${(v) => !busy && on && flip(v)} />`;
}

export function Settings() {
  const e = S.engine, d = S.data;
  const adjust = ({ data, patch }) => openSheet("confirmar", { id: "ajustes", title: "Aplicar estes ajustes?", action: "Aplicar", calm: true, text: "O resto dos seus dados fica como está.", list: patch.notes,
    run: () => change("Ajustes aplicados", (x) => { const y = mergeData(patch.base, data, x); for (const k of Object.keys(x)) delete x[k]; Object.assign(x, y); }) });
  const take = (f) => (f.patch ? adjust(f) : !f.data ? openSheet("arquivo", f) : openSheet("confirmar", { id: "trocar", title: "Trocar tudo por este arquivo?", action: "Trocar",
    text: `Ele tem ${f.data.transactions.length} lançamentos e ${f.data.bills.length} contas. O que está aqui agora sai.`, run: () => change("Dados trocados", (x) => { for (const k of Object.keys(x)) delete x[k]; Object.assign(x, f.data); x.settings.onboarded = true; }) }));
  return html`<${Page} title="Ajustes"><div class="grid"><div><${Block} title="Seu dinheiro" top="16">
      <${NavRow} icon="renda" title="Entradas" sub=${`${brl0(e.income(e.next))} em ${e.next.name}`} onClick=${() => go("entradas")} />
      <${NavRow} icon="contas" title="Contas fixas" sub=${`${d.bills.length} contas, ${brl0(e.forecast(e.next).bills)} em ${e.next.name}`} onClick=${() => go("contas")} />
      <${NavRow} icon="limites" title="Limites do dia a dia" sub=${e.limitsTotal > 0 ? `${brl0(e.limitsTotal)} por mês` : "Ainda sem limite"} onClick=${() => go("limites")} />
      <${NavRow} icon="parceiro" title=${d.partner ? partnerName() : "Dividir com alguém"} sub="Mesada, faturas e Pix em casal" onClick=${() => (d.partner ? go("parceiro") : openSheet("parceiro"))} />
      <${NavRow} icon="fatura" title="Cartões e dívidas" sub=${d.cards.length === 1 ? "1 cartão" : `${d.cards.length} cartões`} onClick=${() => go("cartoes")} />
      ${d.incomes.length > 0 && html`<label class="row"><${Tile} icon="calendario" /><${Lines} title="O mês começa com" /><span class="field" style=${{ flex: "0 1 190px" }}><select value=${anchor()?.id} onChange=${(ev) => { const id = ev.currentTarget.value; change(null, (x) => { x.settings.anchorIncomeId = id; }); }}>${d.incomes.map((i) => html`<option key=${i.id} value=${i.id}>${i.name}</option>`)}</select></span></label>`}<//>
    <${Block} title="Bancos"><${NavRow} icon="avisos" title="Gastos na hora" sub="Avisos do banco no iPhone" onClick=${() => go("avisos")} /><${NavRow} icon="fatura" title="Faturas e recibos por e-mail" sub=${S.server.mail ? "Ligado" : "O código de cada conta e as suas assinaturas"} onClick=${() => go("faturas")} /><${NavRow} icon="bancos" title="Bancos e regras" sub=${d.rules.length === 1 ? "1 regra aprendida" : `${d.rules.length} regras aprendidas`} onClick=${() => go("bancos")} /><//></div>
    <div><${Block} title="Avisos" top="16"><${Push} />
      <${SwitchRow} title="Lembretes" sub="Conferir à noite, preparar o mês e resumo de segunda" on=${d.settings.reminder} onChange=${(on) => change(null, (x) => { x.settings.reminder = on; })} />
      <${SwitchRow} title="Limites" sub="Quando uma categoria vai acabar ou passou" on=${d.settings.limitAlert} onChange=${(on) => change(null, (x) => { x.settings.limitAlert = on; })} /><//>
    <${Block} title="Quem entra"><${Devices} /><${Password} /><${ActionRow} icon="sair" title="Sair deste navegador" onClick=${async () => { await api("POST", "/api/sair").catch(() => {}); location.replace("/"); }} /><//>
    <${Block} title="Seus dados"><${FilePicker} onFile=${take}>${(open) => html`<${ActionRow} icon="baixar" title="Importar extrato, fatura ou dados" sub="Arquivo do Lastro, OFX ou CSV" onClick=${open} />`}<//>
      <${ActionRow} icon="subir" title="Exportar tudo" sub="Uma cópia pra você guardar" onClick=${exportAll} />
      <${ActionRow} danger icon="lixo" title="Apagar tudo e recomeçar" onClick=${() => openSheet("confirmar", { id: "apagar", title: "Apagar tudo?", password: true, action: "Apagar tudo",
        text: "Lançamentos, contas, limites e os códigos do Meu Pluggy saem do servidor. Não dá pra desfazer. Exporte antes se quiser guardar.", async run(password) {
          await api("DELETE", "/api/tudo", { password });
          location.replace("/");
        } })} />
      <p class="small muted" style=${{ marginTop: "16px" }}>Seus dados ficam criptografados no seu servidor do Railway e só abrem com a sua senha. O Face ID fica nos Ajustes do app do iPhone.</p><//></div></div><//>`;
}
