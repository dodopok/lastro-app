// Faturas e recibos por e-mail: o passo a passo do script do Gmail e as faturas que ainda não têm conta.
import { brl, long } from "../kit.js";
import { MANIFEST, VIVO, isEmail, makeScript } from "../gmail-script.js";
import { S, api, copy, go, openSheet, pull, redraw, say } from "../state.js";
import { Block, Field, Icon, Lines, NavRow, Page, Problem, SwitchRow, Tile, html, useState } from "../ui.js";

const WHEN = new Intl.DateTimeFormat("pt-BR", { timeZone: "America/Sao_Paulo", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" });
/** Ele roda de hora em hora. Um dia inteiro sem notícia é porque parou. */
const stopped = (m) => m?.at && Date.now() - Date.parse(m.at) > 86_400_000;

const DOUBT = {
  recebedor: (f) => `Cuidado: antes o Pix ia pra ${f.was}, e agora vai pra ${f.payee}. Confira no site antes de pagar.`,
  remetente: () => "O Gmail não confirmou quem mandou este e-mail. Confira no site antes de pagar.",
};

async function link(f, billId) {
  try {
    S.server = await api("POST", "/api/fatura/ligar", { id: f.id, billId });
    await pull();
    say(billId ? "Pronto. As próximas já chegam na conta certa" : "Fatura descartada");
  } catch (e) { say(e.message); }
  redraw();
}

/** Faturas que chegaram e ainda não têm conta. */
export const Loose = ({ list }) => html`<${Block} title="De que conta é?" note="Diga uma vez. As próximas do mesmo número eu já ligo sozinho.">${list.map((f) => html`<div key=${f.id} class="stack" style=${{ padding: "12px 0" }}>
  <div class="row" style=${{ border: 0, padding: 0 }}><${Tile} icon="fatura" /><${Lines} title=${f.payee || f.from} sub=${`Vence em ${long(f.due)}${f.number ? `, número ${f.number}` : ""}`} /><span class="amount">${brl(f.amount)}</span></div>
  <${Problem} text=${DOUBT[f.doubt]?.(f)} />
  <label class="field">Conta<select value="" onChange=${(e) => e.currentTarget.value && link(f, e.currentTarget.value === "-" ? null : e.currentTarget.value)}><option value="">Escolher</option>${S.data.bills.filter((b) => !b.cardId).map((b) => html`<option key=${b.id} value=${b.id}>${b.name}, ${brl(b.amount)}</option>`)}<option value="-">Nenhuma, descartar</option></select></label></div>`)}<//>`;

function Setup() {
  const [text, setText] = useState(VIVO), [ready, setReady] = useState(null), [busy, setBusy] = useState(false), [receipts, setReceipts] = useState(true), m = S.server.mail;
  const senders = [...new Set(text.toLowerCase().split(/[\s,;]+/).filter(Boolean))], bad = senders.find((s) => !isEmail(s));
  const create = async () => {
    setBusy(true);
    try {
      const { token, ...server } = await api("POST", "/api/chave-faturas");
      S.server = server;
      setReady(makeScript({ url: `${location.origin}/api/fatura`, token, senders, receipts }));
      redraw();
    } catch (e) { say(e.message); }
    setBusy(false);
  };
  return html`<ol class="steps narrow" style=${{ margin: 0, padding: 0 }}>
    <li><h3>Escolha o que ele lê</h3><p>As faturas, só destes endereços. Serve pra quem manda o Pix ou o código de barras no texto do e-mail.</p>
      <${Field} area label="Endereços, um por linha" autocapitalize="none" autocorrect="off" spellcheck=${false} value=${text} onInput=${(v) => { setText(v); setReady(null); }} /><${Problem} text=${bad && `Confira este endereço: ${bad}`} />
      <${SwitchRow} title="Ler também os recibos de assinatura" sub="Apple, Google Play e serviços que cobram pela Stripe" on=${receipts} onChange=${(v) => { setReceipts(v); setReady(null); }} /></li>
    <li><h3>Crie o script</h3>${ready ? html`<button class="big quiet" onClick=${() => copy(ready, "Script copiado")}><${Icon} name="copiar" />Copiar o script</button><p>Ele leva uma chave que aparece só agora. Copie antes de sair daqui.</p>`
      : html`<button class="big quiet" disabled=${busy || (!senders.length && !receipts) || !!bad} onClick=${create}><${Icon} name="chave" />${m ? "Criar outro script" : "Criar o script"}</button>${m && html`<p>Já existe um. Criar outro desliga o antigo.</p>`}`}</li>
    <li><h3>Cole no Google</h3><p>No computador, abra o Apps Script com a conta que recebe as faturas. Apague o que estiver no arquivo Código.gs, cole o script e salve.</p>
      <a class="big quiet" href="https://script.google.com/home/projects/create" target="_blank" rel="noopener noreferrer">Abrir o Apps Script<${Icon} name="fora" /></a></li>
    <li><h3>Limite a permissão</h3><p>Em Configurações do projeto (a engrenagem), marque <b>Mostrar arquivo de manifesto "appsscript.json" no editor</b>. Volte ao editor, abra esse arquivo, troque tudo por este texto e salve.</p>
      <button class="big quiet" onClick=${() => copy(MANIFEST, "Permissão copiada")}><${Icon} name="copiar" />Copiar a permissão</button></li>
    <li><h3>Ligue</h3><p>Abra o Código.gs, escolha <b>ligar</b> no alto e toque em <b>Executar</b>. O Google vai pedir sua autorização. Como o script é seu, ele avisa que o app não foi verificado: toque em <b>Avançado</b> e depois em <b>Acessar</b>. Os recibos antigos levam alguns minutos, e ele continua sozinho.</p></li></ol>`;
}

export function Invoices() {
  const m = S.server.mail, list = S.server.invoices ?? [], loose = list.filter((f) => !f.billId), known = list.filter((f) => f.billId), name = (id) => S.data.bills.find((b) => b.id === id)?.name ?? "Conta apagada";
  const off = () => openSheet("confirmar", { id: "faturas", title: "Desligar as faturas por e-mail?", text: "O Lastro para de aceitar o que o script manda. Pra tirar também a permissão, apague o projeto no Apps Script.", action: "Desligar", async run() {
    S.server = await api("DELETE", "/api/chave-faturas");
    redraw();
    say("Faturas por e-mail desligadas");
  } });
  return html`<${Page} title="Faturas e recibos por e-mail" lead="Um script seu, na sua conta do Google, traz o código e o vencimento das faturas e o valor das assinaturas. Pagar continua com você." up="pagar"><div class="grid"><div>
    ${m && html`<${Block} top="16"><div class="row"><${Tile} icon=${m.at && !stopped(m) ? "certo" : "alerta"} /><${Lines} title=${!m.at ? "Esperando o script" : stopped(m) ? "O script parou de responder" : "Ligado"} sub=${m.at ? `Procurou em ${WHEN.format(new Date(m.at))}` : "Falta colar e executar no Apps Script"} alert=${stopped(m)} /></div>
      ${m.failed > 0 && html`<p class="small soft">${m.failed === 1 ? "1 e-mail não tinha" : `${m.failed} e-mails não tinham`} um código que eu entenda. Essas contas seguem pelo site.</p>`}
      ${m.at && (m.receipts ? html`<${NavRow} icon="calendario" title="Assinaturas" sub="Os recibos entram aqui sozinhos" onClick=${() => go("assinaturas")} />` : html`<p class="small soft">Este script ainda não lê os recibos de assinatura. Crie outro abaixo e cole no lugar do antigo.</p>`)}<//>`}
    ${loose.length > 0 && html`<${Loose} list=${loose} />`}
    ${known.length > 0 && html`<${Block} title="Últimas faturas">${known.slice(0, 12).map((f) => html`<div class="row" key=${f.id}><${Tile} icon="fatura" /><${Lines} title=${name(f.billId)} sub=${`Vencimento em ${long(f.due)}`} /><span class="amount">${brl(f.amount)}</span></div>`)}<//>`}
    <${Block} title=${m?.at ? "Refazer a ligação" : "Como ligar"} top=${m ? null : 16}><${Setup} /><//></div>
    <div><${Block} title="O que você autoriza" top="16"><div class="stack narrow"><p>A permissão do Google é de <b>leitura do Gmail inteiro</b>: ele não oferece uma só pra alguns remetentes. Quem escolhe os remetentes é o script, e você pode ler o que ele faz.</p>
      <p>O script não consegue mandar nem apagar e-mail. Das faturas chegam ao Lastro o código, o valor, o vencimento, o remetente e o número da conta. Dos recibos, o nome do serviço, o valor, as datas e o final do cartão. Sua senha e os e-mails não saem do Google.</p>
      <p>Pra desligar de vez, apague o projeto no Apps Script.</p></div>${m && html`<button class="big danger" onClick=${off}>Desligar</button>`}<//></div></div><//>`;
}
