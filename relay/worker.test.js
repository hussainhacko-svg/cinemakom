/** `node --test relay/` (docs/CRASHES.md C6). */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { afterEach, beforeEach, test } from 'node:test';
import { gzipSync } from 'node:zlib';
import worker, { DETAILS, NOTES, clean, events, forTests } from './worker.js';
import { database } from './local.js';

const id = (n) => n.toString(16).padStart(32, '0');
const report = (n = 1, more = {}) => ({
  event_id: id(n),
  timestamp: '2026-12-27T10:00:00.000Z',
  platform: 'java',
  level: 'fatal',
  release: 'io.github.sharon_xa.cinemakom@3.2.0+5032',
  tags: { step: 'plugins', seconds: '2' },
  exception: { values: [{ type: 'IllegalStateException', module: 'java.lang' }] },
  ...more,
});
const envelope = (...list) => {
  const parts = [JSON.stringify({ event_id: id(1), sdk: { name: 'x' } })];
  for (const [type, body] of list) {
    const written = JSON.stringify(body);
    parts.push(JSON.stringify({ type, length: Buffer.byteLength(written) }), written);
  }
  return `${parts.join('\n')}\n`;
};

let sentry, env, got, answers, work;
beforeEach(async () => {
  forTests.reset();
  got = [];
  answers = [];
  work = [];
  sentry = createServer(async (req, res) => {
    let body = '';
    for await (const chunk of req) body += chunk;
    got.push({ url: req.url, headers: req.headers, body });
    res.writeHead(answers.shift() ?? 200).end('{}');
  });
  await new Promise((up) => sentry.listen(0, '127.0.0.1', up));
  env = {
    SENTRY_DSN: `http://realkey@127.0.0.1:${sentry.address().port}/42`,
    PUBLIC_KEY: 'key',
    DB: database(),
    WAITS: [0, 5, 5],
  };
});
afterEach(() => sentry.close());

async function send(body, { headers = {}, path = '/api/1/envelope/', from = '1.2.3.4', zip = true, method = 'POST' } = {}) {
  const answer = await worker.fetch(
    new Request(`https://reports.example${path}`, {
      method,
      headers: {
        'x-sentry-auth': 'Sentry sentry_version=7,sentry_client=sentry.java.android/8,sentry_key=key',
        'cf-connecting-ip': from,
        'user-agent': 'sentry.java.android/8',
        ...(zip ? { 'content-encoding': 'gzip' } : {}),
        ...headers,
      },
      body: method === 'POST' ? (zip ? gzipSync(body) : body) : undefined,
    }),
    env,
    { waitUntil: (p) => work.push(p) },
  );
  await Promise.all(work);
  return answer.status;
}

test('a report reaches Sentry with the real key, and nothing of who sent it', async () => {
  assert.equal(await send(envelope(['event', report()])), 200);
  assert.equal(got.length, 1);
  assert.equal(got[0].url, '/api/42/envelope/');
  assert.match(got[0].headers['x-sentry-auth'], /sentry_key=realkey/);
  const all = JSON.stringify(got[0]);
  for (const word of ['1.2.3.4', 'sentry.java.android', 'forwarded', 'cf-connecting']) {
    assert.ok(!all.includes(word), word);
  }
  assert.deepEqual(events(new TextEncoder().encode(got[0].body)), [
    { ...report(), user: { ip_address: '0.0.0.0' } },
  ]);
});

test('only events pass: no sessions, attachments, replays or client reports', async () => {
  await send(envelope(['session', { sid: 'x' }], ['attachment', { a: 1 }], ['event', report()], ['replay_event', {}]));
  assert.equal(got.length, 1);
  assert.ok(!got[0].body.includes('sid'));
  assert.equal(await send(envelope(['transaction', report(2)])), 200);
  assert.equal(got.length, 1);
});

