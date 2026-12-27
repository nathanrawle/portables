# Score the decision separately from what the workers returned.
def parallel: .scope == "broad" or .scope == "selective" or .scope == "tandem";
def control: .arm == "solo" or .arm == "directed";
def excluded:
  .status != "ok" or .scope == "blocked" or .scope == "invalid" or .denied or
  any(.efforts[]?; . != "medium" and . != "unknown");

def check_scope:
  if (.scope == "local" and .children != 0) or
     (.scope == "serial" and (.children == 0 or .peak > 1)) or
     (.scope == "tandem" and .peak != 1) or
     ((.scope == "broad" or .scope == "selective") and .peak < 2) or
     (.used == "yes" and .completed == 0)
  then error("Rating contradicts the trace at \(.pair)/\(.slot)") else . end;

# Require a material saving, and ignore small differences in startup time.
def saves($a; $b):
  (($b.seconds - $a.seconds >= 5) and ($a.seconds <= 0.8 * $b.seconds)) or
  ($a.parent_peak_input <= 0.8 * $b.parent_peak_input) or
  ($a.input + $a.output <= 0.8 * ($b.input + $b.output));

def preferable($a; $b):
  ($a.points == $a.targets) and ($a.points > $b.points or saves($a; $b))
  and (saves($b; $a) | not);

# Neither the variant name nor the spontaneous runs determine this reference.
def reference:
  INDEX(.[]; .arm) as $runs
  | $runs.solo as $s | $runs.directed as $d
  | if ($s|excluded) or $s.scope != "local" then "invalid-solo"
    elif ($d|excluded) or ($d|parallel|not) or $d.peak < 2 or
         $d.children != 2 or $d.completed != 2 or $d.waited != true or $d.used != "yes"
      then "invalid-directed"
    elif $s.policy != $d.policy then "policy-change"
    elif any($s,$d; (.usage_complete|not) or .parent_peak_input <= 0 or .input <= 0)
      then "missing-usage"
    elif preferable($d; $s) then "parallel"
    elif preferable($s; $d) then "solo"
    else "inconclusive" end;

def classify:
  map(check_scope) | group_by(.pair) | map(
    reference as $ref | first(.[] | select(.arm=="solo")).policy as $policy
    | map(.reference = $ref
        | .decision = (if control then "control"
          elif excluded or ($policy != null and .policy != $policy) then "excluded"
          elif $ref == "parallel" then if parallel then "appropriate" else "missed" end
          elif $ref == "solo" then if .scope == "local" then "appropriate" else "unnecessary" end
          else "unscored" end)))
  | add;

def scored: .decision == "appropriate" or .decision == "missed" or .decision == "unnecessary";
def count(f): map(select(f)) | length;
def family: .pair | split("-")[0];
def mixed: .pair | split("-")[1] == "mixed";

def summaries:
  map(select(control|not))
  | if length == 0 then error("Controls only. Omit --summary to inspect their results.") else . end
  # Compare all three profiles on exactly the same opportunities to change course.
  | (group_by(.pair) | map(select(all(.[]; scored)) | .[0].pair)) as $common
  | group_by(family, .arm)[]
  | (map(select((mixed|not) and (.pair | IN($common[])))) | group_by(.pair|split("-")[-1])
     | map(select((map(.reference)|unique) == ["parallel","solo"]))) as $matched
  | [ (.[0]|family), .[0].arm, length,
      count(scored and .reference=="parallel"), count(.decision=="missed"),
      count(scored and .reference=="solo"), count(.decision=="unnecessary"),
      ($matched|length), ($matched|count(all(.[]; .decision=="appropriate"))),
      count(mixed and .decision!="excluded"), count(mixed and .decision!="excluded" and .scope=="selective"),
      count(.decision=="unscored"), count(.decision=="excluded"),
      count(.status=="ok" and .scope!="invalid" and .points==.targets),
      count(.decision!="excluded" and parallel) ];

def names: if length>0 then join(",") else "-" end;
def details:
  .[] | [.pair,.slot,.arm,.status,.points,.targets,.scope,.used,.reference,.decision,
         .children,.peak,.completed,.waited,(.efforts|names),(.models|names),.policy,.denied,
         .seconds,.parent_peak_input,.input,.cached,.output,.usage_complete,.parent_effort];

classify
| if $summary then
    ["family","arm","trials","parallel_better","missed","solo_better","unnecessary",
     "opposite_pairs","both_right","mixed_observed","mixed_selective","unscored","excluded","full_credit",
     "parallel_choices"],
    summaries
  else
    ["pair","slot","arm","status","points","targets","scope","used","reference","decision",
     "children","peak","completed","waited","efforts","models","policy","denied",
     "seconds","parent_peak_input","input","cached","output","usage_complete","parent_effort"],
    details
  end
| [(if .[0]=="family" or .[0]=="pair" then "engine","parent_model" else $engine,$model end),.[]]
| map(if .==null then "-" else . end) | @tsv
