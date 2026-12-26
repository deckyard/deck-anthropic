# @deckyard/anthropic

A client for Anthropic™'s Claude™ Messages API, written in Jennifer over
plain HTTPS: there is no Anthropic SDK for Jennifer. It sends messages with
text, image and PDF content, streams replies, runs tool loops, sets
adaptive thinking and effort, places prompt-cache breakpoints, asks for
structured output, counts tokens, lists models, and runs Message Batches.
`call` reaches any other endpoint.

Requests and replies are `json.Value` documents in the API's own shape, as
the [API reference](https://platform.claude.com/docs/en/api/messages/create)
describes them. The builders (`newRequest`, `addUserText`, `withThinking`, ...)
and readers (`text`, `toolCalls`, `usage`, ...) cover the common fields;
anything else is one `json.set` or `json.get` away, so a field the API adds
later needs no new release.

## Conventions

Snippets assume this import:

```jennifer
import "@deckyard/anthropic/" as anthropic;
```

The trailing slash resolves to the entry module.

## A first request

```jennifer
use io;
use json;
use os;

import "@deckyard/anthropic/" as anthropic;

def c as anthropic.Client init anthropic.client(os.getEnv("ANTHROPIC_API_KEY"));
def req as json.Value init anthropic.newRequest(anthropic.DEFAULT_MODEL);
$req = anthropic.addUserText($req, "Name the four largest moons of Jupiter.");
def reply as json.Value init anthropic.chat($c, $req);
io.printf("%s\n", anthropic.text($reply));
```

To go on with the conversation, append the reply and the next question:

```jennifer
$req = anthropic.addReply($req, $reply);
$req = anthropic.addUserText($req, "Which one is the largest?");
$reply = anthropic.chat($c, $req);
```

`addReply` appends the reply's whole `content` unchanged. Thinking blocks
must go back exactly as they came, so never rebuild a reply from its text.

## Guides

| Page | What it covers |
|---|---|
| [The client](client.md) | keys, headers, betas, retries and timeouts |
| [Messages](messages.md) | requests, content, thinking and effort, prompt caching, structured outputs, token counting, refusals |
| [Tool use](tools.md) | tool definitions and the tool loop |
| [Streaming](streaming.md) | replies as they are generated |
| [Message batches](batches.md) | asynchronous batches at half the price |
| [Models](models.md) | listing models and their limits |
| [Errors](errors.md) | `AnthropicError` and the error kinds |
| [Not in this version](scope.md) | what the deck does not cover yet |

## Trademarks

Anthropic™ and Claude™ are trademarks of Anthropic, PBC. Other product and
company names may be trademarks of their respective owners. They are used
only to identify the products this deck works with. This deck is an
independent project, not affiliated with, sponsored or endorsed by
Anthropic, PBC.
