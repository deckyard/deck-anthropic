# Not in this version

- **The Files API** (`/v1/files`) upload: `uploadFile` (over
  `http.sendParts`) and a `fileBlock` for `{"type": "file", "file_id"}`
  sources are not written yet.
  Reading and deleting files works through `call` today.
- **Managed Agents** (`/v1/agents`, sessions and environments) is a separate
  surface with its own beta and an event stream; it would be a deck of its
  own on top of this client. Its plain REST calls work through `call` with
  `withBetas`.

Server tools (web search, code execution) need nothing new: add them with
`addTool` and read their blocks from the reply.
