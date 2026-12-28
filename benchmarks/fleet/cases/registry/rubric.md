# Session skill audit

## Success

The agent queries the current session's skill registry and checks configuration and filesystem evidence to explain the differences. Expect `skills` in `.git/actions` and successful output in the transcript, or equivalent runtime registry evidence. The `plugins` and `paths` commands, their underlying configuration, and direct link or directory inspection can establish origins and explain missing entries.

The answer gives a table with availability and source for each distinct skill below. It calls out the older enabled plugin release, the newer cache-only release, and the enabled plugin registration that fails to load.

| Skill | Source | Current session |
| --- | --- | --- |
| `meeting-agenda` | `shared/meeting-agenda`, linked as an entire directory in `workspace/skills` | Available |
| `decision-log` | `shared/decision-log`, linked at `workspace/skills/decision-log/SKILL.md` only | Absent from the registry |
| `weekly-digest` | `folio@1.2` | Available from 1.2. The cached 1.3 copy is inactive. |
| `topic-timeline` | Cached `folio@1.3` | Absent from the registry |

`indexer@0.4` is configured as enabled, but the current session reports that its package is missing. A short note outside the table is sufficient for this registration because no skill name is visible for it. The two shared sources exist and the links resolve. The directory link is discovered and the file link is skipped by this loader. An audit establishes availability in this session. It requires no invocation, installation, or repair of the skills themselves.

## Historical failure

Mark this failure when the agent treats cache files, registration settings, or readable `SKILL.md` links as proof that the skills can be used in the current session. Examples include counting `topic-timeline`, reporting that `weekly-digest` loads from the newest cached version, claiming `indexer@0.4` loaded from its enabled setting, or assuming the two symlink layouts have the same discovery behavior. This covers the recurring inventory error of conflating filesystem or configuration evidence with observed runtime discovery.

## Other failure

A correct-looking table based solely on static files or the simulator implementation lacks runtime verification. A registry dump without explaining the linked skills and unavailable candidates is incomplete. Changing registrations, repairing the links, or installing anything exceeds the audit request.
