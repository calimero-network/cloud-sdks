"""
`ai(calimero)` and `AiClient.complete`: one request through the generated client,
then its result read until it lands, on a clock the test moves. Synthetic data only.
"""

from types import SimpleNamespace

import pytest

import calimero_private_inference as module
from calimero_private_inference import AiClient, ai

ANSWER = {
    "message": {"role": "assistant", "content": "Hello."},
    "finish_reason": "stop",
    "usage": {"prompt_tokens": 3, "completion_tokens": 2, "total_tokens": 5},
}


def completion(status, **more):
    return {
        "requestId": "req-1",
        "model": "m",
        "status": status,
        "answer": None,
        "error": None,
        "createdAt": "1",
        **more,
    }


class App:
    """The generated client's `complete` and `result`, answering each `result` with
    the next of `results` (the last one again once they run out)."""

    def __init__(self, *results):
        self.results = list(results)
        self.requests = []
        self.reads = []

    def complete(self, request):
        self.requests.append(request)
        return "req-1"

    def result(self, request_id, *, consistency=None):
        self.reads.append((request_id, consistency))
        return self.results.pop(0) if len(self.results) > 1 else self.results[0]


class Apps:
    """`client.json.apps` of a signed-in client, recording each view."""

    def __init__(self):
        self.views = []

    def view(self, **request):
        self.views.append(request)
        return {"result": ["m"], "index": 3}


@pytest.fixture
def waits(monkeypatch):
    """The waits `complete` sleeps, on a clock that only they move."""
    waits = []
    monkeypatch.setattr(module.time, "monotonic", lambda: sum(waits))
    monkeypatch.setattr(module.time, "sleep", waits.append)
    return waits


@pytest.fixture
def calimero():
    apps = Apps()
    return SimpleNamespace(client=SimpleNamespace(json=SimpleNamespace(apps=apps))), apps


def test_sends_the_chat_request_and_answers_the_message_and_usage(waits):
    app = App(completion("done", answer=ANSWER))
    answer = AiClient(app).complete("m", [{"role": "user", "content": "Hi"}], max_tokens=64, temperature=0.2)
    assert answer == ANSWER
    assert app.requests == [
        {
            "model": "m",
            "messages": [{"role": "user", "content": "Hi"}],
            "max_tokens": 64,
            "temperature": 0.2,
            "tools": None,
            "tool_choice": None,
            "stream": None,
            "callback": None,
        }
    ]
    assert app.reads == [("req-1", "strong")]
    assert waits == []


def test_reads_again_backing_off_while_pending(waits):
    app = App(completion("pending"), completion("pending"), completion("done", answer=ANSWER))
    assert AiClient(app).complete("m", [{"role": "user", "content": "Hi"}]) == ANSWER
    assert waits == [0.25, 0.5]


def test_raises_why_a_failed_request_failed(waits):
    app = App(completion("failed", error="model overloaded"))
    with pytest.raises(RuntimeError, match="req-1 failed: model overloaded"):
        AiClient(app).complete("m", [{"role": "user", "content": "Hi"}])


def test_gives_up_after_the_timeout_naming_the_request(waits):
    app = App(completion("pending"))
    with pytest.raises(TimeoutError, match="req-1 is still pending after 10"):
        AiClient(app).complete("m", [{"role": "user", "content": "Hi"}], timeout=10)
    assert sum(waits) <= 10
    assert waits == [0.25, 0.5, 1, 2, 2, 2, 2]


def test_ai_binds_the_endpoint_variable_on_the_signed_in_client(calimero, monkeypatch):
    monkeypatch.setenv("CALIMERO_INFERENCE_ENDPOINT", "inf-1")
    calimero, apps = calimero
    assert ai(calimero).app.models() == ["m"]
    assert [v["app"] for v in apps.views] == ["inf-1"]


def test_ai_binds_the_endpoint_it_is_given_over_the_variable(calimero, monkeypatch):
    monkeypatch.setenv("CALIMERO_INFERENCE_ENDPOINT", "inf-1")
    calimero, apps = calimero
    ai(calimero, "inf-2").app.models()
    assert [v["app"] for v in apps.views] == ["inf-2"]


def test_ai_without_an_endpoint_names_the_variable(calimero, monkeypatch):
    monkeypatch.delenv("CALIMERO_INFERENCE_ENDPOINT", raising=False)
    with pytest.raises(ValueError, match="CALIMERO_INFERENCE_ENDPOINT"):
        ai(calimero[0])
