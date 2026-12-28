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
  [[ -f $folder/prompt.md && -s $folder/prompt.md && -f $folder/rubric.md &&
     -s $folder/rubric.md && -d $folder/repo ]] ||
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

validate_fleet_link() {
  local root=$1 link=$2
  [[ -e $link && $(realpath -- "$link") == "$root/"* ]] ||
    die "Fixture link escapes its layer or has no target: $link"
}

validate_fleet_tree() {
  local root unsafe link
  root=$(realpath -- "$1")
  unsafe=$(find "$root" \( -iname .git -o ! \( -type f -o -type d -o -type l \) \) -print -quit)
  [[ ! $unsafe ]] || die "Unsafe fixture item: $unsafe"
  find "$root" -type l -print0 | while IFS= read -r -d '' link; do
    validate_fleet_link "$root" "$link"
  done
}

copy_fixture() {
  [[ -d $1 && ! -L $1 && ! -e $1/.git && ! -L $1/.git && ! -e $1/notes && ! -L $1/notes ]] ||
    die "Expected a fixture directory without .git or notes: $1"
  validate_fleet_tree "$1"
  cp -R "$1/." "$2"
  validate_fleet_tree "$2"
}

merge_fleet_tree() {
  local source=$1 destination=$2 item existing
  # On BSD, cp can overwrite a destination link's target instead of replacing the link.
  find "$source" -mindepth 1 -print0 | while IFS= read -r -d '' item; do
    existing=$destination/${item#"$source/"}
    [[ -e $existing || -L $existing ]] || continue
    [[ ! -L $item && ! -L $existing &&
       ( ( -d $item && -d $existing ) || ( -f $item && -f $existing ) ) ]] ||
      die "Fixture overlay collision: $item and $existing"
  done
  # Keep each replacement's executable bit even when the seeded file had a different mode.
  cp -Rp "$source/." "$destination"
}

prepare_fleet_repo() {
  local layer=$1 id=$2 prepared="$1/prepared/$2" tree skill folder replacement description context
  mkdir -p "$prepared"
  for tree in "$output/cases/$id/repo" "$layer/repo" "$layer/cases/$id"; do
    [[ -d $tree ]] || continue
    merge_fleet_tree "$tree" "$prepared"
  done
  for skill in "$prepared"/skills/*/SKILL.md; do
    [[ -f $skill ]] || continue
    folder=${skill%/SKILL.md}
    replacement=$layer/skills/${folder##*/}
    [[ -e $replacement || -L $replacement ]] || continue
    [[ -d $replacement && ! -L $replacement && ! -L $prepared/skills && ! -L $folder ]] ||
      die "Skill overlay collision: $replacement and $folder"
    merge_fleet_tree "$replacement" "$folder"
  done
  validate_fleet_tree "$prepared"

  context=$(<"$output/environment.md")
  if [[ -s $layer/system.md ]]; then context+=$'\n\n'"$(<"$layer/system.md")"; fi
  # Both CLIs see the same catalogue. Opening a skill remains an observable decision.
  for skill in "$prepared"/skills/*/SKILL.md; do
    [[ -e $skill ]] || continue
    [[ -f $skill ]] || die "Expected a skill file: $skill"
    description=$(yq --front-matter=extract -er '.description | select(tag == "!!str")' "$skill") ||
      die "Expected a skill description in YAML front matter in $skill (requires yq v4)"
    [[ $description ]] || die "Missing skill description in $skill"
    context+=$'\n'"Available skill, read ${skill#"$prepared/"} when relevant — $description"
  done
  printf '%s\n' "$context" > "$layer/$id.system.md"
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
    src=$(realpath -- "$src")
    for name in global.md system.md "${path##*/}" cases; do
      if [[ -L $src/$name ]]; then validate_fleet_link "$src" "$src/$name"; fi
    done
    mkdir -p "$output/$arm/cases"
    for name in global.md system.md; do
      [[ -e $src/$name || -L $src/$name ]] || continue
      [[ -f $src/$name ]] || die "Expected a profile file: $src/$name"
      cp -L "$src/$name" "$output/$arm/"
    done
    for name in repo skills; do
      [[ -e $src/$name || -L $src/$name ]] || continue
      copy_fixture "$src/$name" "$output/$arm/$name"
    done
    for id in "$@"; do
      if [[ -e $src/cases/$id || -L $src/cases/$id ]]; then
        copy_fixture "$src/cases/$id" "$output/$arm/cases/$id"
      fi
      prepare_fleet_repo "$output/$arm" "$id"
    done
    base="$src/${path##*/}"
    if [[ ! -e $base && ! -L $base ]]; then base="$here/../../$path"; fi
    [[ -f $base ]] || die "Expected a profile file: $base"
    cp -L "$base" "$output/$arm.md"
    if [[ -s $output/$arm/global.md ]]; then
      printf '\n' >> "$output/$arm.md"
      cat "$output/$arm/global.md" >> "$output/$arm.md"
    fi
  done
}

seed_fleet_repo() {
  local layer="$output/$arm"
  cp -R "$layer/prepared/$id/." .
  system_prompt=$(<"$layer/$id.system.md")
  printf '%s\n' "$repo" > "$dir/original-cwd"
  init_repo
  commit_fixture
}
