# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# openai - white-box tests for the stream topic. Spliced into openai_test.j
# via include.

# A streamed text reply as OpenAI sends it: the role first, the text in
# pieces, the finish reason, the usage in a chunk with no choices, [DONE].
def const TEXT_EVENTS as list of string init [
    '{"id":"chatcmpl-1","object":"chat.completion.chunk","created":1765000000,' +
        '"model":"gpt-5.4-mini","choices":[{"index":0,"delta":{"role":"assistant","content":""},' +
        '"finish_reason":null}]}',
    '{"id":"chatcmpl-1","object":"chat.completion.chunk","created":1765000000,' +
        '"model":"gpt-5.4-mini","choices":[{"index":0,"delta":{"content":"Hello"},' +
        '"finish_reason":null}]}',
    '{"id":"chatcmpl-1","object":"chat.completion.chunk","created":1765000000,' +
        '"model":"gpt-5.4-mini","choices":[{"index":0,"delta":{"content":" there."},' +
        '"finish_reason":null}]}',
    '{"id":"chatcmpl-1","object":"chat.completion.chunk","created":1765000000,' +
        '"model":"gpt-5.4-mini","choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}',
    '{"id":"chatcmpl-1","object":"chat.completion.chunk","created":1765000000,' +
        '"model":"gpt-5.4-mini","choices":[],"usage":{"prompt_tokens":9,"completion_tokens":3,' +
        '"total_tokens":12,"prompt_tokens_details":{"cached_tokens":0},' +
        '"completion_tokens_details":{"reasoning_tokens":0}}}',
    '[DONE]'
];

# Two parallel tool calls, their arguments in pieces.
def const TOOL_EVENTS as list of string init [
    '{"id":"chatcmpl-2","object":"chat.completion.chunk","created":1765000001,' +
        '"model":"gpt-5.4-mini","choices":[{"index":0,"delta":{"role":"assistant","content":null,' +
        '"tool_calls":[{"index":0,"id":"call_a","type":"function",' +
        '"function":{"name":"get_weather","arguments":""}}]},"finish_reason":null}]}',
    '{"id":"chatcmpl-2","object":"chat.completion.chunk","created":1765000001,' +
        '"model":"gpt-5.4-mini","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,' +
        '"function":{"arguments":"{\"city\": "}}]},"finish_reason":null}]}',
    '{"id":"chatcmpl-2","object":"chat.completion.chunk","created":1765000001,' +
        '"model":"gpt-5.4-mini","choices":[{"index":0,"delta":{"tool_calls":[{"index":0,' +
        '"function":{"arguments":"\"Paris\"}"}}]},"finish_reason":null}]}',
    '{"id":"chatcmpl-2","object":"chat.completion.chunk","created":1765000001,' +
        '"model":"gpt-5.4-mini","choices":[{"index":0,"delta":{"tool_calls":[{"index":1,' +
        '"id":"call_b","type":"function","function":{"name":"get_weather",' +
        '"arguments":"{\"city\": \"Oslo\"}"}}]},"finish_reason":null}]}',
    '{"id":"chatcmpl-2","object":"chat.completion.chunk","created":1765000001,' +
        '"model":"gpt-5.4-mini","choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}',
    '[DONE]'
];

/**
 * An event-stream answer for the fake: each event as a `data:` line.
 *
 * @param events {list of string} the events' data
 * @return {string} the answer
 */
func sseAnswer(events as list of string) as string {
    def out as string init "200\nContent-Type: text/event-stream\n\n";
    for (def e in $events) {
        $out = $out + "data: " + $e + "\n\n";
    }
    return $out;
}

/**
 * Read a stream to its end.
 *
 * @param s {Stream} the stream
 * @return {list of Chunk} every chunk, the done one last
 */
func readAll(s as Stream) as list of Chunk {
    def st as Stream init $s;
    def out as list of Chunk init [];
    while (true) {
        def ch as Chunk init next($st);
        $st = $ch.stream;
        $out[] = $ch;
        if ($ch.done) {
            return $out;
        }
    }
    return $out;
}

/**
 * Open a stream against a fake giving one answer, read it whole, and
 * return the error it throws.
 *
 * @param answerText {string} the fake's answer
 * @param c {Client} the client; its base URL is set to the fake
 * @return {Error} the error, as kind and message
 */
func streamError(answerText as string, c as Client) as Error {
    def f as Fake init startFake({"POST /v1/chat/completions": $answerText});
    try {
        readAll(openStream(withBaseUrl($c, $f.base), addUserText(newRequest("m"), "hi")));
        missed("a stream that should fail");
    } catch (e) {
        stopFake($f);
        return Error{kind: $e.kind, message: $e.message};
    }
    stopFake($f);
    return Error{kind: "", message: ""};
}

