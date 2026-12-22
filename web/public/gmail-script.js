// O script que a pessoa cola no Google Apps Script dela. Ele roda na conta dela, lê só os remetentes escolhidos e manda só a cobrança.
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
}

// Para de procurar.
function desligar() {
  ScriptApp.getProjectTriggers().forEach(function (t) { if (t.getHandlerFunction() === "procurar") ScriptApp.deleteTrigger(t); });
}

function procurar() { buscar(5); }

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
  mandar({ fim: true, lidos: lidos, falhas: falhas });
  console.log("E-mails lidos: " + lidos + ". Faturas novas: " + novas + ". Sem código que eu entenda: " + falhas + ".");
}

// Manda uma fatura para o Lastro. É só isto que sai daqui.
function mandar(f) {
  var r = UrlFetchApp.fetch(LASTRO, { method: "post", contentType: "application/json", headers: { Authorization: "Bearer " + CHAVE }, payload: JSON.stringify(f), muteHttpExceptions: true });
  var code = r.getResponseCode();
  if (code === 401) throw new Error("O Lastro não aceitou a chave. Copie o script de novo na tela Faturas por e-mail.");
  if (code === 400) return null;
  if (code !== 200) throw new Error("O Lastro não respondeu (" + code + "). Eu tento de novo na próxima hora.");
  return JSON.parse(r.getContentText());
}

function ler(msg, remetente) {
  var from = cabecalho(msg.payload, "From"), de = (/<([^<>]+)>\s*$/.exec(from) || [null, from])[1].trim().toLowerCase();
  if (de !== remetente) return null;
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

// O texto de cada parte do e-mail, sem as marcas do HTML.
function textos(parte) {
  var out = [];
  if (/^text\/(html|plain)/.test(parte.mimeType || "") && parte.body && parte.body.data) {
    var bytes = typeof parte.body.data === "string" ? Utilities.base64DecodeWebSafe(parte.body.data) : parte.body.data;
    var tipo = /charset="?([\w-]+)/i.exec(cabecalho(parte, "Content-Type")), t = Utilities.newBlob(bytes).getDataAsString(tipo ? tipo[1] : "UTF-8");
    if (/html/.test(parte.mimeType)) t = t.replace(/<(style|script|head)\b[\s\S]*?<\/\1>/gi, " ").replace(/<!--[\s\S]*?-->/g, " ").replace(/<\/?wbr[^>]*>/gi, "").replace(/<[^>]+>/g, " ");
    t = t.replace(/&#x([0-9a-f]+);/gi, function (_, n) { return String.fromCharCode(parseInt(n, 16)); }).replace(/&#(\d+);/g, function (_, n) { return String.fromCharCode(Number(n)); });
    t = t.replace(/&(nbsp|amp|uacute|iacute|oacute|ccedil|atilde|ordm);/gi, function (_, n) { return { nbsp: " ", amp: "&", uacute: "ú", iacute: "í", oacute: "ó", ccedil: "ç", atilde: "ã", ordm: "º" }[n.toLowerCase()]; });
    out.push(t.replace(/[\u200b-\u200d\u00ad\ufeff]/g, "").replace(/\s+/g, " "));
  }
  (parte.parts || []).forEach(function (p) { out = out.concat(textos(p)); });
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

export const makeScript = ({ url, token, senders }) => `// Lastro: lê as faturas que chegam por e-mail e manda só o código, o valor e o vencimento.
var LASTRO = ${JSON.stringify(url)};
// Esta chave só serve pra mandar fatura. Ela não abre nem mostra os seus dados.
var CHAVE = ${JSON.stringify(token)};
var REMETENTES = ${JSON.stringify(senders)};
${BODY}`;
