# Each result's usage covers the parent. The last modelUsage includes all workers.
def claude_session:
  [ .[] | select(.type=="result") ] as $results
  | $results[-1].modelUsage as $models
  | if ($models | type=="object" and length>0) then
      [$models[] | [.inputTokens, .cacheCreationInputTokens, .cacheReadInputTokens, .outputTokens]]
    elif any(.[]; .subtype=="task_started" and .task_type=="local_agent") then []
    else
      [$results[].usage | [.input_tokens, .cache_creation_input_tokens, .cache_read_input_tokens, .output_tokens]]
    end
  | if length>0 and all(.[][]; type=="number" and .>=0 and floor==.) then
      transpose | map(add) | {input:(.[0]+.[1]+.[2]), cached:.[2], output:.[3]}
    else null end;