func testStreamText() {
    def f as Fake init startFake({"POST /v1/chat/completions": sseAnswer(TEXT_EVENTS)});
    def c as Client init withOrganization(fakeClient($f), "org-1");
    def s as Stream init openStream($c, addUserText(newRequest("gpt-5.4-mini"), "Say hello."));
    def chunks as list of Chunk init readAll($s);
    testing.assertEqual(len($chunks), 5);
    testing.assertEqual($chunks[0].text, "Hello");
    testing.assertEqual($chunks[1].text, " there.");
    testing.assertEqual($chunks[2].finishReason, "stop");
    testing.assertTrue($chunks[3].hasUsage);
    testing.assertEqual($chunks[3].usage.totalTokens, 12);
    testing.assertTrue($chunks[4].done);
    def last as Stream init $chunks[4].stream;
    # reading on after the end returns the end again
    testing.assertTrue(next($last).done);
    def reply as json.Value init streamReply($last);
    testing.assertEqual(
        json.encode($reply),
        '{"id":"chatcmpl-1","object":"chat.completion","created":1765000000,' +
            '"model":"gpt-5.4-mini","choices":[{"index":0,"message":{"role":"assistant",' +
            '"content":"Hello there."},"finish_reason":"stop"}],"usage":{"prompt_tokens":9,' +
            '"completion_tokens":3,"total_tokens":12,"prompt_tokens_details":{"cached_tokens":0},' +
            '"completion_tokens_details":{"reasoning_tokens":0}}}');
    testing.assertEqual(text($reply), "Hello there.");
    testing.assertEqual(finishReason($reply), "stop");
    testing.assertEqual(usage($reply).inputTokens, 9);
    closeStream($last);
    def seen as list of string init stopFake($f);
    testing.assertEqual(len($seen), 1);
    testing.assertEqual(
        headOf($seen[0]),
        "POST /v1/chat/completions|Content-Type=application/json|Authorization=Bearer " + KEY +
            "|OpenAI-Organization=org-1");
    testing.assertEqual(
        json.encode(bodyOf($seen[0])),
        '{"model":"gpt-5.4-mini","messages":[{"role":"user","content":"Say hello."}],' +
            '"stream":true,"stream_options":{"include_usage":true}}');
}

func testStreamKeepsTheCallersStreamOptions() {
    def f as Fake init startFake({"POST /v1/chat/completions": sseAnswer(TEXT_EVENTS[1..])});
    def req as json.Value init json.set(
        addUserText(newRequest("m"), "x"),
        "/stream_options",
        json.decode('{"include_usage": false}'));
    readAll(openStream(fakeClient($f), $req));
    def seen as list of string init stopFake($f);
    testing.assertEqual(
        json.encode(json.get(bodyOf($seen[0]), "/stream_options")),
        '{"include_usage":false}');
}

func testStreamToolCalls() {
    def f as Fake init startFake({"POST /v1/chat/completions": sseAnswer(TOOL_EVENTS)});
    def req as json.Value init addTool(
        addUserText(newRequest("gpt-5.4-mini"), "Weather in Paris and Oslo?"),
        tool("get_weather", "Current weather", json.decode(WEATHER_SCHEMA)));
    def chunks as list of Chunk init readAll(openStream(fakeClient($f), $req));
    testing.assertEqual(len($chunks[0].toolCalls), 1);
    testing.assertEqual(
        $chunks[0].toolCalls[0],
        ToolCallDelta{
            index: 0,
            id: "call_a",
            name: "get_weather",
            type: "function",
            arguments: "",
        });
    testing.assertEqual($chunks[1].toolCalls[0].arguments, '{"city": ');
    testing.assertEqual($chunks[3].toolCalls[0].index, 1);
    testing.assertEqual($chunks[4].finishReason, "tool_calls");
    def reply as json.Value init streamReply($chunks[len($chunks) - 1].stream);
    testing.assertEqual(
        json.encode(json.get($reply, "/choices/0/message")),
        '{"role":"assistant","content":null,"tool_calls":[{"id":"call_a","type":"function",' +
            '"function":{"name":"get_weather","arguments":"{\"city\": \"Paris\"}"}},' +
            '{"id":"call_b","type":"function","function":{"name":"get_weather",' +
            '"arguments":"{\"city\": \"Oslo\"}"}}]}');
    def calls as list of ToolCall init toolCalls($reply);
    testing.assertEqual(len($calls), 2);
    testing.assertEqual(json.asString($calls[1].input, "/city"), "Oslo");
    # the assembled reply goes back as the assistant's turn
    def follow as json.Value init addReply($req, $reply);
    testing.assertEqual(
        json.asString($follow, "/messages/1/tool_calls/0/function/arguments"),
        '{"city": "Paris"}');
    testing.assertEqual(usage($reply).totalTokens, 0);
    stopFake($f);
}

