// Chaves Pix e o "Pix copia e cola", no formato do manual do Banco Central (BR Code). Nada aqui fala com banco nenhum.

const GUI = "br.gov.bcb.pix";
const only = (s) => s.replace(/\D/g, "");
const field = (id, value) => `${id}${String(value.length).padStart(2, "0")}${value}`;
/** O código só leva letras sem acento. */
const plain = (s, max) => s.normalize("NFD").replace(/\p{M}/gu, "").replace(/[^A-Za-z0-9 ]/g, " ").replace(/\s+/g, " ").trim().slice(0, max).trim().toUpperCase();

/** CRC-16/CCITT-FALSE, os quatro últimos caracteres do código. */
export function crc16(text) {
  let crc = 0xffff;
  for (const byte of new TextEncoder().encode(text)) {
    crc ^= byte << 8;
    for (let i = 0; i < 8; i += 1) crc = (crc & 0x8000 ? (crc << 1) ^ 0x1021 : crc << 1) & 0xffff;
  }
  return crc.toString(16).toUpperCase().padStart(4, "0");
}

// MARK: Chaves

/** Confere os dígitos finais de um CPF ou CNPJ. */
function checks(digits, weights) {
  return weights.every((w) => {
    const rest = w.reduce((a, x, i) => a + x * Number(digits[i]), 0) % 11;
    return Number(digits[w.length]) === (rest < 2 ? 0 : 11 - rest);
  });
}
const CPF = [[10, 9, 8, 7, 6, 5, 4, 3, 2], [11, 10, 9, 8, 7, 6, 5, 4, 3, 2]];
const CNPJ = [[5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2], [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]];
const isCPF = (d) => d.length === 11 && !/^(\d)\1+$/.test(d) && checks(d, CPF);
const isCNPJ = (d) => d.length === 14 && !/^(\d)\1+$/.test(d) && checks(d, CNPJ);
const isPhone = (d) => /^[1-9][1-9](9\d{8}|[2-5]\d{7})$/.test(d);

const cpfText = (d) => d.replace(/(\d{3})(\d{3})(\d{3})(\d{2})/, "$1.$2.$3-$4");
const cnpjText = (d) => d.replace(/(\d{2})(\d{3})(\d{3})(\d{4})(\d{2})/, "$1.$2.$3/$4-$5");
const phoneText = (d) => `(${d.slice(0, 2)}) ${d.slice(2, -4)}-${d.slice(-4)}`;

const cpf = (d) => ({ kind: "cpf", key: d, name: `CPF ${cpfText(d)}`, save: cpfText(d) });
const phone = (d) => ({ kind: "celular", key: `+55${d}`, name: `Celular ${phoneText(d)}`, save: `+55${d}` });

/** Descobre que chave é. Onze números que servem de CPF e de celular voltam com `options`, para a pessoa dizer qual é. */
export function readKey(text) {
  const s = text.trim(), d = only(s);
  if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(s) && s.length <= 77) return { kind: "email", key: s.toLowerCase(), name: `E-mail ${s.toLowerCase()}`, save: s.toLowerCase() };
  if (/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(s)) return { kind: "aleatoria", key: s.toLowerCase(), name: "Chave aleatória", save: s.toLowerCase() };
  if (!/^[+\d\s().\-/]+$/.test(s)) return null;
  if (/^(\+|00)?55/.test(s.replace(/[\s()]/g, "")) && isPhone(d.replace(/^(00)?55/, "")) && d.length >= 12) return phone(d.replace(/^(00)?55/, ""));
  if (s.startsWith("+")) return null;
  if (isCNPJ(d)) return { kind: "cnpj", key: d, name: `CNPJ ${cnpjText(d)}`, save: d };
  if (isCPF(d) && /^\d{3}\.\d{3}\.\d{3}-?\d{2}$/.test(s)) return cpf(d);
  if (isPhone(d) && s.includes("(")) return phone(d);
  if (isCPF(d) && isPhone(d)) return { kind: "duvida", options: [cpf(d), phone(d)] };
  return isCPF(d) ? cpf(d) : isPhone(d) ? phone(d) : null;
}

