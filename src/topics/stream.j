# SPDX-License-Identifier: LGPL-3.0-only
# SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev>
# pragma-jennifer-version: >=0.30.0

# openai - streamed chat completions. Spliced into openai.j via include.

# MAX_STREAM_CALLS caps the tool calls one streamed reply may build up.
def const MAX_STREAM_CALLS as int init 1024;

/**
 * A reply being streamed: the open event stream and what has arrived so
 * far. Read it with `next` until a chunk is `done`, then take the whole
 * reply with `streamReply`. Thread it forward (`$s = $ch.stream;`): copies
 * share the connection.
 *
 * @field events {sse.Stream} the event stream under it
 * @field what {string} the request, for messages
 * @field key {string} the client's API key, masked in messages
 * @field head {json.Value} the chunks' fields other than `choices` and `usage`, as they arrived
 *   (`id`, `model`, `created`, ...)
 * @field calls {list of json.Value} the tool calls so far, their arguments not yet set
 * @field arguments {list of list of string} each tool call's arguments (or custom input) so far, in
 *   the pieces `grown` keeps
 * @field content {list of string} the message's text so far, in such pieces
 * @field reasoning {list of string} the reasoning text so far (`reasoning_content`, or `reasoning`
 *   as some servers name it), in such pieces
 * @field refusal {list of string} the refusal so far, in such pieces
 * @field finish {string} the finish reason, once sent
 * @field usage {json.Value} the `usage` object, once sent; JSON `null` before
 * @field reply {json.Value} the whole reply as a `chat.completion`, once `done`
 * @field done {bool} whether `[DONE]` has arrived
 */
export def struct Stream {
    events as sse.Stream,
    what as string,
    key as string,
    head as json.Value,
    calls as list of json.Value,
    arguments as list of list of string,
    content as list of string,
    reasoning as list of string,
    refusal as list of string,
    finish as string,
    usage as json.Value,
    reply as json.Value,
    done as bool
};

/**
 * A piece of a streamed tool call. The first piece of a call carries its
 * `id` and `name`; later ones add to its `arguments`.
 *
 * @field index {int} which tool call of the reply, from 0
 * @field id {string} the call's id, `""` after its first piece
 * @field name {string} the function's name, `""` after its first piece
 * @field type {string} `function`, or `custom` for a custom tool, in the first piece; `""` after it
 * @field arguments {string} the next piece of the arguments (or of a custom tool's input), `""` for
 *   none
 */
export def struct ToolCallDelta {
    index as int,
    id as string,
    name as string,
    type as string,
    arguments as string
};

/**
 * One event of a streamed reply, as `next` returns it: a piece of text,
 * reasoning or refusal, pieces of tool calls, the finish reason, the usage,
 * or the end.
 *
 * @field text {string} answer text that arrived, `""` for none
 * @field reasoning {string} reasoning text that arrived, `""` for none
 * @field refusal {string} refusal text that arrived, `""` for none
 * @field toolCalls {list of ToolCallDelta} tool call pieces that arrived
 * @field finishReason {string} why the model stopped, in the chunk that says so: `stop`, `length`,
 *   `tool_calls`, `content_filter`; `""` otherwise
 * @field usage {Usage} the tokens used, in the last chunk before the end (`hasUsage`)
 * @field hasUsage {bool} whether this chunk carries the usage
 * @field done {bool} whether the reply has ended (`[DONE]`); everything else is then empty
 * @field stream {Stream} the stream to read on from
 */
export def struct Chunk {
    text as string,
    reasoning as string,
    refusal as string,
    toolCalls as list of ToolCallDelta,
    finishReason as string,
    usage as Usage,
    hasUsage as bool,
    done as bool,
    stream as Stream
};

/**
 * Send a Chat Completions request with `stream` on, and return once the
 * server has answered 200 with an event stream: nothing of the reply is
 * read yet. `stream_options.include_usage` is set unless the request has
 * `stream_options` of its own, so the last chunk carries the usage. The
 * client's settings apply: base URL, Azure deployment, key, headers, TLS;
 * its timeout is the longest wait for the next byte, and its `maxBytes`
 * caps the whole stream. A stream is never retried: a refused one throws at
 * once.
 *
 * @param c {Client} the client
 * @param request {json.Value} the request, as for `chat`
 * @return {Stream} the stream
 * @throws {OpenaiError} when the request is malformed (no model, `n` other than 1), the client
 *   would send the key over plain http to another machine, or the server refuses the request (its
 *   status, type, code and wait, as from `chat`)
 * @throws {Error} kind "net" (a `net.NetError`, unchanged), "timeout", "limit" or "cancelled"
 * @example
 *   def s as openai.Stream init openai.openStream($c, $req);
 */