func testStreamReasoningAndRefusal() {
    def f as Fake init startFake({
        "POST /v1/chat/completions": sseAnswer([
            '{"id":"x","choices":[{"index":0,"delta":{"reasoning_content":"Think."}}]}',
            '{"id":"x","choices":[{"index":0,"delta":{"refusal":"No."}}]}',
            '{"id":"x","choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}',
            '[DONE]'
        ])
    });
    def chunks as list of Chunk init readAll(openStream(
        fakeClient($f),
        addUserText(newRequest("m"), "x")));
    testing.assertEqual($chunks[0].reasoning, "Think.");
    testing.assertEqual($chunks[1].refusal, "No.");
    def reply as json.Value init streamReply($chunks[3].stream);
    testing.assertEqual(refusal($reply), "No.");
    testing.assertEqual(json.asString($reply, "/choices/0/message/reasoning_content"), "Think.");
    stopFake($f);
}

func testStreamAzureVersioned() {
    def f as Fake init startFake({
        "POST /openai/deployments/dep-4o/chat/completions?api-version=2024-10-21": sseAnswer(
            TEXT_EVENTS)
    });
    def root as string init $f.base[..len($f.base) - 3];
    def c as Client init azureVersioned($root, "azure-key-2", AZURE_API_VERSION);
    readAll(openStream($c, addUserText(newRequest("dep-4o"), "hi")));
    def seen as list of string init stopFake($f);
    testing.assertEqual(
        headOf($seen[0]),
        "POST " +
            "/openai/deployments/dep-4o/chat/completions?api-version=2024-10-21|Content-Type=" +
            "application/json|api-key=azure-key-2");
}

func testStreamRefusedIsNotRetried() {
    def f as Fake init startFake({
        "POST /v1/chat/completions": "429\nContent-Type: application/json\nretry-after-ms: 1500\n" +
            "x-request-id: req_9\n\n" +
            '{"error": {"message": "Rate limit reached", "type": "requests", "param": null,' +
            ' "code": "rate_limit_exceeded"}}'
    });
    try {
        openStream(fakeClient($f), addUserText(newRequest("m"), "x"));
        missed("a refused stream");
    } catch (e) {
        def err as OpenaiError init $e;
        testing.assertEqual($err.status, 429);
        testing.assertEqual($err.code, "rate_limit_exceeded");
        testing.assertEqual($err.retryAfterMs, 1500);
        testing.assertEqual($err.requestId, "req_9");
        testing.assertContains($err.message, "openai: stream \"m\": Rate limit reached (HTTP 429");
    }
    testing.assertEqual(len(stopFake($f)), 1);
}

func testStreamNotAnEventStream() {
    def e as Error init streamError(answer(200, CHAT_DOCS), client(KEY));
    testing.assertEqual($e.kind, "openai");
    testing.assertContains($e.message, "answered 200 without an event stream");
}

func testStreamErrorEvent() {
    def e as Error init streamError(
        sseAnswer([
            TEXT_EVENTS[1],
            '{"error": {"message": "The server had an error (key ' + KEY +
                ')", "type": "server_error", "code": null}}'
        ]),
        client(KEY));
    testing.assertEqual($e.kind, "openai");
    testing.assertContains(
        $e.message,
        "openai: stream \"m\": The server had an error (key ***) (in the stream," +
            " type server_error)");
}

func testStreamEndedBeforeDone() {
    def e as Error init streamError(sseAnswer(TEXT_EVENTS[..4]), client(KEY));
    testing.assertEqual($e.kind, "closed");
    testing.assertContains($e.message, "openai: stream \"m\": the stream ended before [DONE]");
}

func testStreamMalformedEvents() {
    for (def bad in [
        'not json',
        '[1]',
        '{"choices": {}}',
        '{"choices": [{"index": 1, "delta": {"content": "x"}}]}',
        '{"choices": [{"index": 1e30, "delta": {"content": "x"}}]}',
        '{"choices": [{"index": "0", "delta": {"content": "x"}}]}',
        '{"choices": ["x"]}',
        '{"choices": [{"index": 0, "delta": "x"}]}',
        '{"choices": [{"index": 0, "delta": {"tool_calls": [{"index": 2}]}}]}',
        '{"choices": [{"index": 0, "delta": {"tool_calls": [{"function": {}}]}}]}'
    ]) {
        def e as Error init streamError(sseAnswer([$bad, '[DONE]']), client(KEY));
        testing.assertEqual($e.kind, "openai");
    }
}

