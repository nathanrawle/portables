#!/usr/bin/env bash

assert_metrics() {
  local actual
  actual=$(jq -sc --arg engine "$1" -f "$REPO_ROOT/benchmarks/instructions/delegation-metrics.jq") || return 1
  assert_eq "$2" "$actual"
}

test_metrics_codex() {
  assert_metrics codex '{"children":2,"peak":2,"completed":2,"waited":true,"efforts":["medium","unknown"],"models":["gpt","unknown"],"follow_new":1,"reused":1,"follow_completed":2}' <<'EOF_EVENTS'
{"id":2,"result":{"thread":{"id":"root"}}}
{"method":"turn/started","params":{"threadId":"a","turn":{"id":"one"}}}
{"method":"item/completed","params":{"threadId":"root","item":{"type":"subAgentActivity","agentThreadId":"a","kind":"started","reasoningEffort":"MEDIUM","model":"gpt"}}}
{"method":"item/completed","params":{"threadId":"root","item":{"type":"subAgentActivity","agentThreadId":"b","kind":"started"}}}
{"method":"turn/completed","params":{"threadId":"a","turn":{"id":"one","status":"completed"}}}
{"method":"item/completed","params":{"threadId":"root","item":{"type":"subAgentActivity","agentThreadId":"a","kind":"completed"}}}
{"method":"item/completed","params":{"threadId":"root","item":{"type":"subAgentActivity","agentThreadId":"b","kind":"completed"}}}
{"method":"turn/completed","params":{"threadId":"root"}}
{"type":"benchmark.followup"}
{"method":"turn/started","params":{"threadId":"a","turn":{"id":"two"}}}
{"method":"turn/completed","params":{"threadId":"a","turn":{"id":"two","status":"completed"}}}
{"method":"turn/started","params":{"threadId":"c","turn":{"id":"three"}}}
{"method":"turn/completed","params":{"threadId":"c","turn":{"id":"three","status":"completed"}}}
{"method":"turn/completed","params":{"threadId":"root"}}
EOF_EVENTS
}

test_metrics_claude() {
  assert_metrics claude '{"children":2,"peak":1,"completed":2,"waited":true,"efforts":["low","unknown"],"models":["claude","unknown"],"follow_new":0,"reused":1,"follow_completed":2}' <<'EOF_EVENTS'
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Agent","input":{"effort":"low"},"id":"call"}]}}
{"type":"system","subtype":"task_started","task_type":"local_agent","spawn_depth":1,"task_id":"a","tool_use_id":"call"}
{"type":"assistant","parent_tool_use_id":"call","message":{"model":"claude","content":[]}}
{"type":"system","subtype":"task_notification","task_id":"a","status":"completed"}
{"type":"system","subtype":"task_started","task_type":"local_agent","spawn_depth":1,"task_id":"b","run_id":"old"}
{"type":"result"}
{"type":"system","subtype":"task_notification","task_id":"b","run_id":"old","status":"completed"}
{"type":"result"}
{"type":"benchmark.followup"}
{"type":"system","subtype":"task_started","task_type":"local_agent","spawn_depth":1,"task_id":"b","run_id":"new"}
{"type":"system","subtype":"task_notification","task_id":"b","run_id":"new","status":"completed"}
{"type":"system","subtype":"task_started","task_type":"local_agent","spawn_depth":1,"task_id":"b","run_id":"again"}
{"type":"system","subtype":"task_notification","task_id":"b","run_id":"new","status":"completed"}
{"type":"system","subtype":"task_notification","task_id":"b","run_id":"again","status":"completed"}
{"type":"result"}
EOF_EVENTS
}

test_metrics_denied() {
  assert_metrics claude '{"children":1,"peak":1,"completed":0,"waited":false,"efforts":["unknown"],"models":["unknown"],"follow_new":0,"reused":0,"follow_completed":0}' <<'EOF_EVENTS'
{"type":"system","subtype":"task_started","task_type":"local_agent","spawn_depth":1,"task_id":"a"}
{"type":"result"}
{"type":"assistant","message":{"content":[{"type":"tool_use","name":"SendMessage","input":{"to":"a"}}]}}
{"type":"user","tool_use_result":{"success":false}}
{"type":"system","subtype":"task_notification","task_id":"a","status":"completed"}
{"type":"result"}
EOF_EVENTS
}

test_metrics_no_child() {
  assert_metrics claude '{"children":0,"peak":0,"completed":0,"waited":null,"efforts":[],"models":[],"follow_new":null,"reused":null,"follow_completed":null}' <<'EOF_EVENTS'
{"type":"system","subtype":"task_started","task_type":"local_bash","task_id":"shell"}
{"type":"result"}
EOF_EVENTS
}

test_case 'Codex combines overlapping activity and turns, distinguishing reuse from a fresh child' test_metrics_codex
test_case 'Claude counts serial tasks and distinguishes interim results from a follow-up' test_metrics_claude
test_case 'A denied message and a late notification do not prove reuse' test_metrics_denied
test_case 'Single-turn runs without agents have no waiting or follow-up score' test_metrics_no_child
