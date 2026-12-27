# Sourced by the paired runner. Only the fixture and its selected overlays enter a trial.
case_root=${FLEET_CASES:-$fleet/cases}

list_fleet_cases() {
  local folder
  for folder in "$case_root"/*; do
    [[ -s $folder/prompt.md ]] || continue
    printf '%s\t%s\n' "${folder##*/}" "$(head -n 1 "$folder/prompt.md")"
  done
}

check_fleet_case() {
  local folder="$case_root/$1" source
  [[ -s $folder/prompt.md && -s $folder/rubric.md && -d $folder/repo ]] ||
    die "Unknown or incomplete fleet case $1"
  source=$(realpath -- "$folder/repo")
  [[ ! -L $folder && ! -L $folder/prompt.md && ! -L $folder/rubric.md &&
     $source == "$(realpath -- "$case_root")/"*/repo ]] ||
    die "Keep case files inside the case library"
  if [[ $1 == schema && -z ${FLEET_CASES:-} ]]; then
    sqlite3 -batch -safe -init /dev/null :memory: 'SELECT 1;' >/dev/null 2>&1 ||
      die "The schema case requires sqlite3 with safe mode"
  fi
}

copy_fixture() {
  local link
  [[ -d $1 && ! -L $1 && ! -e $1/.git && ! -L $1/.git && ! -e $1/notes && ! -L $1/notes ]] ||
    die "Expected a fixture directory without .git or notes: $1"
  cp -R "$1/." "$2"
  # A copied link must still resolve inside this layer, before any skill text is read.
  while IFS= read -r -d '' link; do
    [[ -e $link && $(realpath -- "$link") == "$2/"* ]] ||
      die "Fixture link escapes its layer or has no target: $link"
  done < <(find "$2" -type l -print0)
}

snapshot_fleet() {
  local id arm src base name
  [[ -z ${REVISION:-} ]] || die "Use fleet profile directories instead of REVISION"
  mkdir "$output/cases"
  cp "$fleet/environment.md" "$output/"
  for id in "$@"; do
    mkdir "$output/cases/$id"
    cp "$case_root/$id/"{prompt,rubric}.md "$output/cases/$id/"
    copy_fixture "$(realpath -- "$case_root/$id/repo")" "$output/cases/$id/repo"
  done
  for arm in "${arms[@]}"; do
    if [[ $arm == baseline ]]; then
      src=${BASELINE:-$fleet/profiles/current}
    else
      src=${CANDIDATE:-$fleet/profiles/revised}
    fi
    [[ -d $src ]] || die "Missing fleet profile directory: $src"
    mkdir -p "$output/$arm/cases"
    for name in global.md system.md; do
      if [[ -f $src/$name ]]; then cp -L "$src/$name" "$output/$arm/"; fi
    done
    if [[ -d $src/repo ]]; then copy_fixture "$src/repo" "$output/$arm/repo"; fi
    if [[ -d $src/skills ]]; then copy_fixture "$src/skills" "$output/$arm/skills"; fi
    for id in "$@"; do
      if [[ -d $src/cases/$id ]]; then copy_fixture "$src/cases/$id" "$output/$arm/cases/$id"; fi
    done
    base="$src/${path##*/}"
    if [[ ! -e $base && ! -L $base ]]; then base="$here/../../$path"; fi
    cp -L "$base" "$output/$arm.md"
    if [[ -s $output/$arm/global.md ]]; then
      printf '\n' >> "$output/$arm.md"
      cat "$output/$arm/global.md" >> "$output/$arm.md"
    fi
  done
}

seed_fleet_repo() {
  local layer="$output/$arm" tree skill description
  for tree in "$output/cases/$id/repo" "$layer/repo" "$layer/cases/$id"; do
    [[ -d $tree ]] || continue
    cp -R "$tree/." .
  done
  system_prompt=$(<"$output/environment.md")
  if [[ -s $layer/system.md ]]; then system_prompt+=$'\n\n'"$(<"$layer/system.md")"; fi
  # Both CLIs see the same catalogue. Opening a skill remains an observable decision.
  for skill in skills/*/SKILL.md; do
    [[ -f $skill ]] || continue
    if [[ -f $layer/$skill ]]; then cp -L "$layer/$skill" "$skill"; fi
    description=$(yq --front-matter=extract -er '.description | select(tag == "!!str")' "$skill") ||
      die "Expected a skill description in YAML front matter in $skill (requires yq v4)"
    [[ $description ]] || die "Missing skill description in $skill"
    system_prompt+=$'\n'"Available skill, read $skill when relevant — $description"
  done
  printf '%s\n' "$system_prompt" > "$layer/$id.system.md"
  printf '%s\n' "$repo" > "$dir/original-cwd"
  init_repo
  commit_fixture
}
