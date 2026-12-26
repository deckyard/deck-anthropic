# Models

`DEFAULT_MODEL` is `claude-opus-5-5`, the model Anthropic's docs default to.
Use model ids exactly as listed, never with a date suffix. `models(c)` lists
the models the key may use, `model(c, id)` reads one: its context window
(`max_input_tokens`), output cap (`max_tokens`) and `capabilities`, which say
whether it takes adaptive thinking, which effort levels, structured outputs,
images and PDFs.

```jennifer
for (def m in anthropic.models($c)) {
    io.printf("%s  %s\n", json.asString($m, "/id"), json.asString($m, "/display_name"));
}
def opus as json.Value init anthropic.model($c, "claude-opus-5-5");
if (json.asBool($opus, "/capabilities/effort/xhigh/supported")) {
    $req = anthropic.withEffort($req, "xhigh");
}
```

Current models differ from what older code assumes:

- thinking is adaptive (`withThinking`); a thinking budget (`budget_tokens`)
  is a 400, and Claude Opus 5.5 cannot turn thinking off: lower the effort
  instead;
- a request that ends with an assistant turn (prefill) is a 400;
- a forced tool (`tool_choice` `any` or `tool`) is a 400 on Claude Opus 5.5,
  Sonnet 5.5 and Fable 5.1 and 5.2: use `auto` with a strict tool
  (`withStrict`), or structured output (`withFormat`).