func testStreamWithoutAFinishReason() {
    def text as string init '{"choices":[{"index":0,"delta":{"content":"a"}}]}';
    for (def events in [["[DONE]"], [$text, "[DONE]"]]) {
        def e as Error init streamError(sseAnswer($events), client(KEY));
        testing.assertEqual($e.kind, "closed");
        testing.assertContains($e.message, "ended without a finish reason");
    }
}

# Some servers leave out a zero index and an empty delta, or send "" as the
# finish reason of a chunk that has none.
func testStreamOmittedMembers() {
    def f as Fake init startFake({
        "POST /v1/chat/completions": sseAnswer([
            '{"choices":[{"delta":{"content":"a"},"finish_reason":""}]}',
            '{"choices":[{"index":0,"finish_reason":"stop"}]}',
            '{"choices":[{"index":0,"delta":null,"finish_reason":""}]}',
            "[DONE]"
        ])
    });
    def all as list of Chunk init readAll(
        openStream(fakeClient($f), addUserText(newRequest("m"), "x")));
    def reply as json.Value init streamReply($all[len($all) - 1].stream);
    testing.assertEqual([text($reply), finishReason($reply)], ["a", "stop"]);
    stopFake($f);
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

func testStreamCap() {
    def big as string init '{"choices":[{"index":0,"delta":{"content":"' +
        strings.replicate("x", 70000) +
        '"}}]}';
    def e as Error init streamError(sseAnswer([$big, '[DONE]']), withMaxBytes(client(KEY), 65536));
    testing.assertEqual($e.kind, "limit");
    testing.assertContains($e.message, "openai: stream \"m\": ");
}

func testStreamRefusesBeforeSending() {
    def c as Client init withBaseUrl(client(KEY), "http://example.com/v1");
    for (def bad in [
        addUserText(newRequest("m"), "x"),
        json.set(addUserText(newRequest("m"), "x"), "/n", 2),
        json.decode('{"messages": []}'),
        json.decode('[]')
    ]) {
        try {
            openStream($c, $bad);
            missed(json.encode($bad));
        } catch (e) {
            testing.assertEqual($e.kind, "openai");
        }
    }
    try {
        openStream($c, addUserText(newRequest("m"), "x"));
    } catch (e) {
        testing.assertContains($e.message, "plain http to \"example.com\"");
    }
}

func testStreamReplyBeforeTheEnd() {
    def f as Fake init startFake({"POST /v1/chat/completions": sseAnswer(TEXT_EVENTS)});
    def s as Stream init openStream(fakeClient($f), addUserText(newRequest("m"), "x"));
    def ch as Chunk init next($s);
    try {
        streamReply($ch.stream);
        missed("a reply before the end");
    } catch (e) {
        testing.assertEqual($e.kind, "openai");
        testing.assertContains($e.message, "the stream is not done");
    }
    closeStream($ch.stream);
    closeStream($ch.stream);
    stopFake($f);
}

func testStreamUnreachable() {
    def l as net.Listener init net.listen("127.0.0.1:0");
    def addr as string init net.address($l);
    net.close($l);
    try {
        openStream(
            withBaseUrl(client(KEY), "http://" + $addr + "/v1"),
            addUserText(newRequest("m"), "x"));
        missed("a closed port");
    } catch (e) {
        testing.assertEqual($e.kind, "net");
    }
}

func testChatPointsAtOpenStream() {
    def c as Client init withBaseUrl(client(""), "http://127.0.0.1:9/v1");
    try {
        chat($c, json.set(addUserText(newRequest("m"), "x"), "/stream", true));
        missed("chat with stream");
    } catch (e) {
        testing.assertContains($e.message, "use openStream");
    }
}

func testStreamNullErrorIsNoError() {
    def f as Fake init startFake({
        "POST /v1/chat/completions": sseAnswer([
            '{"error":null,"choices":[{"index":0,"delta":{"content":"hi"},"finish_reason":"stop"}]}',
            "[DONE]"
        ])
    });
    def all as list of Chunk init readAll(
        openStream(fakeClient($f), addUserText(newRequest("m"), "x")));
    testing.assertEqual(text(streamReply($all[len($all) - 1].stream)), "hi");
    stopFake($f);
}