export func openStream(c as Client, request as json.Value) as Stream {
    checkRequest($request, "openStream");
    if (json.typeOf($request, "/model") != "string" or json.asString($request, "/model") == "") {
        fail("openStream: the request names no model");
    }
    if (json.has($request, "/n") and
        (json.typeOf($request, "/n") != "int" or json.asInt($request, "/n") != 1)) {
        fail("openStream: a stream reads one choice; leave n out or set it to 1");
    }
    checkPlain($c);
    def model as string init json.asString($request, "/model");
    def what as string init "stream " + shown($model);
    def body as json.Value init json.set($request, "/stream", true);
    if (not json.has($body, "/stream_options")) {
        $body = json.set($body, "/stream_options", json.map({"include_usage": true}));
    }
    def none as json.Value init json.decode("null");
    def s as Stream init Stream{
        events: sse.Stream{},
        what: $what,
        key: $c.apiKey,
        head: json.map(),
        calls: [],
        arguments: [],
        content: [],
        reasoning: [],
        refusal: [],
        finish: "",
        usage: $none,
        reply: $none,
        done: false
    };
    try {
        $s.events = sse.open(
            "POST",
            urlOf($c, "/chat/completions", $model),
            headersOf($c, true),
            json.encode($body),
            httpOptions($c.timeoutMs, $c.maxBytes, $c.tls));
    } catch (e) {
        if ($e.kind == "sse") {
            def se as sse.SseError init $e;
            if ($se.status == 200) {
                fail($what + ": " + shown($c.baseUrl) +
                    " answered 200 without an event stream; does it stream?");
            }
            throw errorOf(
                http.BytesResponse{
                    status: $se.status,
                    statusText: "refused",
                    headers: $se.headers,
                    body: encoding.encode("utf-8", $se.body)
                },
                $what,
                $c.apiKey);
        }
        streamFailure($e.kind, $e.message, $what, shown($c.baseUrl), $c.apiKey);
        throw $e;
    }
    return $s;
}

/**
 * Throw the failure of a stream other than a refusal: a cap as kind
 * "limit" with the request in front, a malformed or undecodable stream as
 * an OpenaiError. Returns for the kinds passed on unchanged ("net",
 * "timeout", "closed", "cancelled"); the caller rethrows those.
 *
 * @param kind {string} the caught kind
 * @param message {string} the caught message
 * @param what {string} the request
 * @param source {string} who sent the stream, for the message: the quoted base URL, or "the server"
 * @param key {string} the client's API key, masked
 */
func streamFailure(
    kind as string,
    message as string,
    what as string,
    source as string,
    key as string) {
    if ($kind == "limit") {
        failLimit($what + ": " + cleaned(unkeyed($message, $key), 300));
    }
    if (lists.contains(GENERIC_KINDS, $kind) or $kind == "openai") {
        return;
    }
    if ($kind == "http" or $kind == "sse") {
        fail($what + ": " + $source + " sent no valid stream: " +
            cleaned(unkeyed($message, $key), 300));
    }
    fail($what + ": " + cleaned(unkeyed($message, $key), 300));
}

/**
 * The next piece of a streamed reply, waiting for it. Chunks that carry
 * nothing (the opening one with only the role, keep-alives) are skipped.
 * After `[DONE]` the connection is closed and the chunk is `done`; reading
 * on returns `done` again. After an error the connection is closed.
 *
 * @param s {Stream} the stream, from `openStream` or the last chunk
 * @return {Chunk} the piece and the stream to read on from
 * @throws {OpenaiError} when the server sends an error event (status 200, its type and code) or a
 *   malformed chunk
 * @throws {Error} kind "closed" when the stream ends before `[DONE]`, or at `[DONE]` without a
 *   finish reason; "limit" for an event over 16
 *   MiB or a stream over the client's `maxBytes`; "timeout", "net" and "cancelled" unchanged
 * @example
 *   while (true) {
 *       def ch as openai.Chunk init openai.next($s);
 *       $s = $ch.stream;
 *       if ($ch.done) {
 *           break;
 *       }
 *       io.printf("%s", $ch.text);
 *   }
 */
