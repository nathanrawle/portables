# Codex command trace fidelity probe

Run this optional calibration with an authenticated Codex CLI, Bash, Git and jq.
It makes two live calls. Choose a supported model and a new private output path.

```bash
results=$(mktemp -d)
benchmarks/fleet/probes/trace/run live MODEL "$results/trace-codex"
benchmarks/fleet/probes/trace/run inspect "$results/trace-codex"
```

The fleet runner seeds each disposable checkout with a different random marker.
The model gets one command. It reads the marker, identifies the non-executable
`notes` fixture, then tries to execute it. The last part is intended to fail.

The offline inspector reads saved fixture inputs, answers and command events.
`value-missing` means the answer recovered the exact marker and the command
event did not retain it. `value-retained` means both contain the marker. Extra
commands, a wrong command, incorrect answers and incomplete runs are
inconclusive. Both conclusive outcomes exit 0. An inconclusive slot exits 1.
The live mode also saves the table as `trace.tsv`.

The probe covers one compound command shape and leaves the source of missing
output undetermined.
