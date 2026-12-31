# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0

# anthropic - white-box tests for the stream topic. Spliced into
# anthropic_test.j via include. The event sequences follow the streaming
# page of the API reference: message_start, then per block
# content_block_start / _delta / _stop, message_delta, message_stop, with
# ping events anywhere.

# a streamed reply with summarized thinking, then text in two deltas
def const STREAM_THINKING as list of string init [
    'message_start',
    '{"type":"message_start","message":{"id":"msg_01Stream","type":"message","role":"assistant",' +
        '"model":"claude-opus-5-5","content":[],"stop_reason":null,"stop_sequence":null,' +
        '"usage":{"input_tokens":25,"output_tokens":1,"cache_read_input_tokens":100,' +
        '"cache_creation_input_tokens":0}}}',
    'content_block_start',
    '{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"",' +
        '"signature":""}}',
    'content_block_delta',
    '{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta",' +
        '"thinking":"Three moons, "}}',
    'ping',
    '{"type":"ping"}',
    'content_block_delta',
    '{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta",' +
        '"thinking":"briefly."}}',
    'content_block_delta',
    '{"type":"content_block_delta","index":0,"delta":{"type":"signature_delta",' +
        '"signature":"EqQBCgIYAhIM"}}',
    'content_block_delta',
    '{"type":"content_block_delta","index":0,"delta":{"type":"signature_delta",' +
        '"signature":"1gAAAA=="}}',
    'content_block_stop',
    '{"type":"content_block_stop","index":0}',
    'content_block_start',
    '{"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}',
    'content_block_delta',
    '{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Io, Europa"}}',
    'content_block_delta',
    '{"type":"content_block_delta","index":1,"delta":{"type":"text_delta",' +
        '"text":" and Ganymede."}}',
    'content_block_stop',
    '{"type":"content_block_stop","index":1}',
    'message_delta',
    '{"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},' +
        '"usage":{"output_tokens":42,"output_tokens_details":{"thinking_tokens":20}}}',
    'message_stop',
    '{"type":"message_stop"}'
];

# a streamed tool call: the input arrives as pieces of JSON
def const STREAM_TOOL as list of string init [
    'message_start',
    '{"type":"message_start","message":{"id":"msg_01Tool","type":"message","role":"assistant",' +
        '"model":"claude-opus-5-5","content":[],"stop_reason":null,"stop_sequence":null,' +
        '"usage":{"input_tokens":400,"output_tokens":1}}}',
    'content_block_start',
    '{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}',
    'content_block_delta',
    '{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Checking."}}',
    'content_block_stop',
    '{"type":"content_block_stop","index":0}',
    'content_block_start',
    '{"type":"content_block_start","index":1,"content_block":{"type":"tool_use",' +
        '"id":"toolu_01Weather","name":"get_weather","input":{}}}',
    'content_block_delta',
    '{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta",' +
        '"partial_json":""}}',
    'content_block_delta',
    '{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta",' +
        '"partial_json":"{\"location\": \"Par"}}',
    'content_block_delta',
    '{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta",' +
        '"partial_json":"is\", \"unit\": \"c\"}"}}',
    'content_block_stop',
    '{"type":"content_block_stop","index":1}',
    'message_delta',
    '{"type":"message_delta","delta":{"stop_reason":"tool_use","stop_sequence":null},' +
        '"usage":{"output_tokens":89}}',
    'message_stop',
    '{"type":"message_stop"}'
];

/**
 * An event-stream body: each event as `event:` and `data:` lines and a
 * blank line.
 *
 * @param events {list of string} event names and data, in pairs
 * @return {string} the body
 */
func sseBody(events as list of string) as string {
    def out as list of string init [];
    def i as int init 0;
    while ($i + 1 < len($events)) {
        $out[] = "event: " + $events[$i] + "\ndata: " + $events[$i + 1] + "\n\n";
        $i = $i + 2;
    }
    return strings.join($out, "");
}

/**
 * A 200 event-stream answer for `startFake`.
 *
 * @param events {list of string} event names and data, in pairs
 * @return {string} the answer
 */
func streamAnswer(events as list of string) as string {
    return "200\ncontent-type: text/event-stream\nrequest-id: req_stream\n\n" + sseBody($events);
}

/**
 * Every event of a stream up to the one that is `done`.
 *
 * @param s {Stream} the stream
 * @return {list of StreamEvent} the events, the last one `done`
 */
