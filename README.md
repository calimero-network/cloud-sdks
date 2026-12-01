# Calimero Cloud SDKs

Typed clients for Calimero Cloud's products, for services that call them with an API key.
Each client is generated from the ABI of a product release and published to npm and PyPI at that release's version.

| Product | npm | PyPI |
| --- | --- | --- |
| Confidential KV | `@calimero-network/confidential-kv` | `calimero-confidential-kv` |
| Private Inference | none yet | `calimero-private-inference` |

## Use

The clients run on mero-js and mero-py.
`Calimero.fromEnv()` reads `CALIMERO_CLUSTER`, `CALIMERO_API_KEY` and `CALIMERO_MIN_RELEASE` (the console's Connect tab prints them), and `kv()` reads `CALIMERO_KV_STORE`.

```bash
npm install @calimero-network/mero-js @calimero-network/confidential-kv
```

```ts
import { Calimero } from '@calimero-network/mero-js';
import { kv } from '@calimero-network/confidential-kv';

const store = kv(await Calimero.fromEnv());
await store.set({ bucket: 'default', key: 'flags/beta', value: 'on' });
const entry = await store.get({ bucket: 'default', key: 'flags/beta' }); // { value, version, ... } or null
```

```bash
pip install calimero-confidential-kv
```

```python
from calimero import Calimero
from calimero_confidential_kv import kv

store = kv(Calimero.from_env())
store.set("default", "flags/beta", "on")
entry = store.get("default", "flags/beta")
```

Each package's README has the options, for example a minimum store release.

## Layout

```text
<product>/
  abi/<version>.json       a release's ABI, as the product's repository records it
  abi/<version>.core-tag   the core release that release builds on: its meroctl generates the clients
  js/                      npm @calimero-network/<product>, src/generated/ by meroctl, the rest by hand
  py/                      PyPI calimero-<product>, <module>/client.py by meroctl, the rest by hand
scripts/client.sh          gen | check | test | pack | version <product>
```

A product may ship only one of `js/` and `py/`.
`scripts/client.sh gen <product>` regenerates its clients from its newest ABI and stamps that version into `package.json` and `pyproject.toml`, with the mero-js and mero-py floors at its core tag.
It needs node, npm and python3, and downloads meroctl from core's release, checked against its SHA256SUMS.

## How a release gets here

1. A product release reaches production in its own repository.
   That release workflow opens a pull request here adding `<product>/abi/<version>.json` and `<version>.core-tag`, for the products that have a directory here.
2. Its CI fails until the clients match the new ABI: run `scripts/client.sh gen <product>` on that branch, adapt the hand-written code and tests if the ABI broke them, and push.
   CI runs `client.sh check` (regenerate, then no diff and no new file), each client's typecheck and tests, a pack, and `scripts/client-test.sh` (the script itself, on fixtures).
3. Merging publishes.
   [`release.yml`](.github/workflows/release.yml) sees the added ABI, packs the clients with no token (`npm ci --ignore-scripts`, hash-pinned Python build tools, `SHA256SUMS`), then publishes them from environment `release` with trusted publishing: npm with provenance, PyPI through `pypa/gh-action-pypi-publish`.
   It checks each package's name and version against `@calimero-network/<product>` and `calimero-<product>` first, and skips a version a registry holds already.
   To re-run one product, run the workflow by hand with its directory name.

`master` is the release branch: changes land through pull requests.

## What the organization configures

In this repository:

- Environment `release`, limited to the `master` branch, with required reviewers if a person should approve each publish.
- Repository variable `PUBLISH_CLIENTS` set to `true`.
  Until then a merge packs and publishes nothing.
- On npm, each package needs one manual first publish by an owner of the `@calimero-network` scope, then a trusted publisher: repository `calimero-network/cloud-sdks`, workflow `release.yml`, environment `release`.
- On PyPI, a pending trusted publisher per project (for example `calimero-confidential-kv`) with the same repository, workflow and environment.

In the product repository (mdma):

- A GitHub App installed on `calimero-network/cloud-sdks` with contents and pull requests read and write.
- Secrets `CLOUD_SDKS_APP_ID` and `CLOUD_SDKS_APP_KEY` (its private key) available to the release workflow.
  Without them the release skips the pull request here with a notice.

## License

MIT.
