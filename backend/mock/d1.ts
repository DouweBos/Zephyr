// D1 over sql.js (SQLite compiled to asm.js), so the mock runs the backend's own SQL and migrations.
/* eslint-disable @typescript-eslint/no-explicit-any */

type Value = string | number | null | Uint8Array;

class Statement {
  constructor(
    private readonly db: any,
    readonly sql: string,
    readonly params: Value[] = [],
  ) {}

  bind(...params: unknown[]): Statement {
    return new Statement(this.db, this.sql, params.map((p) => (p === undefined ? null : typeof p === "boolean" ? (p ? 1 : 0) : p)) as Value[]);
  }

  private rows(): Record<string, unknown>[] {
    const stmt = this.db.prepare(this.sql);
    try {
      stmt.bind(this.params);
      const out: Record<string, unknown>[] = [];
      while (stmt.step()) out.push(stmt.getAsObject());
      return out;
    } finally {
      stmt.free();
    }
  }

  async first<T>(): Promise<T | null> {
    return (this.rows()[0] as T) ?? null;
  }

  async all<T>(): Promise<{ results: T[] }> {
    return { results: this.rows() as T[] };
  }

  async run() {
    return this.runSync();
  }

  runSync() {
    this.db.run(this.sql, this.params);
    return { success: true, results: [], meta: { changes: this.db.getRowsModified() } };
  }
}

/** A fresh database with the migrations applied, or a copy of `from` (an exported one). */
export type MockD1 = D1Database & { export(): Uint8Array; close(): void };

export function sqlD1(SQL: any, migrations: string[], from?: Uint8Array): MockD1 {
  const db = from ? new SQL.Database(from) : new SQL.Database();
  if (!from) for (const m of migrations) db.exec(m);
  return {
    export: () => db.export(),
    close: () => db.close(),
    prepare: (sql: string) => new Statement(db, sql),
    async batch(statements: Statement[]) {
      db.exec("BEGIN");
      try {
        const out = statements.map((s) => s.runSync());
        db.exec("COMMIT");
        return out;
      } catch (err) {
        db.exec("ROLLBACK");
        throw err;
      }
    },
  } as unknown as MockD1;
}
