/**
 * The relay for crash reports (docs/CRASHES.md §4): a Cloudflare Worker
 * between the app and Sentry. It copies what a report may hold (§5.3) and
 * drops the rest, never passes on who sent it, and keeps the month under
 * Sentry's free 5,000. It logs nothing.
 *
 * The app throws a report away on any HTTP error and keeps it only when the
 * connection fails, so a good report is answered 200 before Sentry has it,
 * and the relay is what tries again.
 *
 * Settings: SENTRY_DSN (a secret), PUBLIC_KEY (the meaningless key in the
 * app's address), DB (a D1 database made with schema.sql).
 */

const LIMITS = {
  zipped: 300_000,
  unzipped: 1_000_000,
  // One address in ten minutes, which can be many homes behind one provider;
  // in memory only, never stored.
  perAddress: 60,
  // One kind of crash a day, so a bad release can't push out the others.
  perKind: 40,
  // 30 days of it is 4,500.
  perDay: 150,
};
const TEN_MINUTES = 600_000;

// --- What a report may hold. ReportFilter.kt has the same list. ---

const text = (max, pattern) => (v) =>
  typeof v === 'string' && v.length <= max && (!pattern || pattern.test(v)) ? v : undefined;
const number = (v) => (typeof v === 'number' && Number.isFinite(v) ? v : undefined);
const flag = (v) => (typeof v === 'boolean' ? v : undefined);
/** A path's last part, if it's named like code: the folders hold a name made
 * when the app was installed, or a person's. */
const file = text(120, /^[\w.+@:$[\]-]+$/);
const base = (v) => (typeof v === 'string' ? file(v.slice(v.lastIndexOf('/') + 1)) : undefined);
const word = text(80, /^[\w.+-]*$/);
const address = text(20, /^0x[0-9a-fA-F]+$/);
/** What code is called: `a.b.C$1.<init>`, `std::map<int, int>`. */
const code = text(300, /^[^/\\\n\r]*$/);
const type = text(330, /^[\w$.<>?]{1,80}(, [\w$.<>?]{1,80}){0,3}$/);
const digits = text(12, /^\d+$/);

// Cloudflare gives a request 10 ms of CPU, and a big report goes through this
// a thousand times: it walks what came, usually fewer fields than the shape.
const only = (shape) => {
  const allowed = new Map(Object.entries(shape));
  return (v) => {
    if (v === null || typeof v !== 'object' || Array.isArray(v)) return undefined;
    const out = {};
    let any = false;
    for (const key of Object.keys(v)) {
      const kept = allowed.get(key)?.(v[key]);
      if (kept === undefined) continue;
      out[key] = kept;
      any = true;
    }
    return any ? out : undefined;
  };
};
const list = (most, of, { last = false } = {}) => (v) => {
  if (!Array.isArray(v)) return undefined;
  const kept = (last ? v.slice(-most) : v.slice(0, most)).map(of).filter((x) => x !== undefined);
  return kept.length ? kept : undefined;
};
/** Sentry writes a list as `{values: […]}` or as it is. */
const values = (most, of, options) => (v) => {
  const kept = list(most, of, options)(Array.isArray(v) ? v : v?.values);
  return kept && { values: kept };
};

const THREAD =
  /^(main|\d+\.(ui|raster|io|platform|profiler)|io\.flutter.*|Dart.*|ExoPlayer:[A-Za-z:]+|RenderThread|Binder:.*|HwBinder:.*|FinalizerDaemon|FinalizerWatchdogDaemon|ReferenceQueueDaemon|HeapTaskDaemon|Signal Catcher|WM\.task-\d+|MediaCodec.*|CodecLooper|AudioTrack.*|mali-.*|Jit thread.*)$/;

