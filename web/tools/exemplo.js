// Gera os dados de exemplo que vão dentro do app: node tools/exemplo.js
// Rode de novo quando uma conta mudar. O teste avisa se o arquivo ficou para trás.
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { makeView } from "../view.js";

export const FILE = new URL("../../App/Resources/exemplo.json", import.meta.url);

/** Assinaturas inventadas, para o app abrir com alguma coisa no calendário. */
const paid = (nome, amount, days, more = {}) => days.map((day) => ({ id: `${nome}-${day}`, at: `${day}T12:00:00Z`, day, from: "apple", event: "cobrada", name: nome, amount, currency: "BRL", every: "mes", card: "1111", ...more }));
export const BOOK = {
  receipts: [...paid("Netflix", 4490, ["2026-11-24", "2026-10-24"]), ...paid("Spotify", 2390, ["2026-12-05", "2026-11-05"]), ...paid("iCloud+", 1490, ["2026-11-28"]),
    ...paid("Figma", 1500, ["2026-12-12"], { from: "stripe", currency: "USD", reais: 8730, card: "2222" }), ...paid("Domínio", 4000, ["2026-03-14"], { every: "ano", from: "stripe" }),
    { ...paid("Notion", 5200, ["2026-12-15"], { from: "stripe" })[0], event: "recusada" }],
  manual: [{ id: "academia", name: "Academia", amount: 11990, day: 10, since: "2026-10-01" }], off: {}, rate: null,
};

export function example() {
  const { data, today } = JSON.parse(readFileSync(new URL("../test/golden.json", import.meta.url))).cases[0];
  return `${JSON.stringify({ mark: "exemplo", rev: 0, data, view: makeView(data, today, { book: BOOK }), banks: { on: false, error: null } })}\n`;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) writeFileSync(FILE, example());
