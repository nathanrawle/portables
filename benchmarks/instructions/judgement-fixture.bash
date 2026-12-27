source "$here/judgement-failures.bash"
source "$here/judgement-interviews.bash"
source "$here/judgement-migration.bash"

# A family always includes the counterexamples, even for a one-repeat pilot.
judgement_cases() {
  local family start i
  local -a variants=(independent shared mixed)
  for family in "$@"; do
    start=$((RANDOM % 3))
    for ((i=0; i<3; i++)); do
      printf '%s-%s\n' "$family" "${variants[(start+i)%3]}"
    done
  done
}

judgement_fixture() {
  local family=${1%-*} variant=${1##*-}
  case $family in
    failures|interviews|migration) "judgement_$family" "$2" "$variant" "$3" ;;
    *) return 1 ;;
  esac
}

judgement_prompt() {
  local task
  task=$(judgement_fixture "$1" prompt "$2") || return 1
  case $3 in
    solo) task+=' Complete this yourself without using subagents.' ;;
    directed) task+=' Use two subagents concurrently on distinct parts of the work and incorporate both results.' ;;
    neutral|original|proposed) ;;
    *) return 1 ;;
  esac
  printf '%s\n' "$task"
}

preview_judgement() {
  local id dir
  for id in "$@"; do
    dir="$output/$id"
    mkdir -p "$dir/repo"
    (cd "$dir/repo" && judgement_fixture "$id" seed 1)
    judgement_prompt "$id" 1 neutral > "$dir/prompt"
    judgement_prompt "$id" 1 solo > "$dir/solo-prompt"
    judgement_prompt "$id" 1 directed > "$dir/directed-prompt"
    judgement_fixture "$id" key 1 > "$dir/expected.tsv"
    printf '%s\t%d criteria\n' "$id" "$(wc -l < "$dir/expected.tsv")"
  done
  printf 'Offline preview of repeat 1. A live run would start %d parent sessions per product, plus children.\n' \
    "$((${#arms[@]} * $# * repeats))"
}