export const NOTES = [
  'app', 'page', 'player', 'phase', 'quality', 'engine', 'recover', 'network', 'http', 'download',
  'memory',
];
export const DETAILS = [
  'detached', 'resumed', 'inactive', 'hidden', 'paused', 'language', 'home', 'search', 'library',
  'downloads', 'settings', 'title', 'list', 'watch', 'log', 'other', 'open', 'close', 'error',
  'loading', 'ready', 'recovering', 'failed', 'ended', 'unknown', 'reachable', 'noNetwork',
  'unreachable', 'queued', 'running', 'checking', 'complete',
];
const note = (v) => {
  if (typeof v !== 'string') return undefined;
  const [first, ...rest] = v.split(' ');
  const fine =
    NOTES.includes(first) &&
    rest.length <= 2 &&
    rest.every((w) => DETAILS.includes(w) || /^\d{1,6}$/.test(w));
  return fine ? v : undefined;
};

const when = (v) => number(v) ?? text(40, /^[\dT:.Z+-]+$/)(v);

const stacktrace = only({
  frames: list(100, only({
    function: code,
    module: code,
    filename: base,
    abs_path: text(300, /^(package|dart):/),
    package: base,
    lineno: number,
    colno: number,
    platform: word,
    in_app: flag,
    native: flag,
    image_addr: address,
    symbol_addr: address,
    instruction_addr: address,
    // An ANR's: an address in the library with this debug ID.
    addr_mode: text(50, /^(abs|rel(:[0-9a-f-]+)?)$/),
  }), { last: true }),
  snapshot: flag,
  instruction_addr_adjustment: word,
});

const crumb = only({ timestamp: when, category: word, message: note, level: word });

const cleanEvent = only({
  event_id: text(32, /^[0-9a-f]{32}$/),
  timestamp: when,
  platform: word,
  level: word,
  release: text(80, /^io\.github\.sharon_xa\.cinemakom(\.\w+)?@[\w.+-]+$/),
  dist: digits,
  environment: word,
  sdk: only({ name: word, version: word }),
  tags: only({
    step: word,
    seconds: text(12, /^-?\d+$/),
    memory_mb: digits,
    ui: word,
    apk: word,
    language: text(2, /^(ar|en)$/),
    commit: text(40, /^[0-9a-f]+$/),
    low_ram: text(3, /^yes$/),
    // Linux: GNOME, and i915+nvidia.
    desktop: word,
    gpu: word,
  }),
  contexts: only({
    device: only({
      manufacturer: text(80),
      brand: text(80),
      model: text(80),
      archs: list(8, word),
      memory_size: number,
      free_memory: number,
      low_memory: flag,
      storage_size: number,
      free_storage: number,
      simulator: flag,
    }),
    os: only({ name: word, version: text(80) }),
    app: only({ app_version: word, app_build: word, in_foreground: flag }),
  }),
  exception: values(10, only({
    type,
    module: type,
    thread_id: number,
    mechanism: only({
      type: word,
      handled: flag,
      // Not how one wraps another (exception_id, parent_id): with them
      // Sentry names the report after the outermost, a RuntimeException.
      meta: only({ signal: only({ number, code: number, name: word, code_name: word }) }),
    }),
    stacktrace,
  })),
  threads: values(300, only({
    id: number,
    name: text(80, THREAD),
    crashed: flag,
    current: flag,
    main: flag,
    state: word,
    stacktrace,
  })),
  debug_meta: only({
    images: list(1500, only({
      type: word,
      uuid: word,
      debug_id: word,
      code_id: word,
      debug_file: base,
      code_file: base,
      image_addr: address,
      image_size: number,
      arch: word,
    })),
  }),
  breadcrumbs: values(50, (v) => {
    const kept = crumb(v);
    return kept?.message ? kept : undefined;
  }, { last: true }),
  fingerprint: list(3, text(60, /^(\{\{ default \}\}|[\w-]+-anr)$/)),
});

/** The libraries [event]'s traces point into, and those without an address
 * (a freeze's, R8's mapping). A phone's crash lists all 450 that were loaded:
 * Sentry has no use for the others, and cleaning them took half the CPU. */
