#!/usr/bin/env bash

assert_document_usage() {
  local actual
  actual=$(jq -esc --arg engine "$1" -f "$REPO_ROOT/benchmarks/instructions/documents-usage.jq") || return 1
  assert_eq "$2" "$actual"
}

test_document_codex() {
  assert_document_usage codex '{"parent_peak_input":80,"parent":{"input":130,"cached":40,"output":9},"children":[{"id":"a","input":500,"cached":0,"output":4}]}' <<'EOF_EVENTS'
{"id":2,"result":{"thread":{"id":"root"}}}
{"method":"thread/tokenUsage/updated","params":{"threadId":"root","tokenUsage":{"last":{"inputTokens":80},"total":{"inputTokens":80,"cachedInputTokens":20,"outputTokens":2}}}}
{"method":"thread/tokenUsage/updated","params":{"threadId":"a","tokenUsage":{"last":{"inputTokens":500},"total":{"inputTokens":500,"cachedInputTokens":0,"outputTokens":4}}}}
{"method":"thread/tokenUsage/updated","params":{"threadId":"root","tokenUsage":{"last":{"inputTokens":50},"total":{"inputTokens":130,"cachedInputTokens":40,"outputTokens":9}}}}
EOF_EVENTS
}

test_document_claude() {
  assert_document_usage claude '{"parent_peak_input":60,"parent":{"input":70,"cached":44,"output":7},"children":[{"id":"call","input":900,"cached":0,"output":1}]}' <<'EOF_EVENTS'
{"type":"assistant","parent_tool_use_id":null,"message":{"id":"one","usage":{"input_tokens":2,"cache_creation_input_tokens":18,"cache_read_input_tokens":40,"output_tokens":1}}}
{"type":"assistant","parent_tool_use_id":null,"message":{"id":"one","stop_reason":"tool_use","usage":{"input_tokens":2,"cache_creation_input_tokens":18,"cache_read_input_tokens":40,"output_tokens":5}}}
{"type":"assistant","parent_tool_use_id":"call","message":{"id":"child","stop_reason":"end_turn","usage":{"input_tokens":900,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":1}}}
{"type":"assistant","parent_tool_use_id":null,"message":{"id":"two","stop_reason":"end_turn","usage":{"input_tokens":6,"cache_creation_input_tokens":0,"cache_read_input_tokens":4,"output_tokens":2}}}
{"type":"result","usage":{"input_tokens":999,"cache_creation_input_tokens":10,"cache_read_input_tokens":100,"output_tokens":15}}
EOF_EVENTS
}

test_document_streaming() {
  assert_document_usage claude '{"parent_peak_input":75,"parent":{"input":95,"cached":60,"output":null},"children":[]}' <<'EOF_EVENTS'
{"type":"assistant","parent_tool_use_id":null,"message":{"id":"one","stop_reason":"tool_use","usage":{"input_tokens":20,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":12}}}
{"type":"assistant","parent_tool_use_id":null,"message":{"id":"two","stop_reason":null,"usage":{"input_tokens":5,"cache_creation_input_tokens":10,"cache_read_input_tokens":60,"output_tokens":3}}}
{"type":"result","usage":{"input_tokens":25,"cache_creation_input_tokens":10,"cache_read_input_tokens":60,"output_tokens":374}}
EOF_EVENTS
}

test_document_unknown() {
  assert_document_usage codex '{"parent_peak_input":null,"parent":{"input":10,"cached":null,"output":0},"children":[]}' <<'EOF_EVENTS' || return 1
{"id":2,"result":{"thread":{"id":"main"}}}
{"method":"thread/tokenUsage/updated","params":{"threadId":"main","tokenUsage":{"total":{"inputTokens":10,"outputTokens":0}}}}
EOF_EVENTS
  assert_document_usage claude '{"parent_peak_input":null,"parent":{"input":null,"cached":0,"output":2},"children":[]}' <<'EOF_EVENTS' || return 1
{"type":"assistant","parent_tool_use_id":null,"message":{"id":"one","stop_reason":"end_turn","usage":{"input_tokens":5,"cache_read_input_tokens":0,"output_tokens":2}}}
{"type":"result","usage":{"input_tokens":99,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":2}}
EOF_EVENTS
  assert_document_usage claude '{"parent_peak_input":0,"parent":{"input":null,"cached":null,"output":null},"children":[]}' <<'EOF_EVENTS'
{"type":"assistant","parent_tool_use_id":null,"message":{"usage":{"input_tokens":0,"cache_read_input_tokens":0,"cache_creation_input_tokens":0,"output_tokens":0}}}
EOF_EVENTS
}

test_case 'Codex uses the largest parent request and final totals per thread' test_document_codex
test_case 'Claude deduplicates message usage and excludes children and session results from parent totals' test_document_claude
test_case 'Claude partial output counts cannot establish an agent total' test_document_streaming
test_case 'Missing request sizes, cache counts and message IDs remain distinct from zero' test_document_unknown
