# @calimero-network/confidential-kv

The typed client for Confidential KV, on [mero-js](https://www.npmjs.com/package/@calimero-network/mero-js).
Its version is the KV release whose ABI it is generated from.

```bash
npm install @calimero-network/mero-js @calimero-network/confidential-kv
```

```ts
import { Calimero } from '@calimero-network/mero-js';
import { kv } from '@calimero-network/confidential-kv';

// Calimero.fromEnv() reads CALIMERO_CLUSTER, CALIMERO_API_KEY and CALIMERO_MIN_RELEASE; kv() reads CALIMERO_KV_STORE.
const store = kv(await Calimero.fromEnv());
await store.set({ bucket: 'default', key: 'flags/beta', value: 'on' });
const entry = await store.get({ bucket: 'default', key: 'flags/beta' }); // { value, version, ... } or null
```

`kv(calimero, { store })` binds another store.
`kv(calimero, { minVersion: '0.3.0', pinned: true })` makes the first call or view read the store's instance record and refuse with a `KvReleaseRefused` when its release is older than `minVersion` (`code` `RELEASE_TOO_OLD`) or, with `pinned`, when the record has no `lineage` (`code` `NOT_PINNED`).
The argument, answer and error types (`EntryView`, `AppErrorCode`, ...) are exported too.