// MARK: Copia e cola

function parts(text) {
  const out = {};
  for (let i = 0; i < text.length;) {
    const id = text.slice(i, i + 2), size = Number(text.slice(i + 2, i + 4)), value = text.slice(i + 4, i + 4 + size);
    if (!/^\d{4}$/.test(text.slice(i, i + 4)) || value.length !== size) return null;
    out[id] = value;
    i += 4 + size;
  }
  return out;
}

/** Lê um copia e cola: { key, url, amount, name }. Devolve null se estiver incompleto ou com algum caractere trocado. */
export function readCode(text) {
  const s = text.trim(), p = s.startsWith("000201") && parts(s);
  if (!p || !p[63] || crc16(s.slice(0, -4)) !== p[63].toUpperCase()) return null;
  for (let id = 26; id <= 51; id += 1) {
    const pix = p[id] && parts(p[id]);
    if (pix?.["00"]?.toLowerCase() !== GUI) continue;
    if (!pix["01"] && !pix[25]) return null;
    return { key: pix["01"] ?? null, url: pix[25] ?? null, amount: Math.round(Number(p[54] ?? 0) * 100) || null, name: p[59] ?? "" };
  }
  return null;
}

/** Monta o copia e cola de uma chave. Com valor, o banco já abre com ele preenchido. */
export function makeCode({ key, name, amount = null, city = "SAO PAULO" }) {
  const body = [field("00", "01"), field("26", field("00", GUI) + field("01", key)), field("52", "0000"), field("53", "986"),
    amount > 0 ? field("54", (amount / 100).toFixed(2)) : "", field("58", "BR"), field("59", plain(name, 25) || "RECEBEDOR"), field("60", plain(city, 15)), field("62", field("05", "***")), "6304"].join("");
  return body + crc16(body);
}

/** Boleto e conta de consumo: a linha de números, sem pontos. */
export const readBarcode = (text) => (/^[\d\s.\-]+$/.test(text.trim()) && [44, 47, 48].includes(only(text).length) ? only(text) : null);

/** O que está salvo numa conta: { kind, name, save } mais o que cada tipo traz, ou null se não der para entender.
 *  "chave" e "fixo" servem todo mês. "fatura" e "boleto" valem para uma cobrança só. */
export function readPix(text) {
  const s = text?.trim();
  if (!s) return null;
  const code = readCode(s);
  if (code) return code.url ? { kind: "fatura", name: code.name, amount: code.amount, save: s } : { kind: "fixo", key: code.key, name: code.name, amount: code.amount, save: s };
  const bar = readBarcode(s);
  if (bar) return { kind: "boleto", name: "Código de barras", save: bar };
  const key = readKey(s);
  return key && (key.options ? { kind: "duvida", options: key.options } : { kind: "chave", key: key.key, name: key.name, save: key.save });
}

/** O texto para colar no banco, já com o valor quando dá: { text, withAmount }. */
export function toCopy(text, { name, amount }) {
  const p = readPix(text);
  if (!p || p.kind === "duvida") return null;
  if (p.kind === "chave" || p.kind === "fixo") return { kind: p.kind, text: makeCode({ key: p.key, name: p.kind === "fixo" ? p.name : name, amount }), withAmount: amount > 0 };
  return { kind: p.kind, text: p.save, withAmount: false };
}

/** O que esperar de cada tipo guardado. */
export const WHAT = { fixo: "Código fixo. Troco o valor pra você a cada mês.", chave: "Monto o copia e cola com o valor de cada mês.", fatura: "Este código é de uma fatura só. No mês que vem, precisa de outro.", boleto: "Código de barras de uma conta só. No mês que vem, precisa de outro." };