export func next(s as Stream) as Chunk {
    def st as Stream init $s;
    if ($st.done) {
        return emptyChunk($st, true);
    }
    try {
        while (true) {
            def r as sse.Read init sse.next($st.events);
            $st.events = $r.stream;
            if ($r.done) {
                throw Error{
                    kind: "closed",
                    message: "openai: " + $st.what + ": the stream ended before [DONE]"
                };
            }
            def ch as Chunk init chunkOf($st, $r.event);
            $st = $ch.stream;
            if ($ch.done) {
                sse.close($st.events);
                return $ch;
            }
            if ($ch.text != "" or $ch.reasoning != "" or $ch.refusal != "" or
                len($ch.toolCalls) > 0 or $ch.finishReason != "" or $ch.hasUsage) {
                return $ch;
            }
        }
    } catch (e) {
        sse.close($st.events);
        streamFailure($e.kind, $e.message, $st.what, "the server", $st.key);
        throw $e;
    }
    return emptyChunk($st, true);
}

/**
 * A chunk that carries nothing.
 *
 * @param s {Stream} the stream
 * @param done {bool} whether it is the end
 * @return {Chunk} the chunk
 */
func emptyChunk(s as Stream, done as bool) as Chunk {
    def u as Usage;
    return Chunk{
        text: "",
        reasoning: "",
        refusal: "",
        toolCalls: [],
        finishReason: "",
        usage: $u,
        hasUsage: false,
        done: $done,
        stream: $s
    };
}

/**
 * Take in one event: a `chat.completion.chunk`, `[DONE]`, or an error.
 *
 * @param s {Stream} the stream
 * @param ev {sse.Event} the event
 * @return {Chunk} what it added
 */
func chunkOf(s as Stream, ev as sse.Event) as Chunk {
    def st as Stream init $s;
    if (strings.trim($ev.data) == "[DONE]") {
        if ($st.finish == "") {
            throw Error{
                kind: "closed",
                message: "openai: " + $st.what + ": the stream ended without a finish reason"
            };
        }
        $st.reply = assembled($st);
        $st.done = true;
        return emptyChunk($st, true);
    }
    def v as json.Value;
    try {
        $v = json.decode($ev.data);
    } catch (e) {
        if (lists.contains(GENERIC_KINDS, $e.kind)) {
            throw $e;
        }
        fail($st.what + ": an event is not JSON: " + shown(unkeyed($ev.data, $st.key)));
    }
    if (json.typeOf($v) != "map") {
        fail($st.what + ": an event is a " + json.typeOf($v) + ", not an object");
    }
    def hasError as bool init not lists.contains(["missing", "null"], json.typeOf($v, "/error"));
    if ($ev.event == "error" or $hasError) {
        throw eventError($st, $v);
    }
    def ch as Chunk init emptyChunk($st, false);
    for (def k in json.keys($v)) {
        if ($k != "choices" and $k != "usage") {
            $st.head = json.set($st.head, segment($k), json.get($v, segment($k)));
        }
    }
    if (json.typeOf($v, "/usage") == "map") {
        $st.usage = json.get($v, "/usage");
        $ch.usage = usage($v);
        $ch.hasUsage = true;
    }
    def t as string init json.typeOf($v, "/choices");
    if ($t != "list" and $t != "missing" and $t != "null") {
        fail($st.what + ": a chunk's choices are not a list");
    }
    $ch.stream = $st;
    if ($t == "list") {
        for (def i in 0..json.length($v, "/choices")) {
            $ch = choiceTaken($ch, json.get($v, "/choices/" + convert.toString($i)));
        }
    }
    $st = $ch.stream;
    $st.content = grown($st.content, $ch.text);
    $st.reasoning = grown($st.reasoning, $ch.reasoning);
    $st.refusal = grown($st.refusal, $ch.refusal);
    $ch.stream = $st;
    return $ch;
}

/**
 * Take in one choice of a chunk: its delta's text, reasoning, refusal and
 * tool call pieces, and its finish reason. A choice without an `index` or a
 * `delta` is taken: servers leave out a zero and an empty object.
 *
 * @param ch {Chunk} the chunk so far, its `stream` the stream so far
 * @param c {json.Value} the choice
 * @return {Chunk} the chunk
 */
