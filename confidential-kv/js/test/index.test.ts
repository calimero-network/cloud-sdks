import type { Calimero, CalimeroClient } from '@calimero-network/mero-js';
import { afterEach, describe, expect, expectTypeOf, it, vi } from 'vitest';

import { ConfidentialKvClient, kv, KvReleaseRefused } from '../src/index.js';

const LINEAGE = { package: 'com.calimero.confidential-kv', signerId: 'did:key:z', floor: '0.3.0' };

/** A signed-in client whose store `kv-1` runs `version` (with `lineage`) and answers every call and view `7`. */
function node(version?: string, lineage?: object) {
  const client = {
    apps: {
      get: vi.fn(async () => ({ appId: 'kv-1', ...(version ? { release: { package: 'com.calimero.confidential-kv', version } } : {}), ...(lineage ? { lineage } : {}) })),
      call: vi.fn(async () => ({ result: '7', index: 3, events: [] })),
      view: vi.fn(async () => ({ result: null, index: 3 })),
    },
    events: vi.fn(),
  };
  return { client, calimero: { client: client as unknown as CalimeroClient } };
}

const set = (store: ConfidentialKvClient) => store.set({ bucket: 'b', key: 'k', value: 'v' });

const failure = (promise: Promise<unknown>) => promise.then(
  () => { throw new Error('expected a refusal'); },
  (error: unknown) => error,
);

afterEach(() => vi.unstubAllEnvs());

describe('kv(calimero)', () => {
  it('takes what Calimero.fromEnv() returns', () => {
    expectTypeOf<Calimero>().toMatchTypeOf<Parameters<typeof kv>[0]>();
  });

  it('binds CALIMERO_KV_STORE and sends each call to it, reading no instance record', async () => {
    vi.stubEnv('CALIMERO_KV_STORE', 'kv-1');
    const { client, calimero } = node();
    expect(await set(kv(calimero))).toBe('7');
    expect(client.apps.call).toHaveBeenCalledWith(expect.objectContaining({ app: 'kv-1', method: 'set' }), {});
    expect(client.apps.get).not.toHaveBeenCalled();
  });

  it('binds the store it is given over CALIMERO_KV_STORE', async () => {
    vi.stubEnv('CALIMERO_KV_STORE', 'kv-1');
    const { client, calimero } = node();
    await kv(calimero, { store: 'kv-2' }).get({ bucket: 'b', key: 'k' });
    expect(client.apps.view).toHaveBeenCalledWith(expect.objectContaining({ app: 'kv-2', method: 'get' }), {});
  });

  it('names CALIMERO_KV_STORE when no store is set', () => {
    vi.stubEnv('CALIMERO_KV_STORE', '');
    expect(() => kv(node().calimero)).toThrow(/CALIMERO_KV_STORE is not set/);
  });
});

describe('kv(calimero, { minVersion, pinned })', () => {
  it('refuses a release older than minVersion, before the call is sent', async () => {
    const { client, calimero } = node('0.2.2');
    const error = await failure(set(kv(calimero, { store: 'kv-1', minVersion: '0.3.0' })));
    expect(error).toBeInstanceOf(KvReleaseRefused);
    expect(error).toMatchObject({ code: 'RELEASE_TOO_OLD' });
    expect(String(error)).toMatch(/0\.2\.2.*0\.3\.0/);
    expect(client.apps.call).not.toHaveBeenCalled();
  });

  it('orders versions as semver: a pre-release before its release, numbers by value', async () => {
    const refused = await failure(set(kv(node('0.3.0-rc.2').calimero, { store: 'kv-1', minVersion: '0.3.0' })));
    expect(refused).toMatchObject({ code: 'RELEASE_TOO_OLD' });
    expect(await set(kv(node('0.10.0').calimero, { store: 'kv-1', minVersion: '0.9.0' }))).toBe('7');
    expect(await set(kv(node('0.3.0-rc.10').calimero, { store: 'kv-1', minVersion: '0.3.0-rc.9' }))).toBe('7');
  });

  it('refuses an instance with no release when minVersion is set', async () => {
    const error = await failure(set(kv(node().calimero, { store: 'kv-1', minVersion: '0.3.0' })));
    expect(error).toMatchObject({ code: 'RELEASE_TOO_OLD' });
  });

  it('refuses a pinned request when the instance has no lineage', async () => {
    const { client, calimero } = node('0.3.0');
    const error = await failure(set(kv(calimero, { store: 'kv-1', pinned: true })));
    expect(error).toBeInstanceOf(KvReleaseRefused);
    expect(error).toMatchObject({ code: 'NOT_PINNED' });
    expect(client.apps.call).not.toHaveBeenCalled();
  });

  it('passes a new enough pinned release, reading the instance once', async () => {
    const { client, calimero } = node('0.3.0', LINEAGE);
    const store = kv(calimero, { store: 'kv-1', minVersion: '0.3.0', pinned: true });
    expect(await set(store)).toBe('7');
    await store.get({ bucket: 'b', key: 'k' });
    expect(client.apps.call).toHaveBeenCalledTimes(1);
    expect(client.apps.view).toHaveBeenCalledTimes(1);
    expect(client.apps.get).toHaveBeenCalledTimes(1);
  });

  it('reads the instance again after a refusal, so an upgraded store passes', async () => {
    const { client, calimero } = node('0.2.2');
    const store = kv(calimero, { store: 'kv-1', minVersion: '0.3.0' });
    await failure(set(store));
    client.apps.get.mockResolvedValue({ appId: 'kv-1', release: { package: 'com.calimero.confidential-kv', version: '0.3.0' } });
    expect(await set(store)).toBe('7');
    expect(client.apps.get).toHaveBeenCalledTimes(2);
  });

  it('rejects a minVersion that is not a version when kv() is called', () => {
    expect(() => kv(node().calimero, { store: 'kv-1', minVersion: 'new' })).toThrow(/minVersion/);
  });
});