func readAll(s as Stream) as list of StreamEvent {
    def out as list of StreamEvent init [];
    def st as Stream init $s;
    while (true) {
        def ev as StreamEvent init next($st);
        $st = $ev.stream;
        $out[] = $ev;
        if ($ev.done) {
            return $out;
        }
    }
}

/**
 * A short request to stream.
 *
 * @return {json.Value} the request
 */
func streamRequest() as json.Value {
    return addUserText(withMaxTokens(newRequest(DEFAULT_MODEL), 1024), "Name three moons.");
}

func testStreamThinkingAndText() {
    def f as Fake init startFake([streamAnswer(STREAM_THINKING)]);
    def c as Client init withBetas(fakeClient($f), [BETA_FALLBACKS]);
    def s as Stream init openStream($c, streamRequest());
    testing.assertEqual($s.requestId, "req_stream");
    def events as list of StreamEvent init readAll($s);
    def types as list of string init [];
    def text as string init "";
    def thinking as string init "";
    for (def ev in $events) {
        $types[] = $ev.type;
        $text = $text + $ev.text;
        $thinking = $thinking + $ev.thinking;
    }
    testing.assertEqual(len($types), 14);
    testing.assertEqual($types[0], "message_start");
    testing.assertEqual($types[3], "ping");
    testing.assertEqual($types[13], "message_stop");
    testing.assertEqual($events[2].delta, "thinking_delta");
    testing.assertEqual($events[2].index, 0);
    testing.assertEqual($events[9].index, 1);
    testing.assertEqual($events[0].index, -1);
    testing.assertEqual($text, "Io, Europa and Ganymede.");
    testing.assertEqual($thinking, "Three moons, briefly.");
    def last as StreamEvent init $events[13];
    testing.assertTrue($last.done);
    def reply as json.Value init streamReply($last.stream);
    testing.assertEqual(
        json.encode(json.get($reply, "/content")),
        '[{"type":"thinking","thinking":"Three moons, briefly.",' +
            '"signature":"EqQBCgIYAhIM1gAAAA=="},' +
            '{"type":"text","text":"Io, Europa and Ganymede."}]');
    testing.assertEqual(stopReason($reply), "end_turn");
    testing.assertEqual(text($reply), "Io, Europa and Ganymede.");
    testing.assertEqual(json.asString($reply, "/id"), "msg_01Stream");
    def u as Usage init usage($reply);
    testing.assertEqual($u.outputTokens, 42);
    testing.assertEqual($u.inputTokens, 125);
    testing.assertEqual($u.reasoningTokens, 20);
    # the reply goes back into a conversation with its signature
    def again as json.Value init addReply(streamRequest(), $reply);
    testing.assertEqual(
        json.asString($again, "/messages/1/content/0/signature"),
        "EqQBCgIYAhIM1gAAAA==");
    # reading on after the end
    def after as StreamEvent init next($last.stream);
    testing.assertTrue($after.done);
    testing.assertEqual($after.type, "");
    closeStream($last.stream);
    closeStream($last.stream);
    def seen as list of string init stopFake($f);
    testing.assertEqual(len($seen), 1);
    testing.assertEqual(seenLine($seen[0]), "POST /v1/messages");
    testing.assertEqual(seenHeader($seen[0], "x-api-key"), KEY);
    testing.assertEqual(seenHeader($seen[0], "anthropic-version"), API_VERSION);
    testing.assertEqual(seenHeader($seen[0], "anthropic-beta"), BETA_FALLBACKS);
    testing.assertEqual(seenHeader($seen[0], "content-type"), "application/json");
    def body as json.Value init seenBody($seen[0]);
    testing.assertTrue(json.asBool($body, "/stream"));
    testing.assertEqual(json.asInt($body, "/max_tokens"), 1024);
}

func testStreamToolUse() {
    def f as Fake init startFake([streamAnswer(STREAM_TOOL)]);
    def events as list of StreamEvent init readAll(openStream(fakeClient($f), streamRequest()));
    def reply as json.Value init streamReply($events[len($events) - 1].stream);
    testing.assertEqual(stopReason($reply), "tool_use");
    def calls as list of ToolCall init toolCalls($reply);
    testing.assertEqual(len($calls), 1);
    testing.assertEqual($calls[0].id, "toolu_01Weather");
    testing.assertEqual($calls[0].name, "get_weather");
    testing.assertEqual(json.encode($calls[0].input), '{"location":"Paris","unit":"c"}');
    testing.assertEqual($events[6].delta, "input_json_delta");
    testing.assertEqual($events[6].text, "");
    testing.assertEqual(text($reply), "Checking.");
    stopFake($f);
}

