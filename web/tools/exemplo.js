// Gera os dados de exemplo que vão dentro do app: node tools/exemplo.js
// Rode de novo quando uma conta mudar. O teste avisa se o arquivo ficou para trás.
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { makeView } from "../view.js";

export const FILE = new URL("../../App/Resources/exemplo.json", import.meta.url);

export function example() {
  const { data, today } = JSON.parse(readFileSync(new URL("../test/golden.json", import.meta.url))).cases[0];
  return `${JSON.stringify({ mark: "exemplo", rev: 0, data, view: makeView(data, today), banks: { on: false, error: null } })}\n`;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) writeFileSync(FILE, example());
