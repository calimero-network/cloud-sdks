# calimero-confidential-kv

The typed client for Confidential KV, on [mero-py](https://pypi.org/project/mero-py/).
Its version is the KV release whose ABI it is generated from.

```bash
pip install calimero-confidential-kv
```

```python
from calimero import Calimero
from calimero_confidential_kv import kv

# Calimero.from_env() reads CALIMERO_CLUSTER, CALIMERO_API_KEY and CALIMERO_MIN_RELEASE; kv() reads CALIMERO_KV_STORE.
store = kv(Calimero.from_env())
store.set("default", "flags/beta", "on")
entry = store.get("default", "flags/beta")  # {"value", "version", ...} or None
```

`kv(calimero, "<store>")` binds another store.
`kv(calimero, min_version="0.3.0", pinned=True)` makes the first call or view read the store's instance record and raise `KvReleaseRefused` when its release is older than `min_version` (`code` `RELEASE_TOO_OLD`) or, with `pinned`, when the record has no `lineage` (`code` `NOT_PINNED`).
The types are in `calimero_confidential_kv.client`, for example `EntryView`.
