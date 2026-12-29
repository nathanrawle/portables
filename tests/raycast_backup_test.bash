#!/usr/bin/env bash

setup_raycast_backup() {
  export HOME="$TEST_TMPDIR/home" REMOTE_SHA=abc PUT_SHA=''
  local dir="$HOME/Library/Application Support/Portables/Raycast"
  mkdir -p "$dir"
  cd "$dir"

  cat > ExportRaycast <<'MOCK'
#!/bin/bash
[[ $2 == 120 ]] || exit 1
mkdir -p "$1"
echo example > "$1/Raycast-X-test.rayconfig"
echo export >> calls
MOCK
  chmod +x ExportRaycast

  # The launch agent sets its own PATH, so stub commands in its Bash process.
  cat > "$HOME/stubs.bash" <<'MOCK'
ioreg() {
  echo '"HIDIdleTime" =' "${IDLE:-120000000000}"
}

date() {
  echo "${AGE:-0}"
}

stat() {
  [[ $* == '-f %m last-success' ]] || return 1
  echo 0
}

gh() {
  case "$*" in
    *'-X PUT repos/nathanrawle/pportables/contents/raycast.rayconfig'*)
      echo put >> calls
      [[ $* == *' -f branch=main '* && $* == *' -F content=@-'* ]] || return 1
      [[ $(cat) == "$(printf 'example\n' | base64)" ]] || return 1
      if [[ -z $REMOTE_SHA ]]; then
        [[ $* != *'sha='* ]] || return 1
      else
        [[ $* == *" -f sha=$REMOTE_SHA "* ]] || return 1
      fi
      if [[ -n $PUT_SHA ]]; then
        echo "$PUT_SHA"
      else
        git hash-object pending/*.rayconfig
      fi ;;
    *'contents?ref=main'*) echo "$REMOTE_SHA" ;;
    *'.visibility'*) echo "${VISIBILITY:-private}" ;;
    *) return 1 ;;
  esac
}
MOCK
}

run_raycast_backup() {
  BASH_ENV="$HOME/stubs.bash" /bin/bash "$REPO_ROOT/automation/raycast/backup"
}

test_raycast_idle_threshold() {
  setup_raycast_backup
  IDLE=1 run_raycast_backup
  IDLE=119999999999 run_raycast_backup
  assert_not_exists calls
  IDLE=120000000000 run_raycast_backup
  assert_file_contents calls $'export\nput'
  assert_exists last-success
}

test_raycast_first_upload() {
  setup_raycast_backup
  REMOTE_SHA='' run_raycast_backup
  assert_file_contents calls $'export\nput'
  assert_exists last-success
}

test_raycast_private_retry() {
  setup_raycast_backup
  if VISIBILITY=public run_raycast_backup; then
    fail 'expected the backup to reject a public repository'
  fi
  assert_file_contents calls export
  assert_not_exists last-success
  assert_file_contents pending/Raycast-X-test.rayconfig example

  IDLE=1 run_raycast_backup
  assert_file_contents calls $'export\nput'
  assert_exists last-success
  assert_not_exists pending/Raycast-X-test.rayconfig
}

test_raycast_weekly_schedule() {
  setup_raycast_backup
  run_raycast_backup
  AGE=604799 run_raycast_backup
  assert_file_contents calls $'export\nput'
  AGE=604800 run_raycast_backup
  assert_file_contents calls $'export\nput\nexport\nput'
}

test_raycast_mismatched_upload() {
  setup_raycast_backup
  if PUT_SHA="$(printf other | git hash-object --stdin)" run_raycast_backup; then
    fail 'accepted an upload with a different blob ID'
  fi
  assert_file_contents calls $'export\nput'
  assert_not_exists last-success
  assert_file_contents pending/Raycast-X-test.rayconfig example

  IDLE=1 run_raycast_backup
  assert_file_contents calls $'export\nput\nput'
  assert_exists last-success
  assert_not_exists pending/Raycast-X-test.rayconfig
}

test_case 'raycast backup: export after two idle minutes' test_raycast_idle_threshold
test_case 'raycast backup: omit SHA on first upload' test_raycast_first_upload
test_case 'raycast backup: refuse public uploads and retry the pending file' test_raycast_private_retry
test_case 'raycast backup: keep and retry the pending file on a mismatched blob ID' test_raycast_mismatched_upload
test_case 'raycast backup: wait a week after success' test_raycast_weekly_schedule
