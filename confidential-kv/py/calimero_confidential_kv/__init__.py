"""`kv(calimero)`: the Confidential KV client, generated from the KV's ABI
(`calimero_confidential_kv.client`, which holds its types), on a signed-in
`Calimero` (`Calimero.from_env()`)."""

import os
import re
from types import SimpleNamespace
from typing import Any, Callable, Optional

from .client import AppErrorCode, ConfidentialKvClient

__all__ = ["AppErrorCode", "ConfidentialKvClient", "KvReleaseRefused", "kv"]

VERSION = re.compile(r"^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$")


class KvReleaseRefused(Exception):
    """`kv()` refused the store's instance: `code` is `RELEASE_TOO_OLD` (below
    `min_version`) or `NOT_PINNED` (its record has no `lineage`)."""

    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code = code


def kv(
    calimero: Any,
    store: Optional[str] = None,
    *,
    min_version: Optional[str] = None,
    pinned: bool = False,
) -> ConfidentialKvClient:
    """The Confidential KV `store` (its app id; default `CALIMERO_KV_STORE`) on
    `calimero.client`. On first use it reads the store's instance and raises
    `KvReleaseRefused` for a release older than `min_version` (e.g. `"0.3.0"`)
    or, with `pinned`, an instance that has no `lineage`."""
    store = store or os.environ.get("CALIMERO_KV_STORE")
    if not store:
        raise ValueError("CALIMERO_KV_STORE is not set: set it to the store's app id, or pass one to kv()")
    if min_version is None and not pinned:
        return ConfidentialKvClient(calimero.client, store)
    floor = _version_key(min_version, "min_version") if min_version else None
    verified = []

    def verify() -> None:
        if not verified:
            _verify_instance(calimero.client, store, floor, min_version, pinned)
            verified.append(True)

    return ConfidentialKvClient(_checked(calimero.client, verify), store)


def _checked(client: Any, verify: Callable[[], None]) -> Any:
    """`client` as the generated client uses it, each call and view held until `verify` passes."""
    apps = client.json.apps

    def held(send: Callable[..., Any]) -> Callable[..., Any]:
        return lambda **kwargs: (verify(), send(**kwargs))[1]

    return SimpleNamespace(json=SimpleNamespace(apps=SimpleNamespace(call=held(apps.call), view=held(apps.view))))


def _version_key(version: str, what: str) -> tuple:
    """`version` ordered as semver does: a pre-release before its release."""
    match = VERSION.match(version)
    if not match:
        raise ValueError(f"{what} is {version!r}, not a version like 0.3.0")
    *core, pre = match.groups()
    ids = [(0, int(i), "") if i.isdigit() else (1, 0, i) for i in (pre or "").split(".")]
    return (tuple(int(n) for n in core), pre is None, ids)


def _verify_instance(client: Any, store: str, floor: Any, min_version: Any, pinned: bool) -> None:
    record = client.json.apps.get(app=store)
    version = (record.get("release") or {}).get("version")
    if floor and (version is None or _version_key(version, "release.version") < floor):
        raise KvReleaseRefused(
            "RELEASE_TOO_OLD",
            f"the store runs {version or 'no release'}, older than the required min_version {min_version}",
        )
    if pinned and not record.get("lineage"):
        raise KvReleaseRefused("NOT_PINNED", "pinned was required but the store's instance has no lineage")
