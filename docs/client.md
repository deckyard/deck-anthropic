# The client

`client(apiKey)` takes a key from the
[Console](https://platform.claude.com); read it from the environment, never
from source. Every request carries it as `x-api-key`, with
`anthropic-version: 2026-10-21` (`API_VERSION`). The key never appears in an
error message or a URL, but `Client` holds it: do not print a client.

| Setting | Default | Change with |
|---|---|---|
| API root | `https://api.anthropic.com` | `withBaseUrl` (a gateway or proxy), `withTls` for its CA |
| API version | `2026-10-21` | `withApiVersion` |
| beta features | none | `withBetas` |
| deadline of one attempt | 10 minutes | `withTimeout` |
| retries | 2 | `withRetries` |
| largest reply | 64 MiB | `withMaxBytes` |
| largest tool input the loop hands to a handler | 1 MiB | `withMaxToolInput` |

The client is a value: `withBetas($c, [...])` passed to one call changes
that call only.

**Deadlines.** A reply of `chat` arrives when the model has finished. A
long generation (a high `max_tokens`, high effort) can take minutes, so one
attempt may take 10 minutes by default, the limit the official SDKs use.
Raise it with `withTimeout`, lower `max_tokens`, send long work as a
[batch](batches.md), or [stream](streaming.md) the reply: a stream takes
the timeout as the longest wait for the next byte, not for the whole
reply.

**Retries.** A 408, 409, 429 or 5xx reply (529 is "overloaded") is retried
twice, and so is a transport failure that left the request unsent: a
`net.NetError` (kind `"net"`) whose `sent` is false, such as a refused
connection, a failed lookup or TLS handshake, or a reset before the whole
request was written. Once the request was sent, a reset or a close (with
or without part of the answer, `replied`) is never retried, whatever the
method, since the request may have run (no duplicate batches or charges):
the `NetError` is passed on unchanged, and a body cut short is kind
`"closed"`. A malformed answer is kind `"anthropic"`. A `retry-after-ms`
header sets the wait, else `retry-after` in seconds or as an HTTP date, up
to a minute (`MAX_RETRY_WAIT_MS`); a longer one is not waited for and the
error is thrown at once, with the wait in `retryAfterMs`. Without one the
wait starts at half a second and doubles. A
deadline that passed is not retried, so a request takes at most
`(retries + 1) x timeout` plus the waits.

**Plain http** goes only to this machine (a local gateway, a test fake)
unless `withPlainHttp` allows it: the key would cross the network in clear.

**API versions.** On `2026-10-21` a Messages request with `temperature`,
`top_p` or `top_k` is a 400 on every model, as is a `document` block in an
assistant turn or a user `text` block with `citations`. Code that still
needs sampling parameters can stay on `withApiVersion($c, "2023-06-01")`.