function usedImages(event) {
  const images = event.debug_meta?.images;
  if (!Array.isArray(images)) return event;
  const at = [];
  for (const part of [event.exception, event.threads]) {
    const all = Array.isArray(part) ? part : part?.values;
    if (!Array.isArray(all)) continue;
    for (const one of all) {
      const frames = one?.stacktrace?.frames;
      if (!Array.isArray(frames)) continue;
      for (const f of frames) {
        if (typeof f?.instruction_addr === 'string') at.push(Number(f.instruction_addr));
      }
    }
  }
  // Sorted, so each library takes ten steps and not all 700 addresses.
  const sorted = Float64Array.from(at).sort();
  const used = images.filter((image) => {
    if (typeof image?.image_addr !== 'string' || !image.image_size) return true;
    const from = Number(image.image_addr);
    let low = 0;
    let high = sorted.length;
    while (low < high) {
      const middle = (low + high) >> 1;
      if (sorted[middle] < from) low = middle + 1;
      else high = middle;
    }
    return sorted[low] < from + image.image_size;
  });
  return { ...event, debug_meta: { images: used } };
}

/** The report as it may leave, or `undefined`: not a crash report of ours. */
export function clean(event) {
  const kept = event && cleanEvent(usedImages(event));
  if (!kept?.event_id || !kept.tags || !(kept.exception || kept.threads)) return undefined;
  // Without an address in it, Sentry looks up where the request came from and
  // adds the city, whatever the project's privacy settings say. Ours comes
  // from a Cloudflare server near the person. This one is nowhere.
  return { ...kept, user: { ip_address: '0.0.0.0' } };
}

// --- Reading what the app sent ---

/** The events in a Sentry envelope: a header line, then for each item its
 * own header line and its bytes. Anything else in it is left out. */
export function events(bytes) {
  const decoder = new TextDecoder();
  const found = [];
  let at = 0;
  const line = () => {
    let end = bytes.indexOf(10, at);
    if (end < 0) end = bytes.length;
    const read = decoder.decode(bytes.subarray(at, end));
    at = end + 1;
    return read;
  };
  JSON.parse(line());
  while (at < bytes.length && found.length < 5) {
    const head = line();
    if (!head.trim()) continue;
    const { type: kind, length } = JSON.parse(head);
    let body;
    if (Number.isInteger(length) && length >= 0) {
      body = decoder.decode(bytes.subarray(at, at + length));
      at += length + 1;
    } else {
      body = line();
    }
    if (kind === 'event') found.push(JSON.parse(body));
  }
  return found;
}

/** The body, or `undefined` once it's bigger than allowed, zipped or not: a
 * small file can unzip to gigabytes. */
async function read(request) {
  if (Number(request.headers.get('content-length') ?? 0) > LIMITS.zipped) return undefined;
  if (!request.body) return new Uint8Array();
  const upTo = (most) => {
    let size = 0;
    return new TransformStream({
      transform(chunk, controller) {
        size += chunk.byteLength;
        if (size > most) controller.error(new RangeError('too big'));
        else controller.enqueue(chunk);
      },
    });
  };
  let stream = request.body.pipeThrough(upTo(LIMITS.zipped));
  if (request.headers.get('content-encoding') === 'gzip') {
    stream = stream.pipeThrough(new DecompressionStream('gzip')).pipeThrough(upTo(LIMITS.unzipped));
  }
  try {
    return new Uint8Array(await new Response(stream).arrayBuffer());
  } catch (e) {
    if (e instanceof RangeError) return undefined;
    throw e;
  }
}

// --- Limits ---

const addresses = new Map();

function tooMany(from, now, most) {
  for (const [key, seen] of addresses) if (now - seen.since > TEN_MINUTES) addresses.delete(key);
  const seen = addresses.get(from) ?? { since: now, count: 0 };
  seen.count++;
  addresses.set(from, seen);
  return seen.count > most;
}

