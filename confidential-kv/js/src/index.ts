// `kv(calimero)`: the Confidential KV client, generated from the KV's ABI (./generated), on a
// signed-in mero-js `Calimero` (`await Calimero.fromEnv()`).

import type { CalimeroClient } from '@calimero-network/mero-js';
import { ConfidentialKvClient, type AppTransport } from './generated/client.js';

export * from './generated/client.js';

/** Which store `kv()` binds, and what it requires of the store's instance, checked on first use. */
export interface KvOptions {
  /** The store's app id; default `CALIMERO_KV_STORE`. */
  store?: string;
  /** The oldest KV release to talk to, e.g. `'0.3.0'`. */
  minVersion?: string;
  /** Only an instance pinned to its package and publisher (its record has a `lineage`). */
  pinned?: boolean;
}

/** `kv()` refused the store's instance: `RELEASE_TOO_OLD` (below `minVersion`) or `NOT_PINNED` (no `lineage`). */
export class KvReleaseRefused extends Error {
  constructor(readonly code: 'RELEASE_TOO_OLD' | 'NOT_PINNED', message: string) {
    super(message);
    this.name = 'KvReleaseRefused';
  }
}

const VERSION = /^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$/;

/** The Confidential KV store `options.store` on `calimero.client`, held to `options` on its first call or view. */
export function kv(calimero: { readonly client: CalimeroClient }, options: KvOptions = {}): ConfidentialKvClient<AppTransport> {
  const store = options.store || globalThis.process?.env?.CALIMERO_KV_STORE;
  if (!store) throw new Error("CALIMERO_KV_STORE is not set: set it to the store's app id, or pass kv(calimero, { store })");
  if (options.minVersion !== undefined) versionKey(options.minVersion, 'minVersion');
  const transport = options.minVersion === undefined && !options.pinned ? calimero.client : checked(calimero.client, store, options);
  return new ConfidentialKvClient(transport, store);
}

/** `client` as a transport that reads the instance once, before its first call or view, and refuses per `options`. */
function checked(client: CalimeroClient, app: string, options: KvOptions): AppTransport {
  let verified: Promise<void> | undefined;
  const verify = () => {
    verified ??= verifyInstance(client, app, options).catch((error: unknown) => {
      verified = undefined;
      throw error;
    });
    return verified;
  };
  return {
    apps: {
      call: async (args, opts) => (await verify(), client.apps.call(args, opts)),
      view: async (args, opts) => (await verify(), client.apps.view(args, opts)),
    },
    events: (id, from, signal) => client.events(id, from, signal),
  };
}

async function verifyInstance(client: CalimeroClient, app: string, { minVersion, pinned }: KvOptions): Promise<void> {
  const { release, lineage } = await client.apps.get({ app });
  if (minVersion !== undefined && (!release || compareVersions(release.version, minVersion) < 0)) {
    throw new KvReleaseRefused('RELEASE_TOO_OLD', `the store runs ${release?.version ?? 'no release'}, older than the required minVersion ${minVersion}`);
  }
  if (pinned && !lineage) throw new KvReleaseRefused('NOT_PINNED', "pinned was required but the store's instance has no lineage");
}

/** `a` against `b` as semver orders them: a pre-release before its release, build metadata ignored. */
function compareVersions(a: string, b: string): number {
  const [x, y] = [versionKey(a, 'release.version'), versionKey(b, 'minVersion')];
  for (let i = 0; i < 3; i++) if (x.core[i] !== y.core[i]) return x.core[i]! - y.core[i]!;
  if (!x.pre.length || !y.pre.length) return y.pre.length - x.pre.length;
  for (let i = 0; i < Math.max(x.pre.length, y.pre.length); i++) {
    const [p, q] = [x.pre[i], y.pre[i]];
    if (p === undefined || q === undefined) return p === undefined ? -1 : 1;
    if (p === q) continue;
    const [pn, qn] = [/^\d+$/.test(p), /^\d+$/.test(q)];
    if (pn && qn) return Number(p) - Number(q);
    if (pn !== qn) return pn ? -1 : 1;
    return p < q ? -1 : 1;
  }
  return 0;
}

function versionKey(version: string, what: string): { core: number[]; pre: string[] } {
  const match = VERSION.exec(version);
  if (!match) throw new Error(`${what} is ${JSON.stringify(version)}, not a version like 0.3.0`);
  return { core: match.slice(1, 4).map(Number), pre: match[4]?.split('.') ?? [] };
}
