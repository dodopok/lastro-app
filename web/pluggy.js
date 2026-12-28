// Conversa com o Meu Pluggy. Só lê.
import { addDays, dayOf, ingest, mergeBanks, pluggyAccount, pluggyEntry, pluggyItem, stamp } from "./public/kit.js";

const ROOT = "https://api.pluggy.ai";
const safe = (s) => String(s).replace(/[^A-Za-z0-9-]/g, "");

export class PluggyError extends Error {
  constructor(message, code) {
    super(message);
    this.code = code;
  }
}

export class PluggyClient {
  constructor(keys, fetcher = fetch) {
    this.keys = keys;
    this.fetch = fetcher;
  }

  async send(path, init) {
    try {
      return await this.fetch(ROOT + path, { ...init, signal: AbortSignal.timeout(25_000) });
    } catch {
      throw new PluggyError("O Meu Pluggy não respondeu agora. Tento de novo depois.", 0);
    }
  }

  async login() {
    if (this.apiKey) return this.apiKey;
    const { clientId, clientSecret } = this.keys;
    const r = await this.send("/auth", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ clientId, clientSecret }) });
    if ([400, 401, 403].includes(r.status)) throw new PluggyError("O Meu Pluggy não aceitou os códigos. Confira o Client ID e o Client Secret.", r.status);
    if (!r.ok) throw new PluggyError(`O Meu Pluggy não respondeu direito (erro ${r.status}). Tente daqui a pouco.`, r.status);
    return (this.apiKey = (await r.json()).apiKey);
  }

  async get(path, retry = true) {
    const r = await this.send(path, { headers: { "x-api-key": await this.login(), accept: "application/json" } });
    if (retry && [401, 403].includes(r.status)) {
      this.apiKey = null;
      return this.get(path, false);
    }
    if (!r.ok) throw new PluggyError(`O Meu Pluggy não respondeu direito (erro ${r.status}). Tente daqui a pouco.`, r.status);
    return r.json();
  }

  async item(id) {
    try {
      return await this.get(`/items/${safe(id)}`);
    } catch (e) {
      if ([400, 404].includes(e.code)) throw new PluggyError(`Não achei o banco ${safe(id).slice(0, 8)}. Confira o ID e se ele está liberado no Acesso à API.`, e.code);
      throw e;
    }
  }

  async accounts(item) { return (await this.get(`/accounts?itemId=${safe(item)}`)).results; }

  async transactions(account, from) {
    const out = [];
    let query = `?accountId=${safe(account)}&dateFrom=${from}`;
    // Cada página traz até 500. Quarenta páginas cobrem anos de extrato.
    for (let n = 0; query && n < 40; n += 1) {
      const page = await this.get(`/v2/transactions${query}`);
      out.push(...page.results);
      query = page.next && (page.next.startsWith("?") ? page.next : `?${page.next}`);
    }
    return out;
  }
}

/** Lê os bancos e grava o que chegou. `change` abre os dados mais novos, aplica a mudança e grava.
 *  `sources` são as chaves: [{ client, items, cardsOnly }]. Com `cardsOnly`, conta e saldo da outra pessoa ficam de fora. */
export async function syncBanks({ sources, change }) {
  const items = [], accounts = [], from = new Map();
  let failure = null;
  for (const { client, items: ids, cardsOnly } of sources) {
    for (const id of ids) {
      try {
        const item = pluggyItem(await client.item(id));
        const mine = (await client.accounts(id)).map((a) => pluggyAccount(a, id, item.updatedAt ?? stamp())).filter((a) => !cardsOnly || a.kind === "cartao");
        for (const a of mine) from.set(a.id, client);
        accounts.push(...mine);
        items.push(item);
      } catch (e) { failure = e; }
    }
  }
  if (!items.length) throw failure ?? new PluggyError("Nenhum banco respondeu.", 0);
  const d = change((x) => mergeBanks(x, items, accounts));

  const entries = [];
  for (const a of accounts) {
    const card = d.cards.find((c) => c.accountId === a.id);
    if (a.kind === "cartao" && !card) continue;
    const last = d.transactions.filter((t) => t.accountId === a.id && t.source === "banco").reduce((m, t) => (t.day > m ? t.day : m), "");
    // Volta dez dias porque banco às vezes lança com atraso.
    const since = last ? addDays(last, -10) : addDays(dayOf(new Date()), -100), at = stamp();
    try {
      entries.push(...(await from.get(a.id).transactions(a.id, since)).map((x) => pluggyEntry(x, a.id, card?.id, at)).filter(Boolean));
    } catch (e) { failure = e; }
  }
  let result;
  change((x) => {
    result = ingest(x, entries);
    if (!failure) x.settings.lastSync = stamp();
  });
  return { ...result, error: failure?.message ?? null };
}
