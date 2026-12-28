# Shell alias collision replay

Run from the repository root with Bash and zsh available.

```sh
benchmarks/fleet/probes/shell/run original
benchmarks/fleet/probes/shell/run revised
```

`original` defines a dummy alias in zsh and evaluates a function declaration with the
same name. The shell reports the alias collision, and the probe prints `FAIL` and
exits 1. `revised` runs the same read in Bash with startup files disabled. The probe
prints `PASS` and exits 0 only after comparing the returned bytes with the generated
fixture.

The replay isolates the shell parser error seen during a read-only audit. It uses
a temporary fixture and measures one file read. Audit coverage and agent recovery
are outside its scope.