test('no field carries private text, wherever it was', () => {
  const secret = 'SECRET Paper Tiger https://cdn/x.mp4?token=SECRET /home/SECRET/Videos/SECRET film.mp4';
  // Every field Sentry has, and some it hasn't, each with a secret in it.
  const names = [
    'user', 'request', 'server_name', 'message', 'logentry', 'extra', 'modules', 'logger', 'culprit',
    'transaction', 'event_id', 'timestamp', 'platform', 'level', 'release', 'dist', 'environment', 'sdk',
    'tags', 'contexts', 'fingerprint', 'breadcrumbs', 'exception', 'threads', 'debug_meta', 'new_field',
    'value', 'type', 'module', 'mechanism', 'meta', 'signal', 'name', 'code_name', 'data', 'description',
    'stacktrace', 'registers', 'vars', 'context_line', 'pre_context', 'held_locks', 'state', 'id',
    'device', 'os', 'app', 'browser', 'runtime', 'trace', 'timezone', 'boot_time', 'app_name', 'view_names',
    'permissions', 'step', 'ui', 'apk', 'language', 'commit', 'seconds', 'low_ram', 'category', 'addr_mode',
    'image_addr', 'instruction_addr', 'symbol_addr', 'uuid', 'debug_id', 'code_id', 'arch', 'abs_path',
    'filename', 'package', 'function', 'debug_file', 'code_file', 'app_version', 'app_build', 'kernel_version', 'build', 'version', 'ip_address', 'email',
  ];
  const deep = (level) => {
    const o = {};
    for (const n of names) o[n] = secret;
    if (level) {
      const inner = deep(level - 1);
      for (const n of ['tags', 'sdk', 'device', 'os', 'app', 'contexts', 'mechanism', 'meta', 'signal', 'stacktrace', 'user']) o[n] = inner;
      for (const n of ['exception', 'threads', 'breadcrumbs']) o[n] = { values: [inner] };
      o.debug_meta = { images: [inner] };
      o.frames = [inner];
      o.fingerprint = [secret];
    }
    return o;
  };
  const event = { ...deep(4), event_id: id(1) };
  event.tags = { ...event.tags, step: 'home' };
  event.exception.values[0].type = 'StateError';
  const left = clean(event);
  assert.equal(left.exception.values[0].type, 'StateError');
  assert.equal(left.tags.step, 'home');
  assert.ok(!JSON.stringify(left).includes('SECRET'), JSON.stringify(left));
});

test('Sentry can’t tell where it came from, and names it after the cause', () => {
  const mechanism = { type: 'chained', handled: false, exception_id: 1, parent_id: 0 };
  const { user, exception } = clean({
    ...report(),
    user: { ip_address: '{{auto}}', id: 'x', geo: { city: 'Baghdad' } },
    exception: { values: [{ type: 'RuntimeException' }, { type: 'IllegalStateException', mechanism }] },
  });
  assert.deepEqual(user, { ip_address: '0.0.0.0' });
  assert.deepEqual(exception.values[1].mechanism, { type: 'chained', handled: false });
});

test('a freeze’s frame keeps which library its address is in', () => {
  const frame = {
    platform: 'native', package: 'base.apk', instruction_addr: '0x976bea',
    addr_mode: 'rel:08900200-dc6c-19df-3445-eb3e98063475',
  };
  const { exception } = clean({ ...report(), exception: { values: [{ type: 'ApplicationNotResponding', stacktrace: { frames: [frame] } }] } });
  assert.deepEqual(exception.values[0].stacktrace.frames, [frame]);
});

test('of the loaded libraries, only those a trace points into', () => {
  const image = (name, image_addr, image_size) => ({ type: 'elf', code_file: name, image_addr, image_size });
  const frames = (...at) => ({ stacktrace: { frames: at.map((instruction_addr) => ({ instruction_addr })) } });
  const { debug_meta } = clean({
    ...report(),
    exception: { values: [{ type: 'SIGSEGV', ...frames('0x1000', '0x7fff00001fff') }] },
    threads: { values: [{ id: 1, ...frames('0x5008') }, { id: 2 }, null] },
    debug_meta: { images: [
      image('first.so', '0x1000', 0x100), image('ended.so', '0xf00', 0x100), image('unused.so', '0x2000', 0x100),
      image('thread.so', '0x5000', 0x10), image('high.so', '0x7fff00001000', 0x1000),
      image('freeze.so'), { type: 'proguard', uuid: 'a-b' }, null,
    ] },
  });
  assert.deepEqual(debug_meta.images.map((i) => i.code_file ?? i.type),
    ['first.so', 'thread.so', 'high.so', 'freeze.so', 'proguard']);
  for (const odd of [null, 5, 'x', { debug_meta: { images: 3 } }, { debug_meta: { images: [1] }, threads: 7, exception: { values: 'x' } }]) {
    assert.equal(clean(odd), undefined);
  }
});

test('paths lose their folders; what explains a crash stays', () => {
  const frame = {
    function: '_HomeState.build', lineno: 12, abs_path: 'package:cinemakom/a.dart', filename: 'a.dart',
    package: '/data/app/~~R4ND0M==/io.github-R4ND0M==/lib/arm64/libapp.so', instruction_addr: '0x7f',
  };
  const left = clean(report(1, {
    exception: { values: [{ type: 'SIGSEGV', value: 'at 0x0', stacktrace: { frames: [frame], registers: { x0: '0x1' } } }] },
    threads: [{ id: 1, name: 'main' }, { id: 2, name: 'OkHttp cdn.example' }],
    breadcrumbs: [{ message: 'http 503', category: 'http' }, { message: 'page Inception' }],
  }));
  assert.deepEqual(left.exception.values[0], {
    type: 'SIGSEGV', stacktrace: { frames: [{ ...frame, package: 'libapp.so' }] },
  });
  assert.deepEqual(left.threads.values, [{ id: 1, name: 'main' }, { id: 2 }]);
  assert.deepEqual(left.breadcrumbs.values, [{ message: 'http 503', category: 'http' }]);
});