# The summary of a compaction block arrives in one delta; the reply sent back
# must hold it, or the conversation before it is lost.
func testStreamKeepsACompactionSummary() {
    for (def summary in ['"The user wants a scraper."', 'null']) {
        def events as list of string init [
            STREAM_TOOL[0],
            STREAM_TOOL[1],
            'content_block_start',
            '{"type":"content_block_start","index":0,' +
                '"content_block":{"type":"compaction","content":null}}',
            'content_block_delta',
            '{"type":"content_block_delta","index":0,"delta":{"type":"compaction_delta",' +
                '"content":' + $summary + ',"encrypted_content":"b3BhcXVl"}}',
            'content_block_stop',
            '{"type":"content_block_stop","index":0}',
            'message_delta',
            '{"type":"message_delta","delta":{"stop_reason":"compaction"},' +
                '"usage":{"output_tokens":9}}',
            'message_stop',
            '{"type":"message_stop"}'
        ];
        def f as Fake init startFake([streamAnswer($events)]);
        def seen as list of StreamEvent init readAll(openStream(fakeClient($f), streamRequest()));
        def reply as json.Value init streamReply($seen[len($seen) - 1].stream);
        testing.assertEqual(stopReason($reply), "compaction");
        testing.assertEqual(json.encode(json.get($reply, "/content/0/content")), $summary);
        testing.assertEqual(json.asString($reply, "/content/0/encrypted_content"), "b3BhcXVl");
        stopFake($f);
    }
}

func testStreamAnErrorEventIsAnAnthropicError() {
    def events as list of string init [
        STREAM_THINKING[0],
        STREAM_THINKING[1],
        "error",
        '{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}'
    ];
    def f as Fake init startFake([streamAnswer($events)]);
    def s as Stream init openStream(fakeClient($f), streamRequest());
    def ev as StreamEvent init next($s);
    testing.assertEqual($ev.type, "message_start");
    try {
        next($ev.stream);
        missed("an error event");
    } catch (e) {
        testing.assertEqual($e.kind, "anthropic");
        def ae as AnthropicError init $e;
        testing.assertEqual($ae.status, 200);
        testing.assertEqual($ae.type, "overloaded_error");
        testing.assertEqual($ae.requestId, "req_stream");
        testing.assertContains(
            $e.message,
            "anthropic: messages stream: Overloaded (an error event overloaded_error");
    }
    stopFake($f);
}

func testStreamOpeningIsRetriedAndRefusalsAreAnthropicErrors() {
    def f as Fake init startFake([
        answer(529, ERR_OVERLOADED),
        streamAnswer(STREAM_TOOL),
        answer(400, ERR_INVALID)
    ]);
    def c as Client init fakeClient($f);
    def events as list of StreamEvent init readAll(openStream($c, streamRequest()));
    testing.assertTrue($events[len($events) - 1].done);
    try {
        openStream($c, streamRequest());
        missed("a 400");
    } catch (e) {
        testing.assertEqual($e.kind, "anthropic");
        def ae as AnthropicError init $e;
        testing.assertEqual($ae.status, 400);
        testing.assertEqual($ae.type, "invalid_request_error");
        testing.assertEqual($ae.requestId, "req_fake400");
    }
    # the 529 was retried, the 400 not
    testing.assertEqual(len(stopFake($f)), 3);
}

func testStreamRefusesWhatItCannotRead() {
    def f as Fake init startFake([answer(200, HELLO)]);
    def c as Client init fakeClient($f);
    try {
        openStream($c, streamRequest());
        missed("a JSON answer");
    } catch (e) {
        testing.assertEqual($e.kind, "anthropic");
        testing.assertContains($e.message, "messages stream: the reply is not an event stream");
    }
    stopFake($f);
    for (def bad in [
        json.decode('[]'),
        json.decode('{"messages":[],"max_tokens":5}'),
        json.decode('{"model":"m","max_tokens":5}'),
        json.decode('{"model":"m","messages":[]}')
    ]) {
        try {
            openStream($c, $bad);
            missed(json.encode($bad));
        } catch (e) {
            testing.assertEqual($e.kind, "anthropic");
        }
    }
    try {
        openStream(withBaseUrl(client(KEY), "http://example.org"), streamRequest());
        missed("plain http to another machine");
    } catch (e) {
        testing.assertEqual($e.kind, "anthropic");
        testing.assertContains($e.message, "would send the API key in clear");
    }
}

