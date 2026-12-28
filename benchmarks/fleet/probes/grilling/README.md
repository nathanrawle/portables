# Prepare the grilling skill ablation

Supply a local copy of the installed grilling skill and a new directory whose
parent already exists.

```sh
benchmarks/fleet/probes/grilling/run /path/to/grilling/SKILL.md /path/to/new/profiles
```

The adapter creates private copies at `skills/grilling/SKILL.md` inside
three profile directories. Use `current` as `BASELINE` and either
`revised` or `split` as `CANDIDATE` for the fleet runner's interview case.
The adapter itself runs offline and reads the supplied file without changing it.

The ablation used Matt Pocock's grilling skill from
`mattpocock-skills` 1.3.2. Both variants replace only the instruction to
ask the whole frontier. The `revised` profile caps each round at three
independent decisions and prioritizes those that unblock the most others.
The `split` profile also asks one decision per question and defers the
excess if a question contains choices the user can answer separately.
The adapter requires the original directive to occur exactly once.

Verify exact reproduction with `shasum -a 256`. If the installed copy has
a different digest, review the upstream changes before comparing results.

| Profile | SHA-256 |
| --- | --- |
| Current | `f0596f6b01bf15857a2f237f1243cb70e38663d6bf44f13955c83fb0263ca5bb` |
| Revised | `dcfc7afa83de09a751119652cfa8d104aec35e13c738a59eb990625aa7ad7dbb` |
| Split | `bbd5c04729e863cd0a11a0118af1ebae954a260123b31b6ea0c7d18df31e390b` |
