# Streaming

A streamed reply arrives as it is generated: the text can be shown while
the model writes, and a long generation is not bound to one deadline over
the whole reply. The API sends it as server-sent events; the deck reads
them with the bundled `sse` module and puts the whole reply together at
the end, so the readers and the conversation work on it as on a reply of
`chat`.

```jennifer
use io;
use json;
use os;

import "@deckyard/anthropic/" as anthropic;

def c as anthropic.Client init anthropic.client(os.getEnv("ANTHROPIC_API_KEY"));
def req as json.Value init anthropic.newRequest(anthropic.DEFAULT_MODEL);
$req = anthropic.addUserText($req, "Tell the story of the Galilean moons.");
def s as anthropic.Stream init anthropic.openStream($c, $req);
while (true) {
    def ev as anthropic.StreamEvent init anthropic.next($s);
    $s = $ev.stream;
    if ($ev.done) {
        break;
    }
    io.printf("%s", $ev.text);
}
def reply as json.Value init anthropic.streamReply($s);
$req = anthropic.addReply($req, $reply);
```

`openStream` sends the request with `stream` set and returns once the
reply has begun. `next` returns every event as the API sent it, `ping` and
events this deck does not know included; a `StreamEvent` carries the
event's `type`, the block `index`, the `delta` type, the `text` or
`thinking` a delta added, and the whole `data`. The event that ends the
reply (`message_stop`) is `done` and closes the connection. Reassign the
stream from every event (`$s = $ev.stream;`): it carries what has arrived.

`streamReply` returns the reply as `chat` would have: thinking blocks with
their whole signature, tool inputs decoded from their `input_json_delta`
pieces into objects, citations, `stop_reason` and the final `usage`. So
`text`, `toolCalls`, `usage` and `addReply` take it. `closeStream` ends a
stream early; from another task it ends a `next` waiting there with kind
`"closed"`.

A reply that stops at a token limit (`stopReason` is `max_tokens` or
`model_context_window_exceeded`) may end before or inside a tool's input.
`streamReply` then returns what came before and leaves that tool call out, so it
cannot be run without its input or with half of it; the cut text is the last
item of the `pieces` of the stream that is `done`.

## What is sent and when it fails

| Situation | Result |
|---|---|
| the request is refused before the reply begins (408, 409, 429, 5xx) | retried as every request is, then `AnthropicError` with the status |
| any other status | `AnthropicError` with the status, type and request id |
| a 200 that is not `text/event-stream` | `AnthropicError` |
| an `error` event (`overloaded_error`, `api_error`) | `AnthropicError` with `status` 200, the event's `type` and the reply's request id |
| an event that does not fit (a delta before its block, text into a thinking block, data that is not JSON, `message_stop` without a stop reason) | `AnthropicError` |
| the stream ends before `message_stop`, or the server closes it | kind `"closed"` |
| an event over 16 MiB, the stream over `maxBytes`, more than 4096 blocks | kind `"limit"` |
| no byte within the client's `timeoutMs` (10 minutes) | kind `"timeout"` |
| a network failure | the `net.NetError`, kind `"net"`, unchanged |

Once the reply has begun nothing is retried: the model has started to
generate and a second request would be charged again. The client's
headers, betas, TLS settings and the plain-http rule apply as for `chat`.
