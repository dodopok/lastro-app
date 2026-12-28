// O script que a pessoa cola no Google Apps Script dela. Ele roda na conta dela, lê só os remetentes escolhidos e manda só a cobrança e o recibo de cada assinatura.
export const VIVO = "contadigitalvivo@vivo.com.br";
export const isEmail = (s) => /^[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(s);

/** O que o script pode fazer: ler e-mails, chamar o Lastro e rodar de hora em hora. Não pode mandar nem apagar e-mail. */
export const MANIFEST = JSON.stringify({
  timeZone: "America/Sao_Paulo",
  runtimeVersion: "V8",
  exceptionLogging: "STACKDRIVER",
  dependencies: { enabledAdvancedServices: [{ userSymbol: "Gmail", serviceId: "gmail", version: "v1" }] },
  oauthScopes: ["https://www.googleapis.com/auth/gmail.readonly", "https://www.googleapis.com/auth/script.external_request", "https://www.googleapis.com/auth/script.scriptapp"],
}, null, 2);

const BODY = String.raw`
// Escolha "ligar" no alto e toque em Executar. Depois ele procura sozinho, de hora em hora.
function ligar() {
  sozinho(function () {
    desligar();
    ScriptApp.newTrigger("procurar").timeBased().everyHours(1).create();
    // Fica anotado antes de começar: se algo parar no meio, a próxima hora continua daqui.
    if (RECIBOS) guardar({ dias: 400, busca: 0, antes: 0 });
    buscar(35);
    antigos();
  });
}

// Para de procurar.
function desligar() {
  apagarGatilho("procurar");
  apagarGatilho("continuar");
  PropertiesService.getScriptProperties().deleteProperty("recibos");
}

function procurar() { sozinho(function () { buscar(5); if (RECIBOS) { varrer({ dias: 5, busca: 0, antes: 0 }, false); antigos(); } }); }

// Os recibos antigos não cabem numa volta só. Esta continua de onde a outra parou.
function continuar() { sozinho(antigos); }

function apagarGatilho(nome) { ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === nome) ScriptApp.deleteTrigger(t); }); }

// Duas voltas ao mesmo tempo gastariam o limite do Gmail em dobro.
function sozinho(fazer) {
  var vez = LockService.getScriptLock();
  if (!vez.tryLock(10000)) { console.log("Já estou procurando agora. Se quiser, execute de novo daqui a 5 minutos."); return; }
  try { fazer(); } finally { vez.releaseLock(); }
}

// O Gmail aceita 6.000 pontos por minuto, e abrir um e-mail custa 60. O Google para o script depois de 6 minutos.
var LIMITE = Date.now() + 270000, livre = 0;
function gmail(custo, pedir) {
  for (var vez = 0; ; vez++) {
    var espera = Math.max(0, livre - Date.now());
    if (Date.now() + espera > LIMITE) throw new Error("SEM TEMPO");
    if (espera) Utilities.sleep(espera);
    livre = Date.now() + custo * 13;
    try { return pedir(); } catch (e) {
      if (!/quota|rate limit|too many|try again|backend|internal error|empty response|\b(429|500|503)\b/i.test(String(e)) || vez >= 7) throw e;
      // Passou do limite por minuto: espera cada vez mais, até um minuto.
      livre = Date.now() + Math.min(60000, 5000 * Math.pow(2, vez)) + Math.floor(Math.random() * 1000);
    }
  }
}
function abrir(id) { return gmail(60, function () { return Gmail.Users.Messages.get("me", id, { format: "full" }); }); }

function buscar(dias) {
  var lidos = 0, novas = 0, falhas = 0;
  REMETENTES.forEach(function (de) {
    var r = gmail(5, function () { return Gmail.Users.Messages.list("me", { q: "from:" + de + " newer_than:" + dias + "d", maxResults: 50 }); });
    // Do mais antigo para o mais novo.
    (r.messages || []).reverse().forEach(function (m) {
      var f = ler(abrir(m.id), de);
      if (!f) return;
      lidos++;
      if (!f.codigo) { falhas++; return; }
      var ok = mandar(f);
      if (!ok) falhas++; else if (ok.nova) novas++;
    });
  });
  mandar({ fim: true, lidos: lidos, falhas: falhas, recibos: RECIBOS });
  console.log("E-mails lidos: " + lidos + ". Faturas novas: " + novas + ". Sem código que eu entenda: " + falhas + ".");
}

// Onde a leitura dos recibos antigos parou: em que busca e antes de que segundo. Nada do e-mail fica aqui.
function guardar(onde) {
  var p = PropertiesService.getScriptProperties();
  if (onde) p.setProperty("recibos", JSON.stringify(onde)); else p.deleteProperty("recibos");
}

function antigos() {
  apagarGatilho("continuar");
  var onde = PropertiesService.getScriptProperties().getProperty("recibos");
  if (!RECIBOS || !onde) return;
  if (varrer(JSON.parse(onde), true)) { guardar(null); console.log("Pronto. Já li todos os recibos antigos."); return; }
  ScriptApp.newTrigger("continuar").timeBased().after(60000).create();
  console.log("Ainda faltam recibos antigos. Continuo sozinho daqui a pouco, pode fechar.");
}

// Os recibos de assinatura: Apple, Google Play e os serviços que cobram pela Stripe. Devolve se chegou ao fim.
function varrer(onde, anotar) {
  var buscas = [
    "from:no_reply@email.apple.com subject:(recibo OR assinatura OR cobrança)",
    "from:googleplay-noreply@google.com subject:(recibo pedido)",
    "from:stripe.com subject:(receipt OR recibo)",
    "from:failed-payments subject:unsuccessful",
    "-from:stripe.com subject:(\"receipt from\" OR \"recibo de\")"
  ], vistos = {}, lote = [], total = 0, abertos = 0;
  // Primeiro manda, depois anota. Se parar no meio, no pior caso relê alguns, e o Lastro não repete.
  function entregar() {
    if (lote.length) mandar({ recibos: lote });
    lote = [];
    if (anotar) guardar(onde);
  }
  try {
    for (; onde.busca < buscas.length; onde.busca++, onde.antes = 0) {
      var pagina = null;
      // Os mais novos vêm primeiro.
      var q = buscas[onde.busca] + " newer_than:" + onde.dias + "d" + (onde.antes ? " before:" + onde.antes : "");
      do {
        var r = gmail(5, function () { return Gmail.Users.Messages.list("me", { q: q, maxResults: 100, pageToken: pagina }); }), lista = r.messages || [];
        for (var i = 0; i < lista.length; i++) {
          var id = lista[i].id;
          if (vistos[id]) continue;
          var msg = abrir(id);
          vistos[id] = true;
          abertos++;
          recibo(msg, id).forEach(function (x) { lote.push(x); total++; });
          onde.antes = Math.floor(Number(msg.internalDate) / 1000) + 1;
          if (abertos % 25 === 0) entregar();
        }
        pagina = r.nextPageToken;
      } while (pagina);
    }
  } catch (e) {
    entregar();
    console.log("E-mails abertos: " + abertos + ". Recibos de assinatura: " + total + ".");
    if (/SEM TEMPO|quota|rate limit/i.test(String(e))) return false;
    throw e;
  }
  entregar();
  console.log("E-mails abertos: " + abertos + ". Recibos de assinatura: " + total + ".");
  return true;
}

// O que um recibo diz: serviço, valor, dia, próxima cobrança e final do cartão.
function recibo(msg, id) {
  var de = remetente(msg), prova = cabecalho(msg.payload, "Authentication-Results"), assunto = cabecalho(msg.payload, "Subject");
  // Só entra o que o próprio Gmail confirmou que veio de quem diz.
  if (!/^\s*mx\.google\.com;/i.test(prova) || !/\bdmarc=pass\b/i.test(prova)) return [];
  var linhas = textos(msg.payload, true).join("\n").split("\n").map(function (l) { return l.trim(); }).filter(Boolean), tudo = linhas.join(" ");
  var base = { id: id, data: new Date(Number(msg.internalDate)).toISOString(), cartao: achar(tudo, /(?:[•*]{2,}|with\s*-|com\s*-|ending in|(?:Visa|Mastercard|Elo|Amex|American Express|Hipercard)[\s-]*[•*.]*)\s*(\d{4})(?!\d)/i) };
  if (de === "no_reply@email.apple.com") return apple(linhas, tudo, assunto, base);
  if (de === "googleplay-noreply@google.com") return google(linhas, tudo, base);
  // A Stripe também manda pelo endereço do próprio serviço, como failed-payments@servico.com.
  if (/^(invoice|receipts|failed-payments)(\+[^@]*)?@/.test(de)) return stripe(tudo, assunto, base);
  return [];
}

function juntar(base, mais) { var o = {}, k; for (k in base) o[k] = base[k]; for (k in mais) o[k] = mais[k]; return o; }

function apple(linhas, tudo, assunto, base) {
  base.de = "apple";
  if (/problema na cobran/i.test(assunto)) {
    var p = linhas.findIndex(function (l) { return /^R\$\s*[\d.]+,\d{2}\/(m.s|ano|semana)/i.test(l); }), j = p;
    if (p < 1) return [];
    // O nome é a primeira linha do quadro, logo depois do título.
    while (j > 1 && !/problema na cobran/i.test(linhas[j - 1])) j--;
    return [juntar(base, { evento: "recusada", nome: linhas[j], valor: achar(linhas[p], /R\$\s*([\d.]+,\d{2})/), moeda: "BRL", periodo: /ano/i.test(linhas[p]) ? "ano" : "mes" })];
  }
  if (/assinatura foi confirmada/i.test(assunto)) {
    var nome = achar(linhas.join("\n"), /(?:^|\n)App\s*:?[ \n]+([^\n]+)/) || achar(linhas.join("\n"), /(?:^|\n)Assinatura\s*:?[ \n]+([^\n]+)/);
    var preco = /R\$\s*([\d.]+,\d{2})\/(m.s|ano)(?:, a partir de (\d{2}\/\d{2}\/\d{4}))?/i.exec(achar(tudo, /pre.o de renova..o\s*:?\s*(R\$.{5,60})/i) || tudo);
    if (!nome || !preco) return [];
    return [juntar(base, { evento: "confirmada", nome: nome.replace(/ - https?:.*$/, ""), valor: preco[1], moeda: "BRL", periodo: /ano/i.test(preco[2]) ? "ano" : "mes", renova: data(preco[3] || achar(tudo, /a partir de (\d{2}\/\d{2}\/\d{4})/i)) })];
  }
  var out = [], dia = data(achar(tudo, /recibo\s+(\d{1,2} de \S+ de \d{4})/i)), corte = 0;
  linhas.forEach(function (l, i) {
    var quando = /^renova.{0,3}se em (.+)$/i.exec(l), valor = "", n = i + 1;
    if (!quando) return;
    while (n < linhas.length && n < i + 4 && !valor) valor = achar(linhas[n++], /^R\$\s*([\d.]+,\d{2})$/);
    // Acima da renovação vêm o app, o plano e o período. O nome é a primeira linha depois do cabeçalho ou do item de antes.
    var j = i - 1;
    while (j > corte && i - j < 5 && !/@|^R\$|^Relatar|^(ID do pedido|Documento|Conta Apple)/i.test(linhas[j - 1])) j--;
    corte = n;
    if (valor && !out.some(function (x) { return x.nome === linhas[j] && x.valor === valor; })) out.push(juntar(base, { id: base.id + "-" + i, evento: "cobrada", nome: linhas[j], valor: valor, moeda: "BRL", dia: dia, renova: data(quando[1]), periodo: linhas.slice(j, i).some(function (x) { return /anual/i.test(x); }) ? "ano" : "mes" }));
  });
  return out;
}

function google(linhas, tudo, base) {
  base.de = "google";
  var m = /Item\s+Pre.o\s+(.{2,90}?)\s*\(de [^)]*\)\s*R\$\s*([\d.]+,\d{2})\/(m.s|ano)/i.exec(tudo);
  if (!m) return [];
  return [juntar(base, { evento: "cobrada", nome: m[1], valor: m[2], moeda: "BRL", dia: data(achar(tudo, /Data do pedido:\s*(\d{1,2} de \S+ de \d{4})/i)), periodo: /ano/i.test(m[3]) ? "ano" : "mes" })];
}

function stripe(tudo, assunto, base) {
  base.de = "stripe";
  var f = /^(R\$|US\$|\$)\s*([\d.,]+) payment to (.+?) was unsuccessful/i.exec(assunto);
  if (f) return [juntar(base, { evento: "recusada", nome: f[3], valor: f[2], moeda: f[1] === "R$" ? "BRL" : "USD" })];
  var nome = achar(assunto, /(?:receipt from|recibo de)\s+(.+?)(?:\s+(?:n.\s*)?#.*)?$/i), pago = /(R\$|US\$|\$)\s*([\d.,]*\d)\s*(?:Paid|Pago)(?: on| em)?\s+(\w{3,9}\.? \d{1,2}, \d{4}|\d{1,2} de \S+ de \d{4})/i.exec(tudo);
  if (!nome || !pago) return [];
  // Sem período de uso não é assinatura: é compra avulsa ou crédito.
  var regra = /(\w{3,9}\.? \d{1,2}(?:, \d{4})?|\d{1,2} de [a-zç]+\.?(?: de \d{4})?)\s*[–—-]\s*(\w{3,9}\.? \d{1,2}, \d{4}|\d{1,2} de [a-zç]+\.? de \d{4})/gi, p, fim = "", dias = 0;
  while ((p = regra.exec(tudo))) {
    var ate = data(p[2]), ano = Number(ate.slice(0, 4)), de = data(p[1], ano);
    if (de > ate) de = data(p[1], ano - 1);
    if (ate > fim) { fim = ate; dias = (Date.parse(ate) - Date.parse(de)) / 86400000; }
  }
  if (!fim) return [];
  return [juntar(base, { evento: "cobrada", nome: nome, valor: pago[2], moeda: pago[1] === "R$" ? "BRL" : "USD", dia: data(pago[3]), renova: fim, periodo: dias > 300 ? "ano" : "mes", reais: achar(tudo, /Charged R\$\s*([\d.,]*\d) using 1 USD/i) })];
}

// "5 de jan. de 2027", "Jan 5, 2027" e "05/01/2027" viram "2027-01-05".
function data(s, ano) {
  var n, d, m, a;
  if ((n = /(\d{2})\/(\d{2})\/(\d{4})/.exec(s))) { d = n[1]; m = Number(n[2]); a = n[3]; }
  else if ((n = /(\d{1,2}).? de ([a-zç]{3})[a-zç]*\.?(?: de (\d{4}))?/i.exec(s))) { d = n[1]; m = mes(n[2]); a = n[3] || ano; }
  else if ((n = /([a-z]{3})[a-z]*\.? (\d{1,2})(?:, (\d{4}))?/i.exec(s))) { d = n[2]; m = mes(n[1]); a = n[3] || ano; }
  return m && a ? a + "-" + ("0" + m).slice(-2) + "-" + ("0" + d).slice(-2) : "";
}
function mes(s) {
  s = s.toLowerCase();
  var i = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"].indexOf(s);
  return 1 + (i >= 0 ? i : ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"].indexOf(s));
}

function remetente(msg) { var from = cabecalho(msg.payload, "From"); return (/<([^<>]+)>\s*$/.exec(from) || [null, from])[1].trim().toLowerCase(); }

// Manda para o Lastro. É só isto que sai daqui.
function mandar(f) {
  var r, code;
  // A rede do Google às vezes falha por um segundo, e o Lastro some por instantes quando atualiza. O Lastro não repete o que já tem.
  for (var vez = 0; ; vez++) {
    try {
      r = UrlFetchApp.fetch(LASTRO, { method: "post", contentType: "application/json", headers: { Authorization: "Bearer " + CHAVE }, payload: JSON.stringify(f), muteHttpExceptions: true });
      code = r.getResponseCode();
      if (code < 500 || vez >= 3) break;
    } catch (e) { if (vez >= 3) throw e; }
    Utilities.sleep(2000 * Math.pow(2, vez));
  }
  if (code === 401) throw new Error("O Lastro não aceitou a chave. Copie o script de novo na tela Faturas por e-mail.");
  if (code === 400) return null;
  if (code !== 200) throw new Error("O Lastro não respondeu (" + code + "). Eu tento de novo na próxima hora.");
  return JSON.parse(r.getContentText());
}

function ler(msg, esperado) {
  var de = remetente(msg);
  if (de !== esperado) return null;
  // O primeiro destes cabeçalhos é o do próprio Gmail. Os de baixo podem vir de quem mandou.
  var prova = cabecalho(msg.payload, "Authentication-Results"), google = /^\s*mx\.google\.com;/i.test(prova);
  if (google && /\bdmarc=fail\b/i.test(prova)) return null;
  var texto = textos(msg.payload).join(" | ");
  return {
    de: de, data: new Date(Number(msg.internalDate)).toISOString(), conferido: google && /\bdmarc=pass\b/i.test(prova), codigo: codigo(texto),
    conta: achar(texto, /(?:n.{1,2}mero da (?:fatura|conta|instala..o)|c.{1,2}digo do cliente|instala..o|matr.{1,2}cula)\s*:?[\s|]*([\d][\d.\/-]{4,24})/i),
    valor: achar(texto, /valor(?: da fatura| da conta| total| a pagar)*\s*:?[\s|]*R\$\s*([\d.]+,\d{2})/i) || achar(texto, /R\$\s*([\d.]+,\d{2})/),
    vencimento: achar(texto, /venc(?:imento|e em)\s*:?[\s|]*(\d{2}\/\d{2}\/\d{4})/i)
  };
}

function cabecalho(parte, nome) {
  var h = (parte.headers || []).filter(function (x) { return x.name.toLowerCase() === nome.toLowerCase(); })[0];
  return h ? h.value : "";
}

function achar(texto, regra) { var m = regra.exec(texto); return m ? m[1] : ""; }

// O texto de cada parte do e-mail, sem as marcas do HTML. Com "linhas", cada bloco da página vira uma linha.
function textos(parte, linhas) {
  var out = [];
  if (/^text\/(html|plain)/.test(parte.mimeType || "") && parte.body && parte.body.data) {
    var bytes = typeof parte.body.data === "string" ? Utilities.base64DecodeWebSafe(parte.body.data) : parte.body.data;
    var tipo = /charset="?([\w-]+)/i.exec(cabecalho(parte, "Content-Type")), t = Utilities.newBlob(bytes).getDataAsString(tipo ? tipo[1] : "UTF-8");
    if (/html/.test(parte.mimeType)) t = t.replace(/<(style|script|head)\b[\s\S]*?<\/\1>/gi, " ").replace(/<!--[\s\S]*?-->/g, " ").replace(/<\/?wbr[^>]*>/gi, "").replace(/\s+/g, " ").replace(/<(?:br|\/(?:p|td|tr|div|li|h\d|table))\b[^>]*>/gi, "\n").replace(/<[^>]+>/g, " ");
    t = t.replace(/&#x([0-9a-f]+);/gi, function (_, n) { return String.fromCharCode(parseInt(n, 16)); }).replace(/&#(\d+);/g, function (_, n) { return String.fromCharCode(Number(n)); });
    t = t.replace(/&(nbsp|amp|uacute|iacute|oacute|ccedil|atilde|ordm);/gi, function (_, n) { return { nbsp: " ", amp: "&", uacute: "ú", iacute: "í", oacute: "ó", ccedil: "ç", atilde: "ã", ordm: "º" }[n.toLowerCase()]; });
    out.push(t.replace(/[\u200b-\u200d\u00ad\ufeff]/g, "").replace(linhas ? /[^\S\n]+/g : /\s+/g, " "));
  }
  (parte.parts || []).forEach(function (p) { out = out.concat(textos(p, linhas)); });
  return out;
}

// O Pix copia e cola, ou a linha de números da conta quando não há Pix.
function codigo(texto) {
  for (var i = texto.indexOf("000201"); i >= 0; i = texto.indexOf("000201", i + 1)) {
    for (var j = texto.indexOf("6304", i); j >= 0 && j - i < 512; j = texto.indexOf("6304", j + 1)) {
      var c = texto.slice(i, j + 8);
      if (crc(c.slice(0, -4)) === c.slice(-4).toUpperCase()) return c;
    }
  }
  var barras = /(?:^|[^\d])(8(?:[ .-]?\d){47}|\d(?:[ .-]?\d){46})(?!\d)/.exec(texto);
  return barras ? barras[1] : "";
}

function crc(s) {
  var n = 0xffff;
  for (var i = 0; i < s.length; i++) {
    n ^= s.charCodeAt(i) << 8;
    for (var k = 0; k < 8; k++) n = (n & 0x8000 ? (n << 1) ^ 0x1021 : n << 1) & 0xffff;
  }
  return ("000" + n.toString(16).toUpperCase()).slice(-4);
}
`;

export const makeScript = ({ url, token, senders, receipts = false }) => `// Lastro: lê as faturas e os recibos de assinatura que chegam por e-mail. Manda só o código, o valor e as datas.
var LASTRO = ${JSON.stringify(url)};
// Esta chave só serve pra mandar fatura e recibo. Ela não abre nem mostra os seus dados.
var CHAVE = ${JSON.stringify(token)};
var REMETENTES = ${JSON.stringify(senders)};
var RECIBOS = ${JSON.stringify(receipts)};
${BODY}`;
