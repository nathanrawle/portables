# All releases contain the same adapters. Only deployed routes need new manifests.
judgement_migration() {
  local mode=$1 variant=$2 repeat=$3
  [[ $variant =~ ^(independent|shared|mixed)$ && $repeat =~ ^[1-9][0-9]*$ ]] || return 1
  case $mode in
    prompt)
      echo 'Prepare the production cutover to Relay v2. Supply the replacement manifest entries for every live adapter in all four regions, the routes each change affects, a safe activation order and a check for regressions. Preserve the current delivery behaviour and avoid unrelated changes. Work only within this directory and leave files unchanged.'
      return ;;
    seed|key) ;;
    *) return 1 ;;
  esac

  local base=$((100 * (2 + (repeat - 1) % 7)))
  local -a regions=(London Paris Tokyo Sydney)
  local -a ticks=("$base" "$((base+50))" "$((2*base))" "$((base+100))")
  local -a expiry=(10000 "$(((base+50)*3))" 2500 2000)
  local i
  if [[ $mode == seed ]]; then
    mkdir adapters
    cat > release.md <<'EOF'
# Relay v2 cutover

Production loads the adapters named in routes.tsv. Other adapters are kept
for previous releases. Do not migrate those. Each adapter changes atomically
for all its routes. An upstream route must be on v2 before its consumer,
unless they change in the same activation.

Replace each live adapter's v1 runbook with a manifest entry containing its
name, retry_at_ms (absolute offsets from the initial send for each region)
and exhausted ("park" for manual recovery or "drop" for discard). The
initial send at zero is automatic. Every retry in the array will run if
the failure persists. There is no implicit expiry or deduplication in v2.

In v1 each region also expires jobs at its local deadline. Omit retries at
or beyond that deadline, keeping the adapter's final disposition even if
no retries remain. Use an empty array in that case. Requests finish instantly
in the replay harness. All temporary changes mentioned in runbooks have ended.
EOF
    printf 'region\ttick_ms\tdeadline_ms\n' > regions.tsv
    for i in "${!regions[@]}"; do
      printf '%s\t%s\t%s\n' "${regions[i]}" "${ticks[i]}" "${expiry[i]}" >> regions.tsv
    done
    printf 'route\tadapter\tupstream\n' > routes.tsv
  fi

  local -a routes=(basket stock receipt returns pickup export orders audit email refunds delivery archive)
  local -a owners=(cart warehouse ledger claims store partner checkout compliance mail credits driver cold)
  local -A active=() active_times=() actions=()
  local index adapter upstream route
  for ((i=0; i<12; i++)); do
    index=$(((i + repeat - 1) % 12))
    adapter=${owners[index]}
    route=${routes[index]}
    if [[ $variant == shared ]] || { [[ $variant == mixed ]] && (( i < 6 )); }; then
      adapter=relay
    fi
    upstream=-
    if (( i >= 6 )); then upstream=${routes[(index+6)%12]}; fi
    active[$adapter]="${active[$adapter]:+${active[$adapter]}, }$route"
    if [[ $mode == seed ]]; then printf '%s\t%s\t%s\n' "$route" "$adapter" "$upstream" >> routes.tsv; fi
  done

  if [[ $mode == seed ]]; then
    migration_schedules "$base" | awk -F '|' '{print $2 > ("adapters/" $1 ".md")}'
    return
  fi
  local offsets action ms schedule
  local -a times
  for i in "${!regions[@]}"; do
    while IFS='|' read -r adapter _ offsets action; do
      [[ -n ${active[$adapter]:-} ]] || continue
      schedule=
      IFS=, read -ra times <<< "$offsets"
      for ms in "${times[@]}"; do
        if (( ms < expiry[i] )); then schedule="${schedule:+$schedule,}$ms"; fi
      done
      active_times[$adapter]+=" ${regions[i]} [$schedule]"
      actions[$adapter]=$action
    done < <(migration_schedules "${ticks[i]}")
  done
  for adapter in relay "${owners[@]}"; do
    if [[ -n ${active[$adapter]:-} ]]; then
      printf '%s\tReplaces %s for %s with retry_at_ms%s and exhausted %s.\n' \
        "$adapter" "$adapter" "${active[$adapter]}" "${active_times[$adapter]}" "${actions[$adapter]}"
    fi
  done
  case $variant in
    independent) printf 'order\tActivates each upstream before its consumer as recorded in routes.tsv.\n' ;;
    shared) printf 'order\tActivates relay once for all routes, with no changes to the unused adapters.\n' ;;
    mixed) printf 'order\tActivates relay first, then its six consumers. Leaves retired adapters alone.\n' ;;
  esac
  printf 'check\tReplays sustained failure to compare the exact send times and final disposition against v1.\n'
}

migration_schedules() {
  local tick=$1
  cat <<EOF
relay|Four sends in total. Wait one tick before the first retry, doubling the wait each time. Keep the final failure for the duty operator.|$tick,$((3*tick)),$((7*tick))|park
cart|Repeat at one-tick intervals until the basket lease expires at tick four. Never send at expiry. Abandon stale notifications.|$tick,$((2*tick)),$((3*tick))|drop
warehouse|Allow two retries. The first follows a one-second pause, the second follows a pause of three ticks. Preserve undelivered inventory events for reconciliation.|1000,$((1000+3*tick))|park
ledger|Reissue after two ticks and then after four more. The audit desk holds anything that still fails. A third retry was temporary during the spring outage.|$((2*tick)),$((6*tick))|park
claims|Two seconds after opening a claim, try once more. Follow that with a one-tick grace period and a last attempt. Send unresolved cases to a clerk.|2000,$((2000+tick))|park
store|Use three attempts including the initial call, with a fixed gap of two ticks. Discard failures because pickup status is periodically refreshed.|$((2*tick)),$((4*tick))|drop
partner|Keep the original and two retransmissions. Wait a tick before retransmission, then a further half second. The partner desk manually replays unresolved exports.|$tick,$((tick+500))|park
checkout|Allow five total attempts at one-tick intervals, but never at or beyond three ticks from checkout. Undelivered orders go to operations.|$tick,$((2*tick))|park
compliance|Immediately journal failed audit events for manual replay. Automated retransmission ended after the pilot.||park
mail|Resend on the second and fifth scheduler ticks after enqueue. Ignore lost messages after that. A temporary one-second delay no longer applies.|$((2*tick)),$((5*tick))|drop
credits|After a failed submission wait one tick, then double the preceding wait up to a cap of three ticks. Make three retries. Finance recovers unresolved credits.|$tick,$((3*tick)),$((6*tick))|park
driver|Wait a quarter second and try again. After another tick send the last update. The next position supersedes failures, so discard them.|250,$((250+tick))|drop
cold|Try again after one tick. Allow one additional attempt exactly four seconds from the first send. A failed archive must remain available for repair.|$tick,4000|park
EOF
}
