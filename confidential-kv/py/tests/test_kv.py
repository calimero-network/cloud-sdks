from types import SimpleNamespace

import pytest
from calimero_confidential_kv import ConfidentialKvClient, KvReleaseRefused, kv

LINEAGE = {"package": "com.calimero.confidential-kv", "signerId": "did:key:z", "floor": "0.3.0"}


class Apps:
    """A signed-in client's `json.apps` whose store `kv-1` runs `version`, then answers every call and view `7`."""

    def __init__(self, version=None, lineage=None):
        self.record = {"appId": "kv-1"}
        if version:
            self.record["release"] = {"package": "com.calimero.confidential-kv", "version": version}
        if lineage:
            self.record["lineage"] = lineage
        self.sent = []

    def get(self, *, app):
        self.sent.append(("get", app))
        return self.record

    def call(self, *, app, method, **_):
        self.sent.append(("call", app, method))
        return {"index": 3, "result": "7", "events": []}

    def view(self, *, app, method, **_):
        self.sent.append(("view", app, method))
        return {"index": 3, "result": "7"}


def node(version=None, lineage=None):
    apps = Apps(version, lineage)
    return apps, SimpleNamespace(client=SimpleNamespace(json=SimpleNamespace(apps=apps)))


def test_kv_binds_calimero_kv_store_reading_no_instance_record(monkeypatch):
    monkeypatch.setenv("CALIMERO_KV_STORE", "kv-1")
    apps, calimero = node()
    store = kv(calimero)
    assert isinstance(store, ConfidentialKvClient)
    assert store.set("b", "k", "v") == "7"
    assert apps.sent == [("call", "kv-1", "set")]


def test_kv_binds_the_store_it_is_given_over_the_environment(monkeypatch):
    monkeypatch.setenv("CALIMERO_KV_STORE", "kv-1")
    apps, calimero = node()
    kv(calimero, "kv-2").get("b", "k")
    assert apps.sent == [("view", "kv-2", "get")]


def test_kv_names_calimero_kv_store_when_no_store_is_set(monkeypatch):
    monkeypatch.delenv("CALIMERO_KV_STORE", raising=False)
    with pytest.raises(ValueError, match="CALIMERO_KV_STORE is not set"):
        kv(node()[1])


def test_kv_refuses_a_release_older_than_min_version():
    apps, calimero = node("0.2.2")
    store = kv(calimero, "kv-1", min_version="0.3.0")
    with pytest.raises(KvReleaseRefused, match=r"0\.2\.2.*0\.3\.0") as refused:
        store.set("b", "k", "v")
    assert refused.value.code == "RELEASE_TOO_OLD"
    assert apps.sent == [("get", "kv-1")]


@pytest.mark.parametrize(
    ("version", "minimum", "passes"),
    [
        ("0.3.0-rc.2", "0.3.0", False),
        ("0.10.0", "0.9.0", True),
        ("0.3.0-rc.10", "0.3.0-rc.9", True),
        (None, "0.3.0", False),
    ],
)
def test_kv_orders_versions_as_semver(version, minimum, passes):
    store = kv(node(version)[1], "kv-1", min_version=minimum)
    if passes:
        assert store.set("b", "k", "v") == "7"
    else:
        with pytest.raises(KvReleaseRefused):
            store.set("b", "k", "v")


def test_kv_pinned_refuses_an_instance_without_lineage():
    apps, calimero = node("0.3.0")
    with pytest.raises(KvReleaseRefused) as refused:
        kv(calimero, "kv-1", pinned=True).set("b", "k", "v")
    assert refused.value.code == "NOT_PINNED"
    assert apps.sent == [("get", "kv-1")]


def test_kv_passes_a_new_enough_pinned_release_reading_the_instance_once():
    apps, calimero = node("0.3.0", LINEAGE)
    store = kv(calimero, "kv-1", min_version="0.3.0", pinned=True)
    assert store.set("b", "k", "v") == "7"
    assert store.get("b", "k") == "7"
    assert apps.sent == [("get", "kv-1"), ("call", "kv-1", "set"), ("view", "kv-1", "get")]


def test_kv_reads_the_instance_again_after_a_refusal():
    apps, calimero = node("0.2.2")
    store = kv(calimero, "kv-1", min_version="0.3.0")
    with pytest.raises(KvReleaseRefused):
        store.set("b", "k", "v")
    apps.record["release"]["version"] = "0.3.0"
    assert store.set("b", "k", "v") == "7"


def test_kv_rejects_a_min_version_that_is_not_a_version():
    with pytest.raises(ValueError, match="min_version"):
        kv(node()[1], "kv-1", min_version="new")
