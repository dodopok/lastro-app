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
  desligar();
  ScriptApp.newTrigger("procurar").timeBased().everyHours(1).create();
  buscar(35);
  recibos(400);
}

// Para de procurar.
function desligar() {
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === "procurar") ScriptApp.deleteTrigger(t); });
}

function procurar() { buscar(5); recibos(5); }

function buscar(dias) {
  var lidos = 0, novas = 0, falhas = 0;
  REMETENTES.forEach(function (de) {
    var r = Gmail.Users.Messages.list("me", { q: "from:" + de + " newer_than:" + dias + "d", maxResults: 50 });
    // Do mais antigo para o mais novo.
    (r.messages || []).reverse().forEach(function (m) {
      var f = ler(Gmail.Users.Messages.get("me", m.id, { format: "full" }), de);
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

// Os recibos de assinatura: Apple, Google Play e os serviços que cobram pela Stripe.
function recibos(dias) {
  if (!RECIBOS) return;
  var fim = Date.now() + 200000, vistos = {}, lote = [], total = 0;
  [
    "from:no_reply@email.apple.com subject:(recibo OR assinatura OR cobrança)",
    "from:googleplay-noreply@google.com subject:(recibo pedido)",
    "from:stripe.com subject:(receipt OR recibo)",
    "from:stripe.com subject:unsuccessful",
    "-from:stripe.com subject:(\"receipt from\" OR \"recibo de\")"
  ].forEach(function (q) {
    var pagina = null;
    do {
      var r = Gmail.Users.Messages.list("me", { q: q + " newer_than:" + dias + "d", maxResults: 100, pageToken: pagina });
      (r.messages || []).forEach(function (m) {
        // O Google para o script depois de 6 minutos. Os mais novos vêm primeiro.
        if (vistos[m.id] || Date.now() > fim) return;
        vistos[m.id] = true;
        recibo(Gmail.Users.Messages.get("me", m.id, { format: "full" }), m.id).forEach(function (x) { lote.push(x); total++; });
        if (lote.length >= 50) { mandar({ recibos: lote }); lote = []; }
      });
      pagina = r.nextPageToken;
    } while (pagina && Date.now() < fim);
  });
  if (lote.length) mandar({ recibos: lote });
  console.log("Recibos de assinatura: " + total + ".");
}

// O que um recibo diz: serviço, valor, dia, próxima cobrança e final do cartão.
function recibo(msg, id) {
  var de = remetente(msg), prova = cabecalho(msg.payload, "Authentication-Results"), assunto = cabecalho(msg.payload, "Subject");
  // Só entra o que o próprio Gmail confirmou que veio de quem diz.
  if (!/^\s*mx\.google\.com;/i.test(prova) || !/\bdmarc=pass\b/i.test(prova)) return [];
  var linhas = textos(msg.payload, true).join("\n").split("\n").map(function (l) { return l.trim(); }).filter(Boolean), tudo = linhas.join(" ");
  var base = { id: id, data: new Date(Number(msg.internalDate)).toISOString(), cartao: achar(tudo, /(?:[•*]{2,}|with\s*-|com\s*-|(?:Visa|Mastercard|Elo|Amex|American Express|Hipercard)[\s-]*[•*.]*)\s*(\d{4})(?!\d)/i) };
  if (de === "no_reply@email.apple.com") return apple(linhas, tudo, assunto, base);
  if (de === "googleplay-noreply@google.com") return google(linhas, tudo, base);
  if (/^(invoice|receipts|failed-payments)\+[^@]*@/.test(de)) return stripe(tudo, assunto, base);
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
  var r = UrlFetchApp.fetch(LASTRO, { method: "post", contentType: "application/json", headers: { Authorization: "Bearer " + CHAVE }, payload: JSON.stringify(f), muteHttpExceptions: true });
  var code = r.getResponseCode();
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
