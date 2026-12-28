failure_report() {
  local failures
  # Publish a count only after the complete index has arrived.
  failures=$(failure_index) || return "$?"
  summarise_failures <<< "$failures"
}
