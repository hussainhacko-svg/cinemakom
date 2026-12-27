/**
 * The relay on this PC, for tests: `node relay/local.js <port> <DSN>`. The
 * same worker.js, with SQLite in memory in place of D1.
 * tool/crash_reports_test.py --relay runs it in front of its stand-in.
 */
import { createServer } from 'node:http';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import worker from './worker.js';

/** As much of D1 as worker.js uses. */
export function database() {
  const db = new DatabaseSync(':memory:');
  db.exec(readFileSync(new URL('./schema.sql', import.meta.url), 'utf8'));
  return {
    prepare: (sql) => ({
      bind: (...args) => ({
        first: async () => db.prepare(sql).get(...args) ?? null,
        run: async () => db.prepare(sql).run(...args),
      }),
    }),
    all: () => db.prepare('SELECT * FROM counts ORDER BY day, key').all(),
  };
}

export async function serve(port, dsn, limits = {}) {
  const env = { SENTRY_DSN: dsn, PUBLIC_KEY: 'key', DB: database(), LIMITS: limits };
  const server = createServer(async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const answer = await worker.fetch(
      new Request(`http://${req.headers.host}${req.url}`, {
        method: req.method,
        headers: req.headers,
        body: chunks.length ? Buffer.concat(chunks) : undefined,
      }),
      env,
      { waitUntil: (work) => work },
    );
    res.writeHead(answer.status, Object.fromEntries(answer.headers));
    res.end(Buffer.from(await answer.arrayBuffer()));
  });
  await new Promise((up) => server.listen(port, '127.0.0.1', up));
  return server;
}

if (import.meta.filename === process.argv[1]) {
  const [port, dsn] = process.argv.slice(2);
  // Every crash there is, from one address.
  const server = await serve(Number(port), dsn, { perAddress: 1000, perKind: 1000, perDay: 1000 });
  console.log(server.address().port);
}
