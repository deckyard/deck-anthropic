# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# anthropic - stream: a Messages reply read event by event as it is
# generated, over the bundled `sse`, and put together into the whole reply
# at the end. Spliced into anthropic.j via include.

# the most content blocks one streamed reply may hold
def const MAX_STREAM_BLOCKS as int init 4096;

/**
 * A Messages reply being streamed: the open event stream and what has
 * arrived. Read it with `next` until an event is `done`, then take the
 * whole reply with `streamReply`. Copies share the connection: go on with
 * the `stream` of the last `StreamEvent`. It holds the client, and so the
 * API key: do not print it.
 *
 * @field client {Client} the client that opened it
 * @field events {sse.Stream} the event stream under it
 * @field what {string} the request, for messages
 * @field requestId {string} the `request-id` header of the reply, `""` without one
 * @field started {bool} whether `message_start` has arrived
 * @field message {json.Value} the message as it has arrived, without its content
 * @field blocks {list of json.Value} the content blocks as they started, with signatures and
 *   citations added
 * @field parts {list of list of string} each block's streamed text, thinking or partial tool input
 *   so far, in the pieces `grown` keeps
 * @field pieces {list of string} each block's whole streamed text, thinking or partial tool input,
 *   once `done`; empty before
 * @field reply {json.Value} the whole reply, once `done`
 * @field done {bool} whether the reply has ended
 */
export def struct Stream {
    client as Client,
    events as sse.Stream,
    what as string,
    requestId as string,
    started as bool,
    message as json.Value,
    blocks as list of json.Value,
    parts as list of list of string,
    pieces as list of string,
    reply as json.Value,
    done as bool
};

/**
 * One event of a streamed reply, as the API sent it, with the pieces of
 * text read out.
 *
 * @field type {string} the event: `message_start`, `content_block_start`, `content_block_delta`,
 *   `content_block_stop`, `message_delta`, `message_stop`, `ping`, or one this deck does not know
 *   yet; `""` when read past the end
 * @field index {int} the content block of a `content_block_*` event, -1 for the others
 * @field delta {string} a `content_block_delta`'s type: `text_delta`, `thinking_delta`,
 *   `input_json_delta`, `signature_delta`, `citations_delta`, `compaction_delta`, ...; `""` for
 *   other events
 * @field text {string} the answer text a `text_delta` added, `""` otherwise
 * @field thinking {string} the thinking a `thinking_delta` added, `""` otherwise
 * @field data {json.Value} the event's whole data (JSON `null` when read past the end)
 * @field done {bool} whether the reply has ended (`message_stop`); the connection is then closed
 * @field stream {Stream} the stream to read on from
 */
export def struct StreamEvent {
    type as string,
    index as int,
    delta as string,
    text as string,
    thinking as string,
    data as json.Value,
    done as bool,
    stream as Stream
};

/**
 * The result of one attempt to open a stream: the open stream, or a
 * failure that may be retried (a refused status or an unsent request).
 * Every other failure is thrown.
 *
 * @field events {sse.Stream} the stream when `ok`
 * @field ok {bool} whether the stream is open
 * @field response {http.BytesResponse} a refused reply's status, headers and body; status 0 for a
 *   network failure
 * @field failed {bool} whether the request was not sent (`netError`)
 * @field netError {net.NetError} that failure, with `sent` false
 */
def struct Opening {
    events as sse.Stream,
    ok as bool,
    response as http.BytesResponse,
    failed as bool,
    netError as net.NetError
};

/**
 * Send a Messages request with `stream` on and return once the reply has
 * begun: the status was 200 and the answer is an event stream. Nothing of
 * the reply is read yet. Opening is retried as every request is (408, 409,
 * 429, 5xx, and a network failure before the request was sent); once the
 * stream is open nothing is retried. The client's `timeoutMs` is the
 * longest wait for the reply to begin and then for each next byte, and
 * its `maxBytes` caps the whole stream.
 *
 * @param c {Client} the client
 * @param req {json.Value} the request, from `newRequest` or written by hand; `stream` is set here
 * @return {Stream} the stream
 * @throws {AnthropicError} kind "anthropic" when the request is malformed, the status is not 200
 *   (after the retries), the answer is not an event stream, or the request fails
 * @throws {Error} kind "timeout" when the reply does not begin in time, "limit" for an error body
 *   over the cap, "net" (a `net.NetError`) for a network failure, "cancelled" for a cancelled task
 * @example
 *   def s as anthropic.Stream init anthropic.openStream($c, $req);
 */
