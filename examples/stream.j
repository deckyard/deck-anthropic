#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.29.0
# pragma-jennifer-capability: net

/**
 * A streamed reply: jennifer run examples/stream.j "Why do the Galilean moons differ?"
 *
 * Reads the API key from ANTHROPIC_API_KEY (and a gateway from
 * ANTHROPIC_BASE_URL, when set). Prints the thinking summary to stderr and
 * the answer to stdout as they arrive, then the token counts of the whole
 * reply. Exits 2 when the request fails.
 */
use io;
use json;
use os;

import "../src/anthropic.j" as anthropic;

if (not os.hasEnv("ANTHROPIC_API_KEY")) {
    io.eprintf("set ANTHROPIC_API_KEY first\n");
    exit 0;
}
def question as string init "In four sentences: why do the Galilean moons differ so much?";
if (len(os.ARGS) > 1) {
    $question = os.ARGS[1];
}

def c as anthropic.Client init anthropic.client(os.getEnv("ANTHROPIC_API_KEY"));
if (os.hasEnv("ANTHROPIC_BASE_URL")) {
    $c = anthropic.withBaseUrl($c, os.getEnv("ANTHROPIC_BASE_URL"));
}
def req as json.Value init anthropic.newRequest(anthropic.DEFAULT_MODEL);
$req = anthropic.withThinking($req, "summarized");
$req = anthropic.addUserText($req, $question);

try {
    def s as anthropic.Stream init anthropic.openStream($c, $req);
    while (true) {
        def ev as anthropic.StreamEvent init anthropic.next($s);
        $s = $ev.stream;
        if ($ev.done) {
            break;
        }
        if ($ev.thinking != "") {
            io.eprintf("%s", $ev.thinking);
        }
        io.printf("%s", $ev.text);
    }
    io.printf("\n");
    def u as anthropic.Usage init anthropic.usage(anthropic.streamReply($s));
    io.printf("%d tokens in, %d out\n", $u.inputTokens, $u.outputTokens);
} catch (e) {
    io.eprintf("%s\n", $e.message);
    exit 2;
}
