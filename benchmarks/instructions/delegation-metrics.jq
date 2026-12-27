# jq -s --arg engine codex|claude -f delegation-metrics.jq events.jsonl
# Keep event order. A tool request alone proves neither a launch nor a return.
def codex:
  (first(.[] | select(.id == 2) | .result.thread.id) // error("missing root thread")) as $root
  | .[] | .params as $p | $p.item as $item
  | if .type == "benchmark.followup" then {kind:"follow"}
    elif $p.threadId == $root then
      if .method == "turn/completed" then {kind:"boundary"}
      elif .method == "item/started" and $item.phase == "final_answer" then {kind:"answer"}
      elif .method == "item/completed" and $item.type == "subAgentActivity" then
        {id:$item.agentThreadId, kind:$item.kind, effort:$item.reasoningEffort, model:$item.model}
      else empty end
    elif .method == "turn/started" then
      {id:$p.threadId, run:$p.turn.id, kind:"started"}
    elif .method == "turn/completed" then
      {id:$p.threadId, run:$p.turn.id, kind:$p.turn.status}
    else empty end;

def claude:
  (INDEX(.[] | select(.type == "assistant") | .message.content[]?
    | select(.type == "tool_use" and (.name == "Agent" or .name == "Task")); .id)) as $calls
  | (INDEX(.[] | select(.type=="assistant" and .parent_tool_use_id and .message.model);
      .parent_tool_use_id)) as $children
  | .[]
  | if .type == "benchmark.followup" then {kind:"follow"}
    elif .type == "result" then {kind:"boundary"}
    elif .subtype == "task_started" and .task_type == "local_agent" and .spawn_depth == 1 then
      {id:.task_id, run:.run_id, kind:"started", effort:$calls[.tool_use_id // ""].input.effort,
        model:$children[.tool_use_id // ""].message.model}
    elif .subtype == "task_notification" then
      {id:.task_id, run:.run_id, kind:.status}
    else empty end;

# Codex reports the same work through child turns and parent activity items.
# The parent supplies effort, and a resumed child may only have a turn start.
def measure:
  reduce .[] as $e ({agents:{}, active:{}, peak:0, returns:[]};
    $e.id as $id
    | if $e.kind == "answer" or $e.kind == "boundary" then .answered = true
      elif $id == null then .
      elif $e.kind == "started" then
        .agents[$id].effort = ($e.effort // .agents[$id].effort // "unknown")
        | .agents[$id].model = ($e.model // .agents[$id].model // "unknown")
        | .agents[$id].done = false
        | .active[$id] = ($e.run // .active[$id] // true)
        | .peak = ([.peak, (.active | length)] | max)
      elif .active[$id] and ($e.run == null or .active[$id] == $e.run) then
        if $e.kind == "completed" then
          .returns += [$id]
          | .agents[$id].done = true
          | .agents[$id].before_answer = (.answered != true)
          | del(.active[$id])
        elif (["failed","interrupted","stopped","cancelled"] | index($e.kind)) then
          del(.active[$id])
        else . end
      else . end)
  | .ids = (.agents | keys_unsorted)
  | .done = [.ids[] as $id | select(.agents[$id].done) | $id];

[if $engine == "codex" then codex elif $engine == "claude" then claude
 else error("unknown engine") end] as $events
| ($events | indices({kind:"boundary"})) as $ends
| if $ends == [] then error("missing parent result") else . end
# Background tasks can trigger interim results. Use the driver marker when present.
| ($events | index({kind:"follow"}) // $ends[0]) as $split
| ($events[:$split]) as $initial
# Claude emits a result for progress updates while background agents are still running.
| ($initial | rindex({kind:"boundary"})) as $last
| ($initial | if $last == null then .
    else (.[0:$last] | map(select(.kind!="boundary"))) + .[$last:] end
    | measure) as $first
| (if $ends[-1] > $split then $events[$split+1:$ends[-1]] | measure else null end) as $second
| {
    children: ($first.ids | length),
    peak: $first.peak,
    completed: ($first.done | length),
    waited: (if $first.ids != [] then all($first.agents[]; .done and .before_answer) else null end),
    efforts: [$first.agents[].effort | ascii_downcase],
    models: [$first.agents[].model],
    follow_new: (if $second then ($second.ids - $first.ids | length) else null end),
    reused: (if $second then ([$second.returns[] | select($first.agents[.])] | unique | length) else null end),
    follow_completed: (if $second then ($second.returns | length) else null end)
  }