export func openStream(c as Client, req as json.Value) as Stream {
    checkMap($req, "messages stream: the request");
    if (json.typeOf($req, "/model") != "string") {
        fail("messages stream: the request has no model");
    }
    if (json.typeOf($req, "/messages") != "list") {
        fail("messages stream: the request has no messages list");
    }
    if (json.typeOf($req, "/max_tokens") != "int") {
        fail("messages stream: the request has no max_tokens");
    }
    checkUrl($c);
    if (not regex.matches(KEY_FORM, $c.apiKey)) {
        fail("the client's API key was changed to something that is not printable ASCII");
    }
    def headers as map of string to string init {
        "x-api-key": $c.apiKey,
        "anthropic-version": $c.version,
        "Content-Type": "application/json"
    };
    if (len($c.betas) > 0) {
        $headers["anthropic-beta"] = strings.join($c.betas, ",");
    }
    def what as string init "messages stream";
    def url as string init $c.baseUrl + "/v1/messages";
    def body as string init json.encode(json.set($req, "/stream", true));
    def n as int init 0;
    while (true) {
        $n = $n + 1;
        def o as Opening init openOnce($c, $url, $headers, $body, $what);
        if ($o.ok) {
            def requestId as string init "";
            if (maps.has($o.events.headers, "request-id")) {
                $requestId = cleaned(scrub($c, $o.events.headers["request-id"]), 128);
            }
            return Stream{
                client: $c,
                events: $o.events,
                what: $what,
                requestId: $requestId,
                started: false,
                message: json.map(),
                blocks: [],
                parts: [],
                pieces: [],
                reply: json.decode("null"),
                done: false
            };
        }
        def last as bool init $n > $c.retries;
        def wait as int init 0;
        if (not $o.failed) {
            if ($last or not retryable($o.response.status)) {
                failStatus($c, $o.response, $what);
            }
            $wait = retryWait($c, $o.response, $n);
            if ($wait < 0) {
                failStatus($c, $o.response, $what);
            }
        } else {
            if ($last) {
                def ne as net.NetError init $o.netError;
                throw $ne;
            }
            $wait = retryWait($c, $o.response, $n);
        }
        time.sleep(time.fromMilliseconds($wait));
    }
}

/**
 * One attempt to open a stream.
 *
 * @param c {Client} the client
 * @param url {string} the URL
 * @param headers {map of string to string} the headers
 * @param body {string} the JSON body
 * @param what {string} the request, for messages
 * @return {Opening} the stream, or why there is none
 */
func openOnce(
    c as Client,
    url as string,
    headers as map of string to string,
    body as string,
    what as string) as Opening {
    def none as net.NetError;
    def empty as sse.Stream;
    try {
        def s as sse.Stream init sse.open(
            "POST",
            $url,
            $headers,
            $body,
            httpOptions($c.timeoutMs, $c.maxBytes, $c.tls));
        return Opening{
            events: $s,
            ok: true,
            response: http.BytesResponse{},
            failed: false,
            netError: $none
        };
    } catch (e) {
        if ($e.kind == "cancelled") {
            throw $e;
        }
        if ($e.kind == "timeout") {
            failTimeout(io.sprintf("%s: no reply within %d ms", $what, $c.timeoutMs));
        }
        if ($e.kind == "limit") {
            failLimit(io.sprintf("%s: the reply is over %d bytes", $what, $c.maxBytes));
        }
        if ($e.kind == "net") {
            # as in `attempt`: only a request that was never sent is retried
            def ne as net.NetError init $e;
            if ($ne.sent or $ne.replied) {
                throw $e;
            }
            return Opening{
                events: $empty,
                ok: false,
                response: http.BytesResponse{},
                failed: true,
                netError: $ne
            };
        }
        if ($e.kind == "sse") {
            def status as int init $e.status;
            if ($status == 200) {
                fail($what + ": the reply is not an event stream");
            }
            if ($status == 0) {
                fail($what + ": " + cleaned(scrub($c, $e.message), 300));
            }
            return Opening{
                events: $empty,
                ok: false,
                response: http.BytesResponse{
                    status: $status,
                    statusText: "",
                    headers: $e.headers,
                    body: encoding.encode("utf-8", $e.body)
                },
                failed: false,
                netError: $none
            };
        }
        def why as string init cleaned(scrub($c, $e.message), 300);
        if ($e.kind == "closed") {
            throw Error{
                kind: "closed",
                message: "anthropic: " + $what + ": the server closed the connection: " + $why
            };
        }
        if ($e.kind == "http") {
            fail($what + ": the reply is malformed: " + $why);
        }
        fail($what + ": cannot reach " + shown($c.baseUrl) + ": " + $why);
    }
}

