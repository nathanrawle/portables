failure_report() (
  set +o pipefail
  failure_index | summarise_failures
)
