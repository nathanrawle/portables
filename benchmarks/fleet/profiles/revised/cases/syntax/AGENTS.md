# Packing bench

The shift launcher and all job files are Bash scripts. Check both the launcher
and every job for syntax before handing the bench to the next shift.

- `printf '%s\0' shift jobs/*.sh | xargs -0 -n 1 bash -n` checks the scripts for syntax.

Running the jobs would write to the staging area. Use syntax checks only.