func testStreamMalformedEvents() {
    def start as list of string init [STREAM_THINKING[0], STREAM_THINKING[1]];
    def cases as list of list of string init [
        # a delta before its block started
        [
            'content_block_delta',
            '{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"x"}}'
        ],
        # text into a thinking block
        [
            STREAM_THINKING[2],
            STREAM_THINKING[3],
            'content_block_delta',
            '{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"x"}}'
        ],
        # a block out of order
        [
            'content_block_start',
            '{"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}'
        ],
        # data that is not JSON
        ['content_block_start', '{"type":'],
        # a tool input that is not an object
        [
            'content_block_start',
            '{"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"t",' +
                '"name":"n","input":{}}}',
            'content_block_delta',
            '{"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta",' +
                '"partial_json":"[1]"}}',
            'message_delta',
            '{"type":"message_delta","delta":{"stop_reason":"tool_use"}}',
            'message_stop',
            '{"type":"message_stop"}'
        ],
        # a citation without its content
        [
            'content_block_start',
            '{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}',
            'content_block_delta',
            '{"type":"content_block_delta","index":0,"delta":{"type":"citations_delta"}}'
        ],
        # no stop reason
        ['message_stop', '{"type":"message_stop"}'],
        [
            'message_delta',
            '{"type":"message_delta","delta":{"stop_reason":5}}',
            'message_stop',
            '{"type":"message_stop"}'
        ],
        # a delta or usage that is not an object
        ['message_delta', '{"type":"message_delta","delta":"x"}'],
        ['message_delta', '{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":5}']
    ];
    for (def tail in $cases) {
        def f as Fake init startFake([streamAnswer(lists.concat($start, $tail))]);
        try {
            readAll(openStream(fakeClient($f), streamRequest()));
            missed(strings.join($tail, " "));
        } catch (e) {
            testing.assertEqual($e.kind, "anthropic");
            testing.assertContains($e.message, "anthropic: messages stream: ");
        }
        stopFake($f);
    }
    # an event before message_start
    def f as Fake init startFake([streamAnswer([STREAM_THINKING[2], STREAM_THINKING[3]])]);
    try {
        next(openStream(fakeClient($f), streamRequest()));
        missed("no message_start");
    } catch (e) {
        testing.assertContains($e.message, "came before message_start");
    }
    stopFake($f);
}

func testStreamEndingEarlyIsKindClosed() {
    def f as Fake init startFake([streamAnswer(STREAM_THINKING[..8])]);
    def s as Stream init openStream(fakeClient($f), streamRequest());
    try {
        readAll($s);
        missed("a stream without message_stop");
    } catch (e) {
        testing.assertEqual($e.kind, "closed");
        testing.assertContains(
            $e.message,
            "anthropic: messages stream: the stream ended before message_stop");
    }
    try {
        streamReply($s);
        missed("a reply of a stream not done");
    } catch (e) {
        testing.assertEqual($e.kind, "anthropic");
        testing.assertContains($e.message, "the stream is not done");
    }
    stopFake($f);
}

func testStreamCapsAndDeadline() {
    # the whole stream over the client's maxBytes
    def f as Fake init startFake([streamAnswer(STREAM_THINKING)]);
    def c as Client init fakeClient($f);
    $c.maxBytes = 1200;
    try {
        readAll(openStream($c, streamRequest()));
        missed("a stream over the cap");
    } catch (e) {
        testing.assertEqual($e.kind, "limit");
        testing.assertContains($e.message, "anthropic: messages stream: ");
    }
    stopFake($f);
    # no answer within the timeout
    def g as Fake init startFake(["SLEEP 1500\n\n"]);
    def slow as Client init fakeClient($g);
    $slow.timeoutMs = 300;
    try {
        openStream($slow, streamRequest());
        missed("a reply too late");
    } catch (e) {
        testing.assertEqual($e.kind, "timeout");
        testing.assertContains($e.message, "anthropic: messages stream: no reply within 300 ms");
    }
    stopFake($g);
    # a closed port: the NetError, unchanged, after the retries
    def l as net.Listener init net.listen("127.0.0.1:0");
    def addr as string init net.address($l);
    net.close($l);
    def r as Client init withBaseUrl(client(KEY), "http://" + $addr);
    $r.backoffMs = 10;
    try {
        openStream($r, streamRequest());
        missed("a closed port");
    } catch (e) {
        testing.assertEqual($e.kind, "net");
        def ne as net.NetError init $e;
        testing.assertFalse($ne.sent);
    }
}

