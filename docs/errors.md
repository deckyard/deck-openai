<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Errors

Every failure of this deck that is not one of the generic kinds below
throws `openai.OpenaiError`, kind `"openai"`:

| Field | Holds |
|---|---|
| `message` | `openai: <request>: <the server's message> (HTTP 404, type ..., code ...)` |
| `status` | the HTTP status; 0 when no server answered (unreachable, refused before sending) |
| `type` | the error's `type`, such as `invalid_request_error`, `insufficient_quota` |
| `code` | the error's `code`, such as `model_not_found`, `rate_limit_exceeded`; a numeric code (llama.cpp, vLLM) as its digits |
| `param` | the request field the error is about, such as `max_tokens` |
| `requestId` | the `x-request-id` header (Azure: `apim-request-id`), for the provider's support |
| `retryAfterMs` | how long the server asked to wait (`retry-after-ms`, else `retry-after` in seconds or as an HTTP date), in ms; 0 when it named no wait |
| `limits` | the server's rate-limit headers, names lower-cased: `x-ratelimit-limit-requests`, `x-ratelimit-remaining-tokens`, `x-ratelimit-reset-requests`, ..., `retry-after`, `retry-after-ms` |

The generic kinds pass through: `"limit"` for a reply over the cap (or a
reply or tool arguments past `json.decode`'s nesting or node cap),
`"timeout"` for a deadline that passed, `"closed"` for a server that
closed the connection mid-reply, `"cancelled"` for a cancelled task, and
`"net"` for a network failure: the `net.NetError` as `http` threw it, with
its `reason` (`refused`, `reset`, `dns`, `tls`, `closed`, ...) and `sent` /
`replied`. Match `kind` and the fields, never the message:

```jennifer
try {
    $reply = openai.chat($c, $req);
} catch (e) {
    if ($e.kind == "openai" and $e.status == 404) {
        io.printf("no such model\n");
    } elseif ($e.kind == "timeout") {
        io.printf("no answer in time\n");
    } else {
        throw $e;
    }
}
```

A helper that takes a caught error declares it as `openai.OpenaiError`:
a parameter typed `Error` does not accept the struct.

No message carries the API key: the key is never in a URL, a server's
text that echoes the client's own key (in any form: Azure, Groq or Mistral
keys are not `sk-...`) has it replaced by `***`, and any other `sk-...`
key (OpenAI's own masked one included) by `sk-***`. Do not print a
`Client`, which holds the key.

**Retries.** A 408, 409, 429 or 5xx is retried, by default twice, and so
is a network failure before the whole request was sent (a `NetError` with
`sent` false: a refused connection, a failed lookup or TLS handshake, a
reset while sending). The wait is the server's
`retry-after-ms`, else its `retry-after` in seconds or as an HTTP date,
else 0.5 s doubled per retry up to 8 s. Not retried: a server asking to
wait over a minute (the error carries the wait in `retryAfterMs`), a
response with `x-should-retry: false`, a 429 whose type or code is
`insufficient_quota` (out of credit; waiting does not help), any network
failure after the request was sent (`sent` true: a reset, or a server that
closed before any byte of its reply, reason `closed`), a reply cut off
mid-way (kind `"closed"`), since the request may have been carried out and
a `POST` sent twice could be billed twice, a reply that is not HTTP, and a
deadline that passed. Every method is retried on a status, a `POST` too:
the server answered that it did not carry the request out, though a 5xx
after a long generation may still be billed.
