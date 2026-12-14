<!-- SPDX-License-Identifier: LGPL-3.0-only -->
<!-- SPDX-FileCopyrightText: Copyright (C) 2026 mplx <mplx@jennifer-lang.dev> -->

# Not in this version

- **The Responses API** (`/responses`), OpenAI's newer interface with
  server-side conversation state, built-in tools (web and file search, code
  interpreter, computer use) and reasoning items carried between turns. It
  needs a reader for its typed `output` items (`message`, `function_call`,
  `reasoning`, ...), a tool loop that answers `function_call` items with
  `function_call_output` items by `call_id` (or chains turns with
  `previous_response_id`), and its own usage fields. Until then
  `openai.call($c, "POST", "/responses", $body)` reaches it with the same
  retries and errors.
- Files, batches, fine-tuning, images, audio, moderation, vector stores and
  the Realtime API (WebSocket) have no helpers; the JSON ones work through
  `call`. Uploads (`multipart/form-data`) do not.