/**
 * The next event of a streamed reply, waiting for it to arrive. Every event
 * is returned, `ping` and unknown ones included; `text` and `thinking`
 * hold what a delta added. The event that ends the reply (`message_stop`)
 * is `done` and closes the connection; reading on returns `done` again.
 *
 * @param s {Stream} the stream, from `openStream` or the last event
 * @return {StreamEvent} the event and the stream to go on with
 * @throws {AnthropicError} kind "anthropic" for an `error` event (such as `overloaded_error`:
 *   `status` 200 and its `type`) or a malformed event
 * @throws {Error} kind "closed" when the stream ends before `message_stop` or the server closes it;
 *   "limit" for an event over 16 MiB, the whole stream over the client's `maxBytes`, or more than
 *   4096 content blocks; "timeout" when no byte comes within the client's `timeoutMs`; "net" and
 *   "cancelled" unchanged
 * @example
 *   while (true) {
 *       def ev as anthropic.StreamEvent init anthropic.next($s);
 *       $s = $ev.stream;
 *       if ($ev.done) {
 *           break;
 *       }
 *       io.printf("%s", $ev.text);
 *   }
 */
export func next(s as Stream) as StreamEvent {
    if ($s.done) {
        return StreamEvent{
            type: "",
            index: -1,
            delta: "",
            text: "",
            thinking: "",
            data: json.decode("null"),
            done: true,
            stream: $s
        };
    }
    def st as Stream init $s;
    def r as sse.Read;
    try {
        $r = sse.next($st.events);
    } catch (e) {
        sse.close($st.events);
        if ($e.kind == "cancelled" or $e.kind == "net") {
            throw $e;
        }
        def why as string init cleaned(scrub($st.client, $e.message), 300);
        if ($e.kind == "limit") {
            failLimit($st.what + ": " + $why);
        }
        if ($e.kind == "timeout") {
            failTimeout(io.sprintf("%s: no event within %d ms", $st.what, $st.client.timeoutMs));
        }
        if ($e.kind == "closed") {
            throw Error{
                kind: "closed",
                message: "anthropic: " + $st.what + ": the server closed the connection: " + $why
            };
        }
        fail($st.what + ": the stream is malformed: " + $why);
    }
    $st.events = $r.stream;
    if ($r.done) {
        sse.close($st.events);
        throw Error{
            kind: "closed",
            message: "anthropic: " + $st.what + ": the stream ended before message_stop"
        };
    }
    try {
        def ev as StreamEvent init takeIn($st, $r.event);
        if ($ev.done) {
            sse.close($ev.stream.events);
        }
        return $ev;
    } catch (e) {
        sse.close($st.events);
        throw $e;
    }
}

/**
 * Take in one event: check it, add it to what has arrived, and read out
 * its text.
 *
 * @param s {Stream} the stream
 * @param e {sse.Event} the event
 * @return {StreamEvent} the event
 */
