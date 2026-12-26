# Errors

| Kind | Struct | When |
|---|---|---|
| `"anthropic"` | `AnthropicError` | the API refused the request (`status`, `type`, `requestId`, `retryAfterMs`, `limits`); the deck refused to send it (`status` 0); the reply was not what the API sends |
| `"net"` | `net.NetError` | the network failed: `reason` (`refused`, `reset`, `dns`, `tls`, `closed`, ...), `sent`, `replied`; passed on unchanged from `http` |
| `"limit"` | `Error` | a reply over the cap; `models` past 100 pages or its pages together over the cap; a batch over 100000 requests |
| `"timeout"` | `Error` | no reply within the deadline; `waitBatch` past its timeout |
| `"closed"` | `Error` | the server closed the connection after part of its answer |
| `"cancelled"` | `Error` | the task running the request was cancelled |

`AnthropicError.type` is Anthropic's `error.type`: `invalid_request_error`
(400), `authentication_error` (401), `billing_error` (402),
`permission_error` (403), `not_found_error` (404), `request_too_large`
(413), `rate_limit_error` (429), `api_error` (500), `timeout_error` (504),
`overloaded_error` (529). `retryAfterMs` is the wait the server asked for
(0 when none) and `limits` its rate-limit headers (`anthropic-ratelimit-*`,
`retry-after`, ...), lower-cased. Match the kind, then read the fields;
never the message:

```jennifer
try {
    $reply = anthropic.chat($c, $req);
} catch (e) {
    if ($e.kind == "anthropic" and $e.status == 429) {
        io.eprintf("rate limited (request %s), retry in %d ms\n", $e.requestId, $e.retryAfterMs);
    } else {
        io.eprintf("%s\n", $e.message);
    }
}
```

A function that takes a caught error declares it `anthropic.AnthropicError`,
not `Error`. A refusal is not an error: it is a reply with `stop_reason`
`refusal` (see [Messages](messages.md#refusals)).
