# calimero-private-inference

The Python client for [Private Inference](https://github.com/calimero-network/mdma/tree/master/products/private-inference): a service asks a Private Inference endpoint for a chat completion.

```sh
pip install calimero-private-inference
```

```python
from calimero import Calimero
from calimero_private_inference import ai

inference = ai(Calimero.from_env())
model = inference.app.models()[0]  # the models the endpoint allows
answer = inference.complete(model, [{"role": "user", "content": "Hello"}])
print(answer["message"]["content"], answer["usage"])
```

`Calimero.from_env()` (from [`mero-py`](https://pypi.org/project/mero-py/)) reads the node, API key and trust settings from the environment.
`ai(calimero)` binds the endpoint in `CALIMERO_INFERENCE_ENDPOINT` (its app id); `ai(calimero, endpoint)` binds another.

`complete(model, messages, ...)` takes the messages of the OpenAI chat API (`system`, `user`, `assistant` and `tool`), and its `max_tokens`, `temperature`, `tools` and `tool_choice` as keywords.
It asks the endpoint, then reads the request's result until the answer lands, waiting longer between reads up to 2 seconds.
It returns the `Answer`: the assistant's `message`, its `finish_reason` and the `usage` in tokens.
A failed request raises `RuntimeError` with why it failed; one still pending after `timeout` seconds (default 120) raises `TimeoutError` with its request id, which `inference.app.result(request_id)` reads later.

## The generated client

`inference.app` is the `PrivateInferenceClient` that core's `meroctl app codegen` generates from the app's ABI (`private-inference/abi/<version>.json`), for every other method: `models()`, `my_usage()`, `usage(...)`, `access()`.
It and the app's types (`Message`, `Answer`, `AppErrorCode`, ...) are in `calimero_private_inference.client`, which is committed unedited.
`scripts/client.sh gen private-inference` regenerates it from the newest released ABI, and `client.sh test private-inference` runs the tests.
