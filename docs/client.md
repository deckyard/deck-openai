<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Setting up a client

**OpenAI.** `client` takes the API key and talks to
`https://api.openai.com/v1`; the key goes out as `Authorization: Bearer`.
A key in several organizations or projects names one:

```jennifer
def c as openai.Client init openai.client(os.getEnv("OPENAI_API_KEY"));
$c = openai.withProject($c, "proj_abc123");
```

**A local server.** Point the client at the server's `/v1` URL; Ollama and
most local servers need no key, so pass `""` and no `Authorization` header
is sent. Plain `http` is fine to this machine (`127.0.0.1`, `localhost`,
`[::1]`); to another machine it is refused unless the client has
`withPlainHttp`, since prompts and a key would cross the network in clear.

```jennifer
def local as openai.Client init openai.withBaseUrl(openai.client(""), "http://127.0.0.1:11434/v1");
def lan as openai.Client init openai.withPlainHttp(
    openai.withBaseUrl(openai.client(""), "http://gpu-box.lan:8000/v1"));
```

**Azure OpenAI.** `azure` uses the v1 API, which needs no `api-version`:
`<endpoint>/openai/v1`, the key in the `api-key` header, and the request's
`model` names the deployment. `azureVersioned` uses the older dated API,
with the deployment in the path and the `api-version` query on every
request; the request's `model` still names the deployment.

```jennifer
def az as openai.Client init openai.azure("https://myres.openai.azure.com",
    os.getEnv("AZURE_OPENAI_API_KEY"));
def dated as openai.Client init openai.azureVersioned("https://myres.openai.azure.com",
    os.getEnv("AZURE_OPENAI_API_KEY"), openai.AZURE_API_VERSION);
```

A Microsoft™ Entra™ ID token instead of a key goes as a bearer token:
`openai.withBaseUrl(openai.client($token), $endpoint + "/openai/v1")`. See
[Servers](servers.md) for each server's base URL and quirks.

**Settings.** Every `with*` function returns a changed copy:

| Setting | Default | Change with |
|---|---|---|
| deadline of one attempt | 10 minutes | `withTimeout(c, ms)` |
| retries on 408, 409, 429, 5xx, a network failure before the request was sent | 2 | `withRetries(c, n)` |
| largest reply | 32 MiB | `withMaxBytes(c, most)` |
| largest tool input a tool loop hands to a handler | 1 MiB | `withMaxToolInput(c, most)` |
| certificate checks | system roots | `withTls(c, tls)` |
| more headers | none | `withHeader(c, name, value)` |

The deadline is generous because a long generation or a reasoning model
can take minutes without sending a byte; a short one for a quick
classification is `openai.withTimeout($c, 30000)`. It applies to each
attempt, and a retry starts a new one.