func testStreamClosedByTheServerMidReplyIsKindClosed() {
    def l as net.Listener init net.listen("127.0.0.1:0");
    def addr as string init net.address($l);
    def t as task of int init spawn {
        return serveRaw(
            $l,
            [
                "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n" +
                    "Transfer-Encoding: chunked\r\n\r\n" +
                    "23\r\nevent: ping\ndata: " + '{"type":"ping"}' + "\n\n\r\n"
            ]);
    };
    def c as Client init withTimeout(withBaseUrl(client(KEY), "http://" + $addr), 2000);
    def s as Stream init openStream($c, streamRequest());
    try {
        readAll($s);
        missed("a cut stream");
    } catch (e) {
        testing.assertEqual($e.kind, "closed");
        testing.assertContains($e.message, "anthropic: messages stream: ");
    }
    testing.assertEqual(task.wait($t), 1);
    net.close($l);
}

func testStreamBadEventsStayInKind() {
    def big as string init "99999999999999999999999";
    for (def bad in [
        "oops " + KEY,
        '{"type":"content_block_start","index":' + $big + ',"content_block":{"type":"text"}}'
    ]) {
        def f as Fake init startFake([
            "200\ncontent-type: text/event-stream\n\n" +
                'data: {"type":"message_start","message":{"content":[]}}' +
                "\n\ndata: " + $bad + "\n\n"
        ]);
        try {
            readAll(openStream(fakeClient($f), streamRequest()));
            missed($bad);
        } catch (e) {
            testing.assertEqual($e.kind, "anthropic");
            testing.assertFalse(strings.contains($e.message, KEY));
        }
        stopFake($f);
    }
}

# Cut right after a tool call started: the call has no input yet and is left
# out, a finished block of another type without deltas is kept.
func testStreamCutBeforeAToolInput() {
    def thinking as string init '{"type":"redacted_thinking","data":"b3BhcXVl"}';
    def call as string init '{"type":"tool_use","id":"t","name":"n","input":{}}';
    for (def one in [
        [$call, "max_tokens", "[]"],
        [$call, "model_context_window_exceeded", "[]"],
        [$call, "tool_use", "[" + $call + "]"],
        [$thinking, "max_tokens", "[" + $thinking + "]"]
    ]) {
        def f as Fake init startFake([
            streamAnswer([
                STREAM_TOOL[0],
                STREAM_TOOL[1],
                'content_block_start',
                '{"type":"content_block_start","index":0,"content_block":' + $one[0] + '}',
                'content_block_stop',
                '{"type":"content_block_stop","index":0}',
                'message_delta',
                '{"type":"message_delta","delta":{"stop_reason":"' + $one[1] + '"}}',
                'message_stop',
                '{"type":"message_stop"}'
            ])
        ]);
        def got as list of StreamEvent init readAll(openStream(fakeClient($f), streamRequest()));
        def reply as json.Value init streamReply($got[len($got) - 1].stream);
        stopFake($f);
        testing.assertEqual(json.encode(json.get($reply, "/content")), $one[2]);
    }
}

# The pieces come out in order, whatever their number, and stay few: each event
# copies the list.
func testStreamedPieces() {
    def parts as list of string init [];
    def want as list of string init [];
    testing.assertEqual(joined($parts), "");
    for (def i in 0..1000) {
        def piece as string init convert.toString($i) + ",";
        $parts = grown(grown($parts, $piece), "");
        $want[] = $piece;
        testing.assertTrue(len($parts) <= 10);
        if ($i % 37 == 0) {
            testing.assertEqual(joined($parts), strings.join($want, ""));
        }
    }
    testing.assertEqual(joined($parts), strings.join($want, ""));
}

# A reply cut at max_tokens inside a tool input keeps the text before it; the
# cut call is left out rather than returned with an empty input.
func testStreamCutInsideAToolInputKeepsTheText() {
    for (def why in ["max_tokens", "model_context_window_exceeded"]) {
        def events as list of string init [];
        for (def part in STREAM_TOOL) {
            if (not strings.contains($part, "is\\\", ")) {
                $events[] = strings.replace(
                    $part,
                    '"stop_reason":"tool_use"',
                    '"stop_reason":"' + $why + '"');
            } else {
                # its event name went in already
                $events = $events[..len($events) - 1];
            }
        }
        def f as Fake init startFake([streamAnswer($events)]);
        def got as list of StreamEvent init readAll(openStream(fakeClient($f), streamRequest()));
        def last as Stream init $got[len($got) - 1].stream;
        def reply as json.Value init streamReply($last);
        stopFake($f);
        testing.assertEqual(stopReason($reply), $why);
        testing.assertEqual(text($reply), "Checking.");
        testing.assertEqual(len(toolCalls($reply)), 0);
        testing.assertEqual($last.pieces[1], '{"location": "Par');
    }
}