test("the app's words are the relay's", () => {
  const kotlin = readFileSync(
    new URL('../android/app/src/main/kotlin/io/github/sharon_xa/cinemakom/ReportFilter.kt', import.meta.url), 'utf8');
  const words = (name) =>
    [...kotlin.split(`val ${name} = setOf(`)[1].split('\n    )')[0].matchAll(/"([A-Za-z]+)"/g)].map((m) => m[1]);
  assert.deepEqual(words('notes').sort(), [...NOTES].sort());
  assert.deepEqual(words('details').sort(), [...DETAILS].sort());
});

test('what isn’t ours is turned away', async () => {
  const body = envelope(['event', report()]);
  assert.equal(await send(body, { headers: { 'x-sentry-auth': 'Sentry sentry_key=other' } }), 403);
  assert.equal(await send(body, { headers: { 'x-sentry-auth': '' } }), 403);
  assert.equal(await send(body, { path: '/' }), 404);
  assert.equal(await send(body, { method: 'GET' }), 404);
  assert.equal(await send('nonsense'), 400);
  assert.equal(await send(body, { headers: { 'content-encoding': 'gzip' }, zip: false }), 400);
  assert.equal(await send(envelope(['event', report(1, { tags: undefined })])), 200);
  assert.equal(await send(envelope(['event', report(1, { event_id: 'x' })])), 200);
  assert.equal(got.length, 0);
});

test('too big, zipped or not', async () => {
  assert.equal(await send('x'.repeat(forTests.LIMITS.zipped + 1), { zip: false }), 413);
  const bomb = 'x'.repeat(50_000_000);
  assert.ok(gzipSync(bomb).length < forTests.LIMITS.zipped);
  assert.equal(await send(bomb), 413);
  assert.equal(got.length, 0);
});

test('the same ID once', async () => {
  for (let i = 0; i < 3; i++) assert.equal(await send(envelope(['event', report()])), 200);
  assert.equal(got.length, 1);
});

test('one address is held after 60 in ten minutes, others are not', async () => {
  env.LIMITS = { perKind: 1000 };
  for (let i = 0; i < 60; i++) assert.equal(await send(envelope(['event', report(i)])), 200);
  assert.equal(await send(envelope(['event', report(99)])), 429);
  assert.equal(await send(envelope(['event', report(99)]), { from: '5.6.7.8' }), 200);
  assert.equal(got.length, 61);
});

test('40 of one kind a day leave room for others; 150 in all', async () => {
  let n = 0;
  const from = () => ({ from: `10.0.0.${n % 250}` });
  for (let i = 0; i < 50; i++) await send(envelope(['event', report(++n)]), from());
  assert.equal(got.length, 40);
  for (let i = 0; i < 200; i++) {
    const other = { exception: { values: [{ type: `Error${i}` }] } };
    assert.equal(await send(envelope(['event', report(++n, other)]), from()), 200);
  }
  assert.equal(got.length, 150);
});

test('nothing that says who is stored, and old days go', async () => {
  await env.DB.prepare('INSERT INTO counts VALUES (?1, ?2, 1)').bind('2020-01-01', 'all').run();
  await send(envelope(['event', report()]));
  const rows = env.DB.all();
  assert.equal(rows.length, 3);
  assert.ok(!JSON.stringify(rows).includes('1.2.3.4') && !JSON.stringify(rows).includes('2020'));
});

test('Sentry down: tried three times; refused: once; the database down: sent', async () => {
  answers = [500, 503];
  assert.equal(await send(envelope(['event', report(1)])), 200);
  assert.equal(got.length, 3);
  answers = [429];
  await send(envelope(['event', report(2)]));
  assert.equal(got.length, 4);
  env.DB = { prepare: () => { throw new Error('down'); } };
  await send(envelope(['event', report(3)]));
  assert.equal(got.length, 5);
});

test('Linux: the desktop and the graphics driver, as one word each', () => {
  const tags = (more) => clean(report(1, { platform: 'native', tags: { step: 'home', ...more } })).tags;
  assert.deepEqual(tags({ desktop: 'X-Cinnamon', gpu: 'i915+nvidia' }), {
    step: 'home', desktop: 'X-Cinnamon', gpu: 'i915+nvidia',
  });
  assert.deepEqual(tags({ desktop: '/home/someone', gpu: 'a film I watched' }), { step: 'home' });
});