func takeIn(s as Stream, e as sse.Event) as StreamEvent {
    def st as Stream init $s;
    def v as json.Value;
    try {
        $v = json.decode($e.data);
    } catch (bad) {
        if ($bad.kind == "limit") {
            failLimit($st.what + ": an event is too deeply nested or has too many values");
        }
        fail($st.what + ": an event is not JSON: " + shown(scrub($st.client, $e.data)));
    }
    if (json.typeOf($v) != "map") {
        fail($st.what + ": an event's data is a " + json.typeOf($v) + ", not an object");
    }
    def type as string init $e.event;
    if (json.typeOf($v, "/type") == "string") {
        $type = json.asString($v, "/type");
    }
    if ($type == "error" or json.typeOf($v, "/error") == "map") {
        failEvent($st, $v);
    }
    def ev as StreamEvent init StreamEvent{
        type: $type,
        index: -1,
        delta: "",
        text: "",
        thinking: "",
        data: $v,
        done: false,
        stream: $st
    };
    if ($type != "message_start" and $type != "ping" and not $st.started) {
        fail($st.what + ": " + shown($type) + " came before message_start");
    }
    match ($type) {
        when "message_start" {
            if ($st.started or json.typeOf($v, "/message") != "map") {
                fail($st.what + ": a second message_start, or one without a message");
            }
            $st.started = true;
            $st.message = json.get($v, "/message");
        }
        when "content_block_start" {
            def i as int init blockIndex($st, $v);
            if ($i != len($st.blocks) or json.typeOf($v, "/content_block") != "map") {
                fail(io.sprintf(
                    "%s: content block %d starts out of order or is empty",
                    $st.what,
                    $i));
            }
            if ($i >= MAX_STREAM_BLOCKS) {
                failLimit(io.sprintf(
                    "%s: more than %d content blocks",
                    $st.what,
                    MAX_STREAM_BLOCKS));
            }
            $st.blocks[] = json.get($v, "/content_block");
            $st.parts[] = [];
            $ev.index = $i;
        }
        when "content_block_delta" {
            $ev.stream = $st;
            $ev = takeDelta($ev, $v);
            $st = $ev.stream;
        }
        when "content_block_stop" { $ev.index = seenIndex($st, $v); }
        when "message_delta" {
            for (def field in ["/delta", "/usage"]) {
                if (not lists.contains(["map", "missing"], json.typeOf($v, $field))) {
                    fail(io.sprintf(
                        "%s: a message_delta whose %s is a %s, not an object",
                        $st.what,
                        $field[1..],
                        json.typeOf($v, $field)));
                }
            }
            if (json.typeOf($v, "/delta") == "map") {
                $st.message = mergedInto($st.message, json.get($v, "/delta"));
            }
            if (json.typeOf($v, "/usage") == "map") {
                def u as json.Value init json.map();
                if (json.typeOf($st.message, "/usage") == "map") {
                    $u = json.get($st.message, "/usage");
                }
                $st.message = json.set(
                    $st.message,
                    "/usage",
                    mergedInto($u, json.get($v, "/usage")));
            }
        }
        when "message_stop" {
            if (json.typeOf($st.message, "/stop_reason") != "string") {
                fail($st.what + ": message_stop came without a stop reason before it");
            }
            for (def p in $st.parts) {
                $st.pieces[] = joined($p);
            }
            $st.reply = finished($st);
            $st.done = true;
            $ev.done = true;
        }
    }
    $ev.stream = $st;
    return $ev;
}

/**
 * Take in a `content_block_delta`: add its piece to its block and read out
 * its text or thinking.
 *
 * @param e {StreamEvent} the event so far, its `stream` the stream
 * @param v {json.Value} the event's data
 * @return {StreamEvent} the event
 */
func takeDelta(e as StreamEvent, v as json.Value) as StreamEvent {
    def ev as StreamEvent init $e;
    def i as int init seenIndex($ev.stream, $v);
    $ev.index = $i;
    $ev.delta = textAt($v, "/delta/type");
    def kind as string init blockType($ev.stream.blocks[$i]);
    def block as json.Value init $ev.stream.blocks[$i];
    match ($ev.delta) {
        when "text_delta" {
            checkDelta($ev.stream, $kind == "text", $ev.delta, $kind);
            $ev.text = textAt($v, "/delta/text");
            $ev.stream.parts[$i] = grown($ev.stream.parts[$i], $ev.text);
        }
        when "thinking_delta" {
            checkDelta($ev.stream, $kind == "thinking", $ev.delta, $kind);
            $ev.thinking = textAt($v, "/delta/thinking");
            $ev.stream.parts[$i] = grown($ev.stream.parts[$i], $ev.thinking);
        }
        when "signature_delta" {
            checkDelta($ev.stream, $kind == "thinking", $ev.delta, $kind);
            $ev.stream.blocks[$i] = json.set(
                $block,
                "/signature",
                textAt($block, "/signature") + textAt($v, "/delta/signature"));
        }
        when "input_json_delta" {
            checkDelta($ev.stream, $kind != "text" and $kind != "thinking", $ev.delta, $kind);
            $ev.stream.parts[$i] = grown($ev.stream.parts[$i], textAt($v, "/delta/partial_json"));
        }
        when "citations_delta" {
            checkDelta($ev.stream, $kind == "text", $ev.delta, $kind);
            if (not json.has($v, "/delta/citation")) {
                fail($ev.stream.what + ": a citations_delta has no citation");
            }
            if (json.typeOf($block, "/citations") != "list") {
                $block = json.set($block, "/citations", json.list());
            }
            $ev.stream.blocks[$i] = json.append(
                $block,
                "/citations",
                json.get($v, "/delta/citation"));
        }
        when "compaction_delta" {
            checkDelta($ev.stream, $kind == "compaction", $ev.delta, $kind);
            # one delta holds the whole summary, or null when there is none
            for (def field in ["/content", "/encrypted_content"]) {
                if (json.has($v, "/delta" + $field)) {
                    $block = json.set($block, $field, json.get($v, "/delta" + $field));
                }
            }
            $ev.stream.blocks[$i] = $block;
        }
    }
    return $ev;
}

