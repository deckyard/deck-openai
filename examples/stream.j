#!/usr/bin/env -S jennifer run
# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0
# pragma-jennifer-capability: net

/**
 * Print an answer as it is generated: jennifer run examples/stream.j "Tell me about tides."
 *
 * OPENAI_API_KEY is the key, OPENAI_BASE_URL another server (such as
 * http://127.0.0.1:11434/v1 for Ollama, which needs no key), OPENAI_MODEL
 * the model (gpt-5.4-mini by default). Prints the text piece by piece, then
 * the finish reason and the tokens used.
 */
use io;
use json;
use os;

import "../src/openai.j" as openai;

def args as list of string init os.ARGS[1..len(os.ARGS)];
def key as string init os.getEnv("OPENAI_API_KEY");
def base as string init os.getEnv("OPENAI_BASE_URL");
def model as string init os.getEnv("OPENAI_MODEL");
if (len($args) != 1 or ($key == "" and $base == "")) {
    io.printf("usage: OPENAI_API_KEY=... [OPENAI_BASE_URL=...] stream.j QUESTION\n");
    exit 0;
}
if ($model == "") {
    $model = "gpt-5.4-mini";
}
def c as openai.Client init openai.client($key);
if ($base != "") {
    $c = openai.withBaseUrl($c, $base);
}
def req as json.Value init openai.addUserText(openai.newRequest($model), $args[0]);
try {
    def s as openai.Stream init openai.openStream($c, $req);
    while (true) {
        def ch as openai.Chunk init openai.next($s);
        $s = $ch.stream;
        if ($ch.done) {
            break;
        }
        io.printf("%s", $ch.text);
    }
    def reply as json.Value init openai.streamReply($s);
    def u as openai.Usage init openai.usage($reply);
    io.printf(
        "\n\n(%s; %d prompt tokens, %d generated)\n",
        openai.finishReason($reply),
        $u.inputTokens,
        $u.outputTokens);
} catch (e) {
    io.printf("\n%s\n", $e.message);
    exit 2;
}
