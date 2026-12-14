<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# @deckyard/openai

A client for the OpenAI™-compatible API, written in Jennifer over plain
HTTPS: Chat Completions with tools and structured output, a tool loop that
runs the model's tool calls through a function of yours, embeddings and
model listing, and `call` for every other endpoint. The base URL is
settable, so one client covers OpenAI, Azure™ OpenAI and the servers that
speak the same API: Ollama™, vLLM™, the llama.cpp™ server, LM Studio™,
OpenRouter™, Groq™, Mistral™, Together™, Google™'s OpenAI-compatible Gemini™
endpoint.

- [Chat](chat.md): requests, messages, replies, structured output,
  reasoning models.
- [Tools](tools.md): tool definitions, the tool loop, passing context to a
  handler, a loop of your own.
- [Streaming](streaming.md): replies piece by piece as the model writes
  them, put together into a whole reply at the end.
- [Embeddings](embeddings.md): vectors of texts, base64, large batches.
- [Servers](servers.md): base URLs, the quirks of each server, Azure, `call`.
- [Cheatsheet](cheatsheet.md): every export.

The deck is a thin client: requests and replies are `json.Value` documents
in the API's own field names, so every field the API has is reachable, also
ones newer than the deck. Helpers build the common parts of a request
(`newRequest`, `withSystem`, `addUserText`, `tool`, `addTool`, `setSchema`) and read the common
parts of a reply (`text`, `toolCalls`, `refusal`, `usage`, `parsed`).

## Conventions

Snippets assume this import:

```jennifer
import "@deckyard/openai/" as openai;
```

## A first request

```jennifer
def req as json.Value init openai.newRequest("gpt-5.4-mini");
$req = openai.withSystem($req, "Answer in one sentence.");
$req = openai.addUserText($req, "What is the capital of France?");
def reply as json.Value init openai.chat($c, $req);
io.printf("%s\n", openai.text($reply));
```

## Guides

| Page | What it covers |
|---|---|
| [Setting up a client](client.md) | OpenAI, Azure and compatible servers, keys, retries and timeouts |
| [Chat](chat.md) | chat completions, structured output |
| [Tools](tools.md) | tool definitions and the tool loop |
| [Streaming](streaming.md) | replies as they are generated |
| [Embeddings](embeddings.md) | embedding vectors |
| [Servers](servers.md) | Ollama, vLLM, OpenRouter and other compatible servers |
| [Errors](errors.md) | `OpenAIError` and the error kinds |
| [Not in this version](scope.md) | what the deck does not cover yet |

## Trademarks

OpenAI™ is a trademark of OpenAI Foundation. Azure™ and Microsoft Entra™ are
trademarks of Microsoft Corporation. Gemini™ is a trademark of Google LLC.
Groq™ is a trademark of Groq, Inc. Ollama™ is a trademark of Ollama Inc.
OpenRouter™ is a trademark of OpenRouter, Inc. LM Studio™ is a trademark of
Element Labs Inc. Other product and company names may be trademarks of their
respective owners. They are used only to identify the products this deck
works with. This deck is an independent project, not affiliated with,
sponsored or endorsed by OpenAI Foundation or any other provider named here.
