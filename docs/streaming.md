<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Streaming

`openStream(c, request)` sends a Chat Completions request with `stream` on
and returns as soon as the server has answered with an event stream.
`next` then returns the reply piece by piece as the model writes it, and
`streamReply` puts the whole reply together once the stream is done, in
the same shape `chat` returns.

```jennifer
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
$req = openai.addReply($req, $reply);
```

A `Stream` is threaded forward like `sse.Stream`: assign `$ch.stream` back
after every `next`. Copies share one connection.

## What a chunk carries

Each `Chunk` is one event of the stream that carried something; the
opening event with only the role is skipped.

| Field | Set when |
|---|---|
| `text` | answer text arrived |
| `reasoning` | reasoning text arrived (`reasoning_content`, or `reasoning` on some local servers) |
| `refusal` | refusal text arrived |
| `toolCalls` | pieces of tool calls arrived: a call's first piece has its `id`, `name` and `type`, later ones add to its `arguments` |
| `finishReason` | the model stopped: `stop`, `length`, `tool_calls`, `content_filter` |
| `usage`, `hasUsage` | the last event before the end carries the tokens used |
| `done` | `[DONE]` arrived; the connection is closed |

`openStream` sets `stream_options.include_usage`, so the usage arrives,
unless the request has `stream_options` of its own. A request may not ask
for several choices (`n` other than 1): a stream carries one.

## Tools

Streamed tool calls arrive in pieces; `streamReply` joins them into the
`tool_calls` of the message, so `toolCalls(reply)` parses their arguments
as for `chat`, and `addReply` puts the turn back into the conversation.
A tool loop over a stream is a loop of your own ([Tools](tools.md), "A loop
of your own"), with `openStream` and `streamReply` in place of `chat`.

## Settings, errors and limits

The client's settings apply as for `chat`: base URL, Azure, key, headers,
TLS, and plain http only to this machine unless allowed. Two differ:

- **The timeout** is the longest wait for the next byte, not a deadline for
  the whole reply: a reply may take as long as the model keeps writing.
- **`maxBytes`** caps the whole stream. One event over 16 MiB is refused
  too (the `sse` module's cap). Both throw kind `"limit"`.

A stream is never retried. A refused request throws `OpenaiError` with the
status, type, code and the wait the server asked for, as `chat` does,
after one attempt: retry a 429 or 5xx yourself after `retryAfterMs` if you
want to. A failure the server reports after the stream began (an `error`
event) is an `OpenaiError` with status 200. A stream that ends before
`[DONE]` is kind `"closed"`; `"net"`, `"timeout"` and `"cancelled"` pass
on unchanged. After any error the connection is closed.

`closeStream` ends a stream early; from another task it ends a `next`
waiting there with kind `"closed"`.