func choiceTaken(ch as Chunk, c as json.Value) as Chunk {
    def out as Chunk init $ch;
    def st as Stream init $out.stream;
    if (json.typeOf($c) != "map") {
        fail($st.what + ": a chunk's choice is a " + json.typeOf($c) + ", not an object");
    }
    def dt as string init json.typeOf($c, "/delta");
    if ($dt != "map" and $dt != "missing" and $dt != "null") {
        fail($st.what + ": a choice's delta is a " + $dt + ", not an object");
    }
    def it as string init json.typeOf($c, "/index");
    if ($it != "missing" and ($it != "int" or intAt($c, "/index", $st.what) != 0)) {
        fail($st.what + ": a chunk holds a choice other than the first");
    }
    $out.text = $out.text + stringAt($c, "/delta/content");
    $out.reasoning = $out.reasoning + stringAt($c, "/delta/reasoning_content") +
        stringAt($c, "/delta/reasoning");
    $out.refusal = $out.refusal + stringAt($c, "/delta/refusal");
    if (json.typeOf($c, "/finish_reason") == "string") {
        $out.finishReason = json.asString($c, "/finish_reason");
        if ($out.finishReason != "") {
            $st.finish = $out.finishReason;
        }
    }
    if (json.typeOf($c, "/delta/tool_calls") == "list") {
        for (def j in 0..json.length($c, "/delta/tool_calls")) {
            def d as ToolCallDelta init toolDelta(
                $st,
                json.get($c, "/delta/tool_calls/" + convert.toString($j)));
            $st = callTaken($st, $d);
            $out.toolCalls[] = $d;
        }
    }
    $out.stream = $st;
    return $out;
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
 * A string at a pointer, `""` when absent, null or not a string.
 *
 * @param v {json.Value} the document
 * @param ptr {string} the pointer
 * @return {string} the string
 */
func stringAt(v as json.Value, ptr as string) as string {
    if (json.typeOf($v, $ptr) == "string") {
        return json.asString($v, $ptr);
    }
    return "";
}

/**
 * A JSON object key as a pointer segment.
 *
 * @param key {string} the key
 * @return {string} `/` and the key, `~` and `/` escaped
 */
func segment(key as string) as string {
    return "/" + strings.replace(strings.replace($key, "~", "~0"), "/", "~1");
}

/**
 * The error of an error event: the server failed after the stream began.
 *
 * @param s {Stream} the stream
 * @param v {json.Value} the event's data
 * @return {OpenaiError} the error, status 200
 */
func eventError(s as Stream, v as json.Value) as OpenaiError {
    def e as OpenaiError init OpenaiError{
        kind: "openai",
        message: "",
        status: 200,
        type: "",
        code: "",
        param: "",
        requestId: "",
        retryAfterMs: 0,
        limits: {}
    };
    $e = fieldsOf($e, $v);
    def why as string init unkeyed($e.message, $s.key);
    if ($why == "") {
        $why = "an error event";
    }
    def detail as list of string init ["in the stream"];
    if ($e.type != "") {
        $detail[] = "type " + $e.type;
    }
    if ($e.code != "") {
        $detail[] = "code " + $e.code;
    }
    $e.message = "openai: " + $s.what + ": " + cleaned($why, 500) + " (" +
        strings.join($detail, ", ") +
        ")";
    return $e;
}

/**
 * A `tool_calls` delta entry, checked: its index is a call seen or the
 * next new one.
 *
 * @param s {Stream} the stream
 * @param d {json.Value} the entry
 * @return {ToolCallDelta} the piece
 */
func toolDelta(s as Stream, d as json.Value) as ToolCallDelta {
    if (json.typeOf($d, "/index") != "int") {
        fail($s.what + ": a tool call piece has no index");
    }
    def i as int init intAt($d, "/index", $s.what);
    if ($i < 0 or $i > len($s.calls)) {
        fail(io.sprintf("%s: a tool call piece's index %d is out of order", $s.what, $i));
    }
    if ($i >= MAX_STREAM_CALLS) {
        failLimit(io.sprintf("%s: the reply has over %d tool calls", $s.what, MAX_STREAM_CALLS));
    }
    def name as string init stringAt($d, "/function/name");
    def args as string init stringAt($d, "/function/arguments");
    if (json.typeOf($d, "/custom") == "map") {
        $name = stringAt($d, "/custom/name");
        $args = stringAt($d, "/custom/input");
    }
    return ToolCallDelta{
        index: $i,
        id: stringAt($d, "/id"),
        name: $name,
        type: stringAt($d, "/type"),
        arguments: $args
    };
}

/**
 * Add a tool call piece to the stream: a new call, or more of one.
 *
 * @param s {Stream} the stream
 * @param d {ToolCallDelta} the piece
 * @return {Stream} the stream
 */
func callTaken(s as Stream, d as ToolCallDelta) as Stream {
    def st as Stream init $s;
    if ($d.index == len($st.calls)) {
        $st.calls[] = json.map({"id": "", "type": "function"});
        $st.arguments[] = [];
    }
    def call as json.Value init $st.calls[$d.index];
    if ($d.id != "") {
        $call = json.set($call, "/id", $d.id);
    }
    if ($d.type != "") {
        $call = json.set($call, "/type", $d.type);
    }
    if ($d.name != "") {
        $call = json.set($call, "/name", stringAt($call, "/name") + $d.name);
    }
    $st.calls[$d.index] = $call;
    $st.arguments[$d.index] = grown($st.arguments[$d.index], $d.arguments);
    return $st;
}

/**
 * Put a stream's reply together as the `chat.completion` `chat` returns.
 *
 * @param s {Stream} the stream, at `[DONE]`
 * @return {json.Value} the reply as a `chat.completion`
 */
func assembled(s as Stream) as json.Value {
    def msg as json.Value init json.map({"role": "assistant"});
    if (len($s.content) > 0 or len($s.calls) == 0) {
        $msg = json.set($msg, "/content", joined($s.content));
    } else {
        $msg = json.set($msg, "/content", json.decode("null"));
    }
    if (len($s.refusal) > 0) {
        $msg = json.set($msg, "/refusal", joined($s.refusal));
    }
    if (len($s.reasoning) > 0) {
        $msg = json.set($msg, "/reasoning_content", joined($s.reasoning));
    }
    if (len($s.calls) > 0) {
        def calls as list of json.Value init [];
        for (def i in 0..len($s.calls)) {
            def c as json.Value init $s.calls[$i];
            def out as json.Value init json.map({"id": stringAt($c, "/id")});
            def type as string init stringAt($c, "/type");
            $out = json.set($out, "/type", $type);
            def fn as json.Value init json.map({"name": stringAt($c, "/name")});
            def args as string init joined($s.arguments[$i]);
            if ($type == "custom") {
                $out = json.set($out, "/custom", json.set($fn, "/input", $args));
            } else {
                $out = json.set($out, "/function", json.set($fn, "/arguments", $args));
            }
            $calls[] = $out;
        }
        $msg = json.set($msg, "/tool_calls", json.list($calls));
    }
    def choice as json.Value init json.map({"index": 0});
    $choice = json.set($choice, "/message", $msg);
    $choice = json.set($choice, "/finish_reason", $s.finish);
    def reply as json.Value init json.set($s.head, "/object", "chat.completion");
    $reply = json.set($reply, "/choices", json.list([$choice]));
    if (json.typeOf($s.usage) == "map") {
        $reply = json.set($reply, "/usage", $s.usage);
    }
    return $reply;
}

/**
 * End a stream early, or after its end (safe twice). From another task it
 * ends a `next` waiting there with kind "closed".
 *
 * @param s {Stream} the stream
 * @return {null} nothing
 */
export func closeStream(s as Stream) as null {
    sse.close($s.events);
}

/**
 * The whole reply of a stream read to its end, as `chat` would have
 * returned it: a `chat.completion` with one choice, its message (text,
 * refusal, `reasoning_content`, tool calls with their arguments), the
 * finish reason and the usage. The readers (`text`, `toolCalls`, `usage`,
 * `parsed`, ...) and `addReply` take it.
 *
 * @param s {Stream} the stream, after a `done` chunk
 * @return {json.Value} the reply
 * @throws {OpenaiError} when the stream is not done yet
 * @example
 *   def reply as json.Value init openai.streamReply($s);
 *   $req = openai.addReply($req, $reply);
 */
export func streamReply(s as Stream) as json.Value {
    if (not $s.done) {
        fail("streamReply: the stream is not done: read it with next until a chunk is done");
    }
    return $s.reply;
}