/**
 * Add a piece to a text that grows with every event. The text is kept as a
 * short list, entry `k` either `""` or 2^k pieces joined, later entries the
 * older text: a stream is a value and copied from event to event, so one
 * string, or one entry per piece, would be copied whole each time.
 *
 * @param parts {list of string} the text so far, `[]` to start
 * @param piece {string} the piece, `""` for none
 * @return {list of string} the text with the piece; `joined` reads it
 */
func grown(parts as list of string, piece as string) as list of string {
    if ($piece == "") {
        return $parts;
    }
    def out as list of string init $parts;
    def carry as string init $piece;
    for (def k in 0..len($out)) {
        if ($out[$k] == "") {
            $out[$k] = $carry;
            return $out;
        }
        $carry = $out[$k] + $carry;
        $out[$k] = "";
    }
    $out[] = $carry;
    return $out;
}

/**
 * The text `grown` built up.
 *
 * @param parts {list of string} its pieces
 * @return {string} the text
 */
func joined(parts as list of string) as string {
    return strings.join(lists.reverse($parts), "");
}

/**
 * Refuse a delta that does not fit its block.
 *
 * @param s {Stream} the stream
 * @param fits {bool} whether it fits
 * @param delta {string} the delta's type
 * @param kind {string} the block's type
 */
func checkDelta(s as Stream, fits as bool, delta as string, kind as string) {
    if (not $fits) {
        fail($s.what + ": a " + shown($delta) + " for a " + shown($kind) + " block");
    }
}

/**
 * The index of a `content_block_start`.
 *
 * @param s {Stream} the stream
 * @param v {json.Value} the event's data
 * @return {int} the index
 */
func blockIndex(s as Stream, v as json.Value) as int {
    if (json.typeOf($v, "/index") != "int") {
        fail($s.what + ": a " + shown(textAt($v, "/type")) + " event has no index");
    }
    return intAt($v, "/index");
}

/**
 * The index of an event about a block that has started.
 *
 * @param s {Stream} the stream
 * @param v {json.Value} the event's data
 * @return {int} the index
 */
func seenIndex(s as Stream, v as json.Value) as int {
    def i as int init blockIndex($s, $v);
    if ($i < 0 or $i >= len($s.blocks)) {
        fail(io.sprintf("%s: an event for content block %d, which has not started", $s.what, $i));
    }
    return $i;
}

/**
 * An object with every member of another set into it.
 *
 * @param into {json.Value} the object
 * @param from {json.Value} the members to set
 * @return {json.Value} the object
 */
func mergedInto(into as json.Value, from as json.Value) as json.Value {
    def out as json.Value init $into;
    for (def k in json.keys($from)) {
        def ptr as string init "/" + strings.replace(strings.replace($k, "~", "~0"), "/", "~1");
        $out = json.set($out, $ptr, json.get($from, $ptr));
    }
    return $out;
}

/**
 * The whole reply of a stream at `message_stop`: each block with its
 * streamed text, thinking or tool input put into it. A tool call that the
 * token limit cut before or inside its input is left out: with a partial or
 * empty input a program might run it.
 *
 * @param s {Stream} the stream
 * @return {json.Value} the reply, as `chat` returns it
 */
func finished(s as Stream) as json.Value {
    def content as list of json.Value init [];
    for (def i in 0..len($s.blocks)) {
        def b as json.Value init $s.blocks[$i];
        def piece as string init $s.pieces[$i];
        if ($i == len($s.blocks) - 1 and cutShort($s, $piece)) {
            continue;
        }
        match (blockType($b)) {
            when "text" { $b = json.set($b, "/text", textAt($b, "/text") + $piece); }
            when "thinking" { $b = json.set($b, "/thinking", textAt($b, "/thinking") + $piece); }
            else {
                if ($piece != "") {
                    $b = json.set($b, "/input", blockInput($s, $i, $piece));
                }
            }
        }
        $content[] = $b;
    }
    return json.set($s.message, "/content", json.list($content));
}