/** The same crash, for [LIMITS.perKind]. */
function kindOf(event) {
  const e = event.exception?.values.at(-1);
  const frames = e?.stacktrace?.frames ?? [];
  const top = frames.slice(-3).map((f) => `${f.module ?? f.package ?? ''}.${f.function ?? ''}`);
  return [event.release, e?.type, ...(top.length ? top : [event.tags.step])].join('|').slice(0, 500);
}

/** Whether there's room for [event] today, and it's new: a Java crash can be
 * sent twice with one ID. If the database fails, a report is worth more than
 * the count. */
async function room(env, event, now, limits) {
  const day = new Date(now).toISOString().slice(0, 10);
  const count = async (key) =>
    (await env.DB.prepare(
      'INSERT INTO counts (day, key, n) VALUES (?1, ?2, 1) ' +
        'ON CONFLICT (day, key) DO UPDATE SET n = n + 1 RETURNING n',
    ).bind(day, key).first()).n;
  try {
    if ((await count(`id ${event.event_id}`)) > 1) return false;
    if ((await count(`kind ${kindOf(event)}`)) > limits.perKind) return false;
    const n = await count('all');
    if (n === 1) {
      const before = new Date(now - 2 * 86_400_000).toISOString().slice(0, 10);
      await env.DB.prepare('DELETE FROM counts WHERE day < ?1').bind(before).run();
    }
    return n <= limits.perDay;
  } catch {
    return true;
  }
}

// --- On to Sentry ---

async function pass(env, event, waits = [0, 2000, 8000]) {
  const dsn = new URL(env.SENTRY_DSN);
  const project = dsn.pathname.slice(1);
  const body = JSON.stringify(event);
  const envelope =
    `${JSON.stringify({ event_id: event.event_id })}\n` +
    `${JSON.stringify({ type: 'event', length: new TextEncoder().encode(body).length })}\n${body}\n`;
  for (const wait of waits) {
    if (wait) await new Promise((done) => setTimeout(done, wait));
    try {
      const answer = await fetch(`${dsn.protocol}//${dsn.host}/api/${project}/envelope/`, {
        method: 'POST',
        // Nothing of the request that came: no address, no user agent.
        headers: {
          'content-type': 'application/x-sentry-envelope',
          'x-sentry-auth': `Sentry sentry_version=7, sentry_client=cinemakom-relay/1, sentry_key=${dsn.username}`,
        },
        body: envelope,
      });
      await answer.body?.cancel();
      // Refused for good: asking again changes nothing.
      if (answer.status < 500) return answer.ok;
    } catch {
      // No connection: once more.
    }
  }
  return false;
}

const say = (status, body = {}, headers = {}) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json', ...headers },
  });

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (request.method !== 'POST' || !/^\/api\/\d+\/envelope\/?$/.test(url.pathname)) return say(404);
    const key =
      /sentry_key=(\w+)/.exec(request.headers.get('x-sentry-auth') ?? '')?.[1] ??
      url.searchParams.get('sentry_key');
    if (key !== env.PUBLIC_KEY) return say(403);
    const limits = { ...LIMITS, ...env.LIMITS };
    const now = Date.now();
    if (tooMany(request.headers.get('cf-connecting-ip') ?? '', now, limits.perAddress)) {
      return say(429, {}, { 'retry-after': '600' });
    }
    let found;
    try {
      const bytes = await read(request);
      if (!bytes) return say(413);
      found = events(bytes).map(clean).filter(Boolean);
    } catch {
      return say(400);
    }
    for (const event of found) {
      if (await room(env, event, now, limits)) ctx.waitUntil(pass(env, event, env.WAITS));
    }
    // Also when it was dropped: the app has nothing more to do with it.
    return say(200, found[0] ? { id: found[0].event_id } : {});
  },
};

export const forTests = { LIMITS, reset: () => addresses.clear() };
