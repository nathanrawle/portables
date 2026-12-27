# jq -es --arg engine codex|claude -f documents-usage.jq events.jsonl
# Input includes cached tokens. The cached column counts reads only.
def identifier: type == "string" and length > 0;
def tokens: if type == "number" and . >= 0 and floor == . then . else null end;
def complete_sum: if all(.[]; . != null) then add else null end;

def codex_total:
  last.total | {
    input: (.inputTokens | tokens),
    cached: (.cachedInputTokens | tokens),
    output: (.outputTokens | tokens)
  };

def codex:
  ([.[] | select(.id == 2) | .result.thread.id | select(identifier)] | unique) as $roots
  | map(select(.method == "thread/tokenUsage/updated") | .params
      | select(($roots | length) == 1 and (.threadId | identifier)))
  | (map(select(.threadId == $roots[0]) | .tokenUsage)) as $parent
  | {
      parent_peak_input: ([$parent[].last.inputTokens | tokens] | max),
      parent: ($parent | codex_total),
      children: (map(select(.threadId != $roots[0])) | group_by(.threadId)
        | map({id: .[0].threadId} + (map(.tokenUsage) | codex_total)))
    };

def claude_input:
  [.input_tokens, .cache_creation_input_tokens, .cache_read_input_tokens]
  | map(tokens) | complete_sum;

# Multiple content blocks can repeat a message's usage. Without an ID we
# can still observe a request size, but cannot safely total the requests.
def claude_total:
  if all(.[]; .id | identifier) then group_by(.id) | map(last)
  else [] end
  | {
      input: (map(.usage | claude_input) | complete_sum),
      cached: (map(.usage.cache_read_input_tokens | tokens) | complete_sum),
      # Streaming blocks carry provisional output counts until a stop reason arrives.
      output: (if all(.[]; .stop_reason | identifier)
               then map(.usage.output_tokens | tokens) | complete_sum else null end)
    };

def claude:
  map(select(.type == "assistant" and has("parent_tool_use_id")))
  | (map(select(.parent_tool_use_id == null) | .message)) as $parent
  | {
      parent_peak_input: ([$parent[].usage | claude_input] | max),
      parent: ($parent | claude_total),
      children: (map(select(.parent_tool_use_id | identifier)) | group_by(.parent_tool_use_id)
        | map({id: .[0].parent_tool_use_id} + (map(.message) | claude_total)))
    };

if $engine == "codex" then codex elif $engine == "claude" then claude
else error("unknown engine") end
