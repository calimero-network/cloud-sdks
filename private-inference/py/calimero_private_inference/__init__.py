"""`ai(calimero)`: Private Inference in one call, over the client generated from its
ABI (`calimero_private_inference.client`, which holds its types)."""

import os
import time
from typing import TYPE_CHECKING, Optional

from .client import Answer, ChatRequest, Message, PrivateInferenceClient, Tool, ToolChoice

if TYPE_CHECKING:
    from calimero import Calimero

__all__ = ["AiClient", "PrivateInferenceClient", "ai"]

FIRST_WAIT = 0.25  # seconds before reading a result again
MAX_WAIT = 2.0  # the longest wait between reads
TIMEOUT = 120.0  # how long complete() waits for an answer by default


class AiClient:
    """`app` is the generated client, for every method `complete` does not cover
    (`models`, `usage`, ...)."""

    def __init__(self, app: PrivateInferenceClient):
        self.app = app

    def complete(
        self,
        model: str,
        messages: list[Message],
        *,
        max_tokens: Optional[int] = None,
        temperature: Optional[float] = None,
        tools: Optional[list[Tool]] = None,
        tool_choice: Optional[ToolChoice] = None,
        timeout: float = TIMEOUT,
    ) -> Answer:
        """The model's answer to `messages`, as in the OpenAI chat API: its message,
        why it stopped, and the tokens it used."""
        request: ChatRequest = {
            "model": model,
            "messages": messages,
            "max_tokens": max_tokens,
            "temperature": temperature,
            "tools": tools,
            "tool_choice": tool_choice,
            "stream": None,
            "callback": None,
        }
        request_id = self.app.complete(request)
        deadline = time.monotonic() + timeout
        wait = FIRST_WAIT
        while True:
            completion = self.app.result(request_id, consistency="strong")
            answer = completion["answer"]
            if answer:
                return answer
            if completion["status"] == "failed":
                raise RuntimeError(f"inference request {request_id} failed: {completion['error']}")
            if time.monotonic() + wait > deadline:
                raise TimeoutError(
                    f"inference request {request_id} is still pending after"
                    f" {timeout:g} s: read it later with app.result(request_id)"
                )
            time.sleep(wait)
            wait = min(wait * 2, MAX_WAIT)


def ai(calimero: "Calimero", endpoint: Optional[str] = None) -> AiClient:
    """The Private Inference `endpoint` (its app id; default
    `CALIMERO_INFERENCE_ENDPOINT`) on `calimero`'s signed-in client."""
    endpoint = endpoint or os.environ.get("CALIMERO_INFERENCE_ENDPOINT")
    if not endpoint:
        raise ValueError("CALIMERO_INFERENCE_ENDPOINT is not set: set it to the endpoint's app id, or pass one to ai()")
    return AiClient(PrivateInferenceClient(calimero.client, endpoint))
