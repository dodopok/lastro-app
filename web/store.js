// O que o servidor guarda. Tudo que é seu vai compactado e criptografado para o disco.
import { createCipheriv, createDecipheriv, createHash, hkdfSync, randomBytes } from "node:crypto";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { gunzipSync, gzipSync } from "node:zlib";

const sha = (s) => createHash("sha256").update(s).digest("hex");
/** Versões recentes que ficam guardadas para juntar mudanças de dois aparelhos. */
const RECENT = 200;
/** Depois disso fica só a última de cada dia, por este tanto de dias. */
const DAYS = 60;

export class Store {
  constructor(dir, secret) {
    if (!secret || secret.length < 32) throw new Error("LASTRO_SECRET precisa ter pelo menos 32 caracteres");
    mkdirSync(dir, { recursive: true });
    this.cipherKey = Buffer.from(hkdfSync("sha256", secret, "lastro", "dados", 32));
    this.db = new DatabaseSync(join(dir, "lastro.db"));
    this.db.exec(`
      PRAGMA journal_mode = WAL;
      PRAGMA secure_delete = ON;
      CREATE TABLE IF NOT EXISTS docs (rev INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT NOT NULL, value BLOB NOT NULL);
      CREATE TABLE IF NOT EXISTS kv (name TEXT PRIMARY KEY, value BLOB NOT NULL);
      CREATE TABLE IF NOT EXISTS sessions (hash TEXT PRIMARY KEY, kind TEXT NOT NULL, name TEXT NOT NULL, created INTEGER NOT NULL, seen INTEGER NOT NULL);
    `);
  }

  close() { this.db.close(); }

  seal(value) {
    const iv = randomBytes(12), c = createCipheriv("aes-256-gcm", this.cipherKey, iv);
    const body = Buffer.concat([c.update(gzipSync(JSON.stringify(value))), c.final()]);
    return Buffer.concat([iv, c.getAuthTag(), body]);
  }

  open(blob) {
    const b = Buffer.from(blob), d = createDecipheriv("aes-256-gcm", this.cipherKey, b.subarray(0, 12), { authTagLength: 16 });
    d.setAuthTag(b.subarray(12, 28));
    return JSON.parse(gunzipSync(Buffer.concat([d.update(b.subarray(28)), d.final()])));
  }

  // MARK: Dados

  /** A versão mais nova, ou { rev: 0, data: null }. */
  latest() {
    const r = this.db.prepare("SELECT rev, value FROM docs ORDER BY rev DESC LIMIT 1").get();
    return r ? { rev: r.rev, data: this.open(r.value) } : { rev: 0, data: null };
  }

  get rev() { return this.db.prepare("SELECT max(rev) AS rev FROM docs").get().rev ?? 0; }

  at(rev) {
    const r = this.db.prepare("SELECT value FROM docs WHERE rev = ?").get(rev);
    return r ? this.open(r.value) : null;
  }

  /** A última versão antes deste dia e todas as que vieram depois, da mais velha para a mais nova. Abre uma por vez. */
  *since(day) {
    const from = `${day}T03:00:00.000Z`, first = this.db.prepare("SELECT max(rev) AS rev FROM docs WHERE at < ?").get(from).rev ?? 0;
    for (const { rev, at } of this.db.prepare("SELECT rev, at FROM docs WHERE rev >= ? ORDER BY rev").all(first)) yield { rev, at, data: this.at(rev) };
  }

  save(data, now = new Date()) {
    const { lastInsertRowid } = this.db.prepare("INSERT INTO docs (at, value) VALUES (?, ?)").run(now.toISOString(), this.seal(data));
    const rev = Number(lastInsertRowid), limit = new Date(now - DAYS * 86_400_000).toISOString();
    this.db.prepare(`DELETE FROM docs WHERE rev <= ? AND (at < ? OR rev NOT IN (SELECT max(rev) FROM docs GROUP BY substr(at, 1, 10)))`).run(rev - RECENT, limit);
    return rev;
  }

  erase() {
    this.db.exec("DELETE FROM docs");
    this.set("pluggy", null);
    this.set("pluggy-par", null);
    this.set("sync", null);
    this.set("told", null);
    this.set("faturas", null);
    this.set("faturas-contas", null);
    this.set("faturas-script", null);
    this.set("assinaturas", null);
    this.db.exec("PRAGMA wal_checkpoint(TRUNCATE); VACUUM;");
  }

  // MARK: Chaves e configurações

  get(name) {
    const r = this.db.prepare("SELECT value FROM kv WHERE name = ?").get(name);
    return r ? this.open(r.value) : null;
  }

  set(name, value) {
    if (value === null) this.db.prepare("DELETE FROM kv WHERE name = ?").run(name);
    else this.db.prepare("INSERT INTO kv (name, value) VALUES (?, ?) ON CONFLICT (name) DO UPDATE SET value = excluded.value").run(name, this.seal(value));
  }

  // MARK: Entradas

  /** Cria uma entrada e devolve o código. Só o resumo dele fica guardado. */
  addSession(kind, name) {
    const token = randomBytes(32).toString("base64url"), now = Date.now();
    this.db.prepare("INSERT INTO sessions (hash, kind, name, created, seen) VALUES (?, ?, ?, ?, ?)").run(sha(token), kind, name, now, now);
    return token;
  }

  session(token) {
    const s = token && this.db.prepare("SELECT * FROM sessions WHERE hash = ?").get(sha(token));
    if (!s) return null;
    const now = Date.now();
    // No navegador, 90 dias parado pede a senha de novo.
    if (s.kind === "web" && now - s.seen > 90 * 86_400_000) {
      this.dropSession(s.hash);
      return null;
    }
    if (now - s.seen > 60_000) this.db.prepare("UPDATE sessions SET seen = ? WHERE hash = ?").run(now, s.hash);
    return s;
  }

  sessions() { return this.db.prepare("SELECT hash, kind, name, created, seen FROM sessions ORDER BY seen DESC").all(); }
  dropSession(hash) { this.db.prepare("DELETE FROM sessions WHERE hash = ?").run(hash); }
  dropKind(kind) { this.db.prepare("DELETE FROM sessions WHERE kind = ?").run(kind); }
  dropAllSessions() { this.db.exec("DELETE FROM sessions"); }
}