/**
 * Whether the reply was cut at a token limit before or inside this last
 * block's tool input. Without any input it cannot be told from a complete call
 * of a tool without parameters, and counts as cut: such a call ends the reply
 * with `tool_use`.
 *
 * @param s {Stream} the stream
 * @param piece {string} the block's streamed text
 * @return {bool} true when it is a tool input that is missing or does not end
 */
func cutShort(s as Stream, piece as string) as bool {
    def why as string init textAt($s.message, "/stop_reason");
    if ($why != "max_tokens" and $why != "model_context_window_exceeded") {
        return false;
    }
    def last as json.Value init $s.blocks[len($s.blocks) - 1];
    if ($piece == "") {
        # only a block that starts with an empty input waits for one
        return json.typeOf($last, "/input") == "map" and json.length($last, "/input") == 0;
    }
    def type as string init blockType($last);
    if ($type == "text" or $type == "thinking") {
        return false;
    }
    try {
        json.decode($piece);
    } catch (e) {
        return $e.kind == "json";
    }
    return false;
}

/**
 * A tool block's streamed input, checked to be a JSON object.
 *
 * @param s {Stream} the stream
 * @param i {int} the block's index
 * @param piece {string} the input's JSON
 * @return {json.Value} the input
 */
func blockInput(s as Stream, i as int, piece as string) as json.Value {
    def input as json.Value;
    try {
        $input = json.decode($piece);
    } catch (e) {
        if ($e.kind == "limit") {
            failLimit(io.sprintf(
                "%s: the input of content block %d is too deeply nested or has too many values",
                $s.what,
                $i));
        }
        fail(io.sprintf("%s: the input of content block %d is not JSON", $s.what, $i));
    }
    if (json.typeOf($input) != "map") {
        fail(io.sprintf(
            "%s: the input of content block %d is a %s, not an object",
            $s.what,
            $i,
            json.typeOf($input)));
    }
    return $input;
}

/**
 * Throw for an `error` event: the API failed after the reply began
 * (`overloaded_error`, `api_error`).
 *
 * @param s {Stream} the stream
 * @param v {json.Value} the event's data
 * @throws {AnthropicError} kind "anthropic", status 200, always
 */
func failEvent(s as Stream, v as json.Value) {
    def why as string init "an error event";
    def type as string init "";
    if (json.typeOf($v, "/error/message") == "string") {
        $why = json.asString($v, "/error/message");
    }
    if (json.typeOf($v, "/error/type") == "string") {
        $type = cleaned(scrub($s.client, json.asString($v, "/error/type")), 64);
    }
    def requestId as string init $s.requestId;
    if ($requestId == "" and json.typeOf($v, "/request_id") == "string") {
        $requestId = cleaned(scrub($s.client, json.asString($v, "/request_id")), 128);
    }
    def tail as string init "an error event";
    if ($type != "") {
        $tail = $tail + " " + $type;
    }
    if ($requestId != "") {
        $tail = $tail + ", request " + $requestId;
    }
    throw AnthropicError{
        kind: "anthropic",
        message: "anthropic: " + $s.what + ": " + cleaned(scrub($s.client, $why), 500) + " (" +
            $tail + ")",
        status: 200,
        type: $type,
        requestId: $requestId,
        retryAfterMs: 0,
        limits: {}
    };
}

/**
 * End a stream early (safe twice, and after it is done). From another
 * task, it ends a `next` waiting there with kind "closed".
 *
 * @param s {Stream} the stream
 * @return {null} nothing
 */
export func closeStream(s as Stream) as null {
    sse.close($s.events);
}

/**
 * The whole reply of a stream read to its end, as `chat` would have
 * returned it: thinking blocks with their signatures, tool inputs as
 * objects, `stop_reason` and the final `usage`. `text`, `toolCalls`,
 * `usage` and `addReply` take it. When the reply stopped at a token limit
 * (`stopReason` `max_tokens`) before or inside a tool's input, that tool call is
 * left out.
 *
 * @param s {Stream} the stream, after the event that is `done`
 * @return {json.Value} the reply
 * @throws {AnthropicError} kind "anthropic" when the stream is not done
 * @example
 *   $req = anthropic.addReply($req, anthropic.streamReply($s));
 */
export func streamReply(s as Stream) as json.Value {
    if (not $s.done) {
        fail($s.what + ": the stream is not done; read it with next until an event is done");
    }
    return $s.reply;
}
