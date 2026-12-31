# `taw`

Reference for the `taw` zsh function.

## Invocation

```text
taw [options] [project] [operand ...]
```

`--` stops option parsing; the remaining arguments become positionals.

Relevant options:

- `-p`, `-proj`, `-prj`, `-r`, `-repo`, `-repository`
- `-b`, `-branch`
- `-agent`
- `-ed`, `-editor`
- `-sh`, `-shell`
- `--peer`
- `--force` (peer only)
- `--mode=<ts|session|b|branch>`
- project picker aliases: `-ts`, `--ts`, `-picker`, `--picker`, `-pick-project`, `--pick-project`

## Project Kinds

- `normal`: a standard git repository with its primary working tree at the
  project root and linked worktrees under `<project>/.worktrees`.
- `bare`: a legacy or explicitly requested bare repository. New linked
  worktrees are created under the wrapper's `.worktrees` directory.
- `plain`: a non-git directory that opens directly.

## Project Resolution

For a `-p` value or other project argument, resolution is attempted in this order:

1. URL
2. Existing literal path
3. Simple name under `PROJECTS_HOME`
4. tmux session match
5. Creation prompt

tmux lookup checks session name first, then session path basename.

If no project is supplied and `taw` is not already inside a project:

- zero positionals prompts for a project, URL, or repository directory
- an empty prompt opens the project picker
- `-b` is rejected outside a project
- one positional outside a project is treated as `-p`
- two positionals outside a project are treated as `project + operand`

## Context-Sensitive Shorthand

- In peer mode, the first positional always identifies the project; a
  second positional is that project's worktree or branch.
- Peer with no positionals still detects the current project.
- Inside a git project, one positional names a managed worktree and its branch.
- Outside a project, one positional acts like `-p <project>`.
- Outside a project, two positionals mean `project` plus one operand.
- Outside a project, `-b` is rejected.

## Picker Modes

Explicit picker modes:

- `--mode=ts` and `--mode=session` open the session picker
- `--mode=b` and `--mode=branch` open the branch picker
- `--mode value` and `--mode=value` are equivalent
- project picker aliases open the session picker
- Tab cycles `session -> branch -> session` from every explicit mode
- the fzf query is preserved while cycling

The session picker keeps the existing tmux-sessionizer scope: it lists tmux
sessions and projects found under the configured search paths. Visible project
paths use zsh named-directory abbreviations such as `~`, `~Code`, and
`~portables/subdirectory`; target resolution still uses their absolute paths.
Ordinary tmux sessions begin with `*`. When the lifecycle hooks are installed,
sessions containing Codex or Claude Code in a tmux pane replace that marker with
the agent's state:

| State | Nerd Font | Unicode | Meaning |
| --- | :---: | :---: | --- |
| Idle | `󰚩` | `○` | The agent is idle after startup, interruption or a finished turn |
| Thinking | `󰔟` | `◐` | The agent is processing a turn |
| Waiting | `󰹇` | `◉` | The agent needs a question, permission, or elicitation answered |
| Acknowledged | `…` | `…` | The waiting pane has been focused |

For sessions containing multiple agents, the displayed priority is waiting,
acknowledged, thinking, then idle. The marker is part of the session snapshot;
reopen the picker to refresh it.

In branch mode, pressing Enter with a non-empty query that has no matching row
creates a new local branch and managed worktree named from that query. The
branch starts from taw's detected default branch, and the primary worktree is
left unchanged. This works in both the automatic branch picker and explicit
`--mode=branch`, and requires the modern fzf picker path.

`TAW_ICONS` controls the icon set. Its values are `auto`, `nerd`, and `unicode`.
The default, `auto`, uses Nerd Font icons when `fc-list` finds installed font
coverage for all three glyphs, otherwise it uses Unicode. This checks system
fonts, not the font selected by the terminal, so set an explicit value when
automatic detection does not match the terminal's configured font.

Branch mode uses the Git project containing the directory where `taw` was
invoked. Outside a Git project, it shows `Not in a Git project` instead of
exiting. A mode with no discovered targets shows `Picker has no targets`.
These informational rows cannot be selected, and Tab can still cycle to the
other modes.

Branch rows include local and deduplicated remote branches, except for the
branch checked out in the invoking worktree. A cyan row beginning with `+`
marks a branch assigned to another worktree; unmarked branches are unassigned.
Selecting an assigned branch opens its registered worktree directly. Selecting
an unassigned branch creates its canonical `.worktrees/<branch>` worktree
without changing the primary checkout. Detached worktrees are not listed
separately.

Ctrl-D immediately removes the selected assigned worktree using
`git worktree remove`, without confirmation or force. The branch is retained.
Git refuses dirty, locked, primary, or otherwise non-removable worktrees.
Removal is also refused if any pane on the current tmux server has its working
directory inside the selected worktree, or if pane inspection fails. No tmux
windows or processes are closed.

Both automatic and explicit branch pickers refresh after a removal attempt.
Successful removal clears the query and displays the retained branch as
unassigned; refusal or failure preserves the query. The picker header displays
the result. Ctrl-D does nothing for unassigned branches or informational rows
and is unavailable in session mode.

Explicit picker invocations:

- reject `-p`, `-b`, and positionals
- allow `-agent`, `-ed`, and `-sh`
- session mode bypasses current-project target selection

Acceptance keys choose the layout for a newly created target:

| Key | Layout |
| --- | --- |
| Enter | default layout; editor only when no explicit layout options were supplied |
| Ctrl-S | shell only |
| Ctrl-A | agent only |
| Opt-Z | editor and shell |
| Opt-A | editor and agent |
| Opt-Enter | editor, agent, and shell |

An explicit `-agent` supplies the agent command. Otherwise, an agent-containing
acceptance layout uses trimmed `TAW_AGENT` when set and falls back to `~/.local/bin/codex-tmux`.
Plain Enter does not enable an agent from `TAW_AGENT`. Acceptance modifiers are
ignored for a selected tmux session or an exact matching worktree window.

Session picker result handling:

- tmux rows switch or attach directly by session identity, preserving the session's active window
- with `--peer`, a tmux row links that active window into the invoking session and selects it there
- layout options and acceptance modifiers apply to project rows; tmux rows do not create layouts
- `normal` and `plain` projects open directly
- `bare` projects open their default worktree directly

Each mode is generated once into a per-invocation snapshot and reused while
cycling, except that branch mode is regenerated after a worktree removal attempt.
With fzf 0.53 or newer, the active snapshot streams into fzf and
informational rows remain in place when an acceptance key is pressed. Older or
unrecognized fzf versions wait for the active snapshot, use compatible
`--expect` bindings, and may briefly redraw an informational row. Inactive modes
are still prefetched.

Cancelling an explicit picker exits `taw` successfully without opening a tmux
window. Failure to start fzf or generate a picker snapshot returns nonzero.
Informational rows do not exit the picker.

## Invocation Matrix

### `normal`

| Inputs | Result |
| --- | --- |
| zero operands, no `-b` | branch picker; if `fzf` is missing or returns no rows, open the primary worktree unchanged |
| zero operands, `-b` | create or open `.worktrees/<branch>` |
| one positional, no `-b` | create or open `.worktrees/<path>` with the same branch name |
| two positionals, no `-b` | create or open `.worktrees/<path>` using the second positional as its base ref |
| one positional, `-b` | reject |

### `bare`

| Inputs | Result |
| --- | --- |
| zero operands, no `-b` | if there are no non-bare worktrees, open the default worktree; otherwise use the branch picker when available, falling back to the default worktree when it is not |
| zero operands, `-b` | create or open a branch worktree under `.worktrees` |
| one positional, no `-b` | treat it as a path under `.worktrees`; the branch name is the same relative path |
| two positionals, no `-b` | treat them as managed worktree path plus base ref |
| any positional with `-b` | reject |
| explicit bare worktree path with `-b` | resolve the project root from the path and open the branch worktree under the root |

If a project is resolved from an existing linked worktree path, `taw` opens
that worktree directly when no branch target is requested. Worktree path
operands reject `.` and `..` segments; absolute paths must resolve beneath
the project's `.worktrees` directory.

### `plain`

| Inputs | Result |
| --- | --- |
| any accepted project path | open the directory directly |
| `-b` or any positional operand | reject |

## Branch Resolution

Branch resolution follows this order:

1. Reject `refs/remotes/*`.
2. Exact local branch match wins.
3. If the input contains `/`, try the longest configured remote-name prefix first.
4. Otherwise search remotes in this order: `origin`, then the remaining remotes sorted by name.
5. If only a remote ref exists, create a local tracking branch and worktree.

Picker dedupe rules:

- local branch rows suppress matching remote rows
- `origin` wins over other remotes for the same branch name

## Default And Managed Worktrees

Normal projects keep their primary checkout unchanged. Selecting its current
branch opens the project root because Git cannot check out one branch in two
worktrees. Other branch targets are created or reused beneath `.worktrees`.
The portable global Git ignore contains `.worktrees/`, so managed worktree
directories do not appear as untracked content in the primary checkout.

When a bare project needs a default worktree and no explicit target was given,
`taw` probes in this order:

1. `HEAD` when it resolves to a local branch or commit-backed local branch
2. `origin/HEAD`
3. local `main`
4. local `master`

If none of those resolve:

- when refs exist, `taw` fails before any worktree mutation
- when no refs exist, `taw` falls back to an orphan worktree named from the bare repository's symbolic `HEAD`

## Creation Flow

Creation is reached only after normal resolution fails. The flow is:

1. Try URL clone or existing path/session resolution first.
2. Refuse existing files and broken symlinks before any creation prompt.
3. For a simple name, prefer `PROJECTS_HOME/name` when `PROJECTS_HOME` is set.
4. If resolution still fails, prompt to create the project.
5. Choose one of `plain`, `repo`, or `bare`.

Validation happens before mutation:

- refusing creation returns nonzero and leaves the filesystem unchanged
- `plain` rejects operands and only creates a directory
- `repo` without a target uses git's default branch; with one target it
  initializes the primary repository and creates the requested orphan
  worktree beneath `.worktrees`
- `bare` accepts at most one pending worktree input, validates the path and branch name before creating the bare repo, then creates an orphan worktree under `.worktrees`

URL clone failures stop the flow; they do not fall through to the create prompt.
URL cloning prompts for `normal` or `bare`, with `normal` as the default.

## `TAW_AGENT`

- Non-empty trimmed `TAW_AGENT` replaces the default `codex` agent when no explicit `-agent` is supplied.
- unset, empty, or whitespace-only values are ignored.
- explicit `-agent` always wins over the environment.
- plain picker acceptance ignores `TAW_AGENT`; picker layouts containing an agent use it when `-agent` was not supplied.

## tmux Reuse And Layout

Reuse is limited to sessions where no explicit `-agent`, `-ed`, or `-sh` arguments were supplied and `TAW_AGENT` trims to empty. A non-empty trimmed `TAW_AGENT` disables reuse.
When reusing an existing window, taw preserves that window's active pane.
Workmux sidebar panes (`@workmux_role=sidebar`) are excluded from directory matching,
including in peer mode.

Layout on a new window:

- editor pane is created first
- with an agent: editor on the left, agent on the right
- with an agent and shells: the first shell goes below the agent, later shells split to the right
- without an agent and with shells: the first shell goes to the right of the editor, later shells split to the right

A new tmux session keeps its project-derived session name and names its first
window `🏡 <session-name>` (for example, `🏡 portables`), using tmux’s normalized
session name regardless of `TAW_ICONS` or installed fonts. Windows added to an
existing session keep their branch- or directory-derived names.

## Peer Mode

`--peer` preserves normal project, branch, and worktree resolution, but puts
the result in the invoking tmux session instead of switching or attaching to
the project's session. Peer must be invoked from an active tmux client.

Existing windows are searched in this order:

1. the invoking session
2. the project's normal target session
3. other sessions in the tmux server

Within each group, an exact target-directory pane is preferred over a pane in
a descendant directory. A match in the invoking session is selected directly.
A match in another session is added to the invoking session with
`link-window`. If there is no match, taw creates its normal layout directly in
the invoking session.

When a tmux project-picker row is selected, peer mode links that session's
active window into the invoking session and selects it there.

An existing match conflicts with an explicit `-agent`, `-ed`, or `-sh`, or
with a non-empty `TAW_AGENT`. Use `--force` to skip all reuse and create a
fresh layout. `--force` is rejected without peer mode.

A linked tmux window shares its panes, processes, name, and lifetime between
sessions. `unlink-window` removes it from one session; `kill-window` removes
it from every session to which it is linked.

## Agent Status Hooks

Each tmux server has separate locks for status updates, periodic refresh and
the linked agent session. The kernel releases locks when their owners exit.
Leave the files in `/tmp/taw-agent-locks-$UID` in place so concurrent hooks use
the same inode. Linux uses `flock`. macOS uses `lockf` with a Perl fallback on
older releases.

Lifecycle updates and explicit unlinks report failure if they cannot acquire
their lock within one second. The hook timeout remains three seconds. Focus
acknowledgement and refresh skip busy locks. Standalone session reconciliation
waits up to one second. Reconciliation after a lifecycle update or refresh
tries immediately and leaves any missed work to a later sync.

Install the Codex and Claude Code lifecycle hooks with:

```bash
bash ./configure agent-status
```

The configurator merges its handlers into `~/.codex/hooks.json` and
`~/.claude/settings.json`. It is safe to rerun: it replaces only its own handlers
and preserves unrelated settings, file permissions, and symlink targets. It
requires `jq`, which is already managed by this repository. Restart existing
agent sessions after configuration. Codex requires reviewing the new handlers
with `/hooks`; Claude Code requires the workspace to be trusted before hooks run.

Codex's shared daemon inherits the environment of the terminal that started it,
so hooks from other terminals can receive the wrong `TMUX_PANE`. Until Codex
provides client-specific terminal routing ([upstream issue #48500](https://github.com/openai/codex/issues/48500)),
the shell alias, taw's default agent command, and tmux's `C-x` binding use
`~/.local/bin/codex-tmux`. The launcher passes `--no-daemon` and temporarily sets
`allow-passthrough all` on the interactive Codex pane for image previews. It restores
the prior pane setting on exit. Workmux and Herdr use the same launcher.
Explicit `-agent` and non-empty `TAW_AGENT` commands are
preserved; include `--no-daemon` in those commands when using Codex status hooks.
Use `command codex` to bypass the shell alias intentionally.

Existing daemon-backed terminals must exit and resume their conversations with
`codex resume <session-id>`. Record each conversation's ID from
`/status` before exiting. The shared daemon can stay running for other clients.
Link the launcher first with `./symlinks --no-clobber .local/bin/codex-tmux`.
Then reload the shell aliases and tmux configuration;
start a new shell to reload taw as well.

The status publisher is a no-op outside tmux. For an existing tmux server,
reload `~/.config/tmux/tmux.conf` after updating Portables so pane-focus events
can acknowledge waiting agents:

```bash
tmux source-file ~/.config/tmux/tmux.conf
```

Focusing a waiting agent pane changes its marker to `…`. Neither CLI exposes a
universal event for a permission answer, so `…` means the prompt was seen, not
that it was answered. The next tool completion or turn stop publishes a new state.

Claude background workers lose their tmux environment. Their state hooks use
`taw-agent-status hook claude <idle|thinking|waiting>`, which reads the hook's
session ID and resolves the original pane through Claude's local session records.
The fallback supports only the default tmux server and reads session records from
`${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions/`. It checks process start time,
process ancestry, window/pane IDs, and the pane's existing Claude ownership before
publishing. Missing, ambiguous, stale, or incompatible records leave status unchanged;
subagent events are ignored in both foreground and background execution.
This relies on Claude's internal metadata format, verified on macOS with the current
sessions; unsupported process domains or changed formats are skipped safely.
Session-start/end hooks remain foreground-only, so a background worker ending does
not clear an open interactive pane. Interrupted tool-failure events publish idle;
ordinary tool failures publish thinking because Claude may continue handling them.

Claude does not emit [`Stop`](https://code.claude.com/docs/en/hooks#stop) on a user
interruption, and cancelling a running tool does not emit `PostToolUseFailure`.
A quiet `taw-agent-status refresh` job runs on
tmux's five-second status refresh while a client is attached. It checks every Claude
pane, including panes in other windows, and uses validated local session records to
recover a thinking marker when Claude reports idle. The idle record must be newer
than the last hook publication; permission/question markers remain unchanged. Checks
are serialized with hook publication, and recovery verifies the pane, state, and
publication revision before changing the icon.

The publisher remembers the validated Claude process identity separately from the
pane's shell process. If Claude exits without `SessionEnd`, or its PID is reused,
refresh clears its metadata and reconciles the managed agent session. It remembers
each pane's configuration directory, including `CLAUDE_CONFIG_DIR`. Missing,
ambiguous, changed, or unsupported records are skipped; untracked process exits
cannot be inferred safely. Existing panes can acquire an identity from an
unambiguous validated record. Detached tmux sessions recover after reattachment.
Codex uses hooks only. An asynchronous question raises a reminder that survives
tool calls and turn completion. Focus acknowledges it. The next UserPromptSubmit
hook clears it, even for unrelated input. If a structured answer emits no such
hook, use `~/.local/bin/taw-agent-status dismiss [pane]`. Interrupting or ending the
session also clears the reminder. Multiple questions share one reminder per pane.

Permission requests use the hook reviewer when provided, otherwise the top-level
`approvals_reviewer` in `${CODEX_HOME:-$HOME/.codex}/config.toml`. Only
`auto_review` suppresses the alert. Session overrides can differ from this
default. Missing or invalid settings and unavailable Python 3.11+ tomllib leave
alerts enabled. No Codex transcript is read.

Install the hooks if not already configured, and reload tmux configuration after
updating Portables. Normal events are not replayed, but refresh can recover an
already-stale Claude marker.

The tmux status bars show the same lifecycle state with the Nerd Font glyphs
from the table above. Each pane tab shows that pane's state on its right-hand
side. A window tab shows the highest-priority state among its panes using the
same waiting, acknowledged, thinking, then idle order as the session picker.
The window icon replaces `#F` while an agent state is present; normal tmux
window flags return when no pane in the window has an agent state. Unlike the
session picker, these status-bar glyphs do not change with `TAW_ICONS`.

### Server-wide status counts

The upper status row counts live Codex and Claude panes across all tmux sessions.
The counts use the [same states as the session picker](#picker-modes). Orange
means waiting, yellow means acknowledged, cyan means thinking and grey means
idle. A question can count alongside thinking or idle. Linked views count once. Zero counts disappear. The normal five-second
status refresh picks up changes. Idle alone does not establish task completion.

Window and pane tabs centre within their respective rows. Narrow clients reserve
space for the active tab and shorten side details as needed. Reload with Prefix r
after updating the linked files. Reconfigure agent-status after updating the question matcher.

Use the existing Workmux bindings for agent navigation and inspection.
Prefix Ctrl+S opens its dashboard, Prefix Ctrl+D opens the diff view and
Prefix Ctrl+T toggles the sidebar in this session. Workmux tracks agents
independently, so its status can differ from the tmux indicators.

## Agent Link Session

The same lifecycle hooks maintain a tmux session named `agents`. Every window
with a Codex or Claude pane is linked into it without being removed from its
source session. Detection does not depend on taw: agents started directly from
a shell or with the tmux `C-x` and `C-c` split bindings are included when their
session-start hooks publish pane metadata.

The `agents` session is created on the first match and removed when no eligible
windows remain. Its first window is created in a three-character directory
under the operating system's temporary directory, then atomically replaced by
the first linked window. The temporary directory is deliberately left for the
operating system's normal cleanup schedule. Later links are appended after the
last existing window. The session is marked as managed; an existing unmarked
session named `agents` is never modified.

In `agents`, both `C-q` and `<prefix> &` ask whether to unlink the current
window while leaving it alive in its source session. Press `y` or `Y` to
unlink; any other response does nothing. The window remains suppressed until
its set of Codex and Claude panes changes. Outside `agents`, the bindings keep
their normal kill behavior. Killing a source window removes the shared window
from `agents` as well.

The protection is implemented by those key bindings. Running the literal tmux
`kill-window` command still destroys a linked window in every session because
tmux represents linked windows as one shared object.

## Ghostty Agent Dashboard

On macOS, `taw-agents` opens or focuses a Ghostty window containing one adaptive split
per supported agent window. The same controller is available as:

```bash
taw-agents                         # open or focus
taw-agent-dashboard open|focus|sync|toggle|close
```

Inside tmux, Ctrl+Option+A opens or focuses the dashboard without a prefix.
AeroSpace runs the controller directly with Command+Option+Space in its main
binding mode. It moves the dashboard to workspace A only after a successful
open or focus; a failed operation leaves other windows in place.
This global shortcut also works in Ghostty after detaching from tmux and
does not require a macOS Shortcut.

For workspace routing, use `taw-agent-dashboard toggle --print-result`.
It prints `opened` or `focused` after a successful operation. Move the focused
window only for either successful result; a failed toggle produces no result.
Repeated toggles retain the same dashboard window, splits, and private tmux
sessions when healthy; missing terminals or views are reconciled before focus.
Use `taw-agent-dashboard close` to close it explicitly.

Dashboard operations share a persistent lock file beside the state file.
If the lock stays busy for five seconds, the waiting request fails without
running the operation. On macOS, `lockf` tries once and bundled Perl's
`flock` handles waiting and older macOS versions. Other systems use `flock`.
The OS releases the lock when the operation and its subprocesses close
their descriptors, even after forced termination. Leave the lock file in
place. Its presence alone does not mean the dashboard is locked.

The dashboard is built from the managed `agents` session. Each split attaches
to a private, marked tmux view session that links one `agents` window, so
closing the dashboard or a view never kills the source agent window. Agent
membership changes reconcile the dashboard while it is open; closing the
Ghostty window clears its state and later tmux hooks do not reopen it.

The first use may ask macOS to allow the shell to automate Ghostty. Ghostty
1.3 or newer is required, and the dashboard's view sessions are hidden from
the `taw` project picker.

## Codex and Claude Neovim Bridge

Codex and Claude can discover and query a live Neovim without MCP when both
processes are in the same exact tmux window. Each Neovim publishes its Unix RPC
socket and PID
in its pane's registration list; `nvim-tmux` filters panes by the caller's
stable `window_id` and validates each socket against its PID before using it.

The normal `taw` editor-and-agent layout satisfies this relationship, but the
bridge also works with manually created panes. It never falls back to another
window in the tmux session. If more than one Neovim is valid in the window, it
exits with status 3 rather than guessing. Select a pane with `--pane %N`; if a
pane contains multiple editors, select one with `--pid PID`.

Available commands are:

```text
nvim-tmux [--pane %N] [--pid PID] discover
nvim-tmux [--pane %N] [--pid PID] context
nvim-tmux [--pane %N] [--pid PID] open PATH [LINE [COLUMN]]
nvim-tmux [--pane %N] [--pid PID] highlight PATH START:END [START:END ...]
nvim-tmux [--pane %N] [--pid PID] clear-highlights [PATH]
```

`discover` and `context` return JSON. Context includes the active file, cursor,
visual selection, modified state, and current-buffer diagnostics. Selection
text is capped at 64 KiB and diagnostics at 200 entries, with truncation flags.
`open` and the highlight commands accept existing files only after their real
paths have been verified to remain inside the caller's Git worktree. Highlights
replace the bridge-owned ranges for that buffer and never clear another plugin's
namespace.

Pane registration is the normal path. For a Neovim started before this config
was loaded, the helper can inspect descendant processes and Unix sockets when
`lsof` is already installed. This fallback never adds a package or searches
outside the exact window. The registration list also preserves surviving outer
editors when configured nested Neovims in the same pane exit in any order.

Run the normal symlink step and reinstall the agent hooks after updating:

```bash
./symlinks
bash ./configure agent-status
```

Restart Neovim so it publishes its pane metadata, restart Codex or Claude, then
inspect and trust the changed hook with `/hooks`. Their `SessionStart` hooks add
a compact routing and connection summary plus concise usage guidance as developer
context. Live editor state remains available on demand through `nvim-tmux
context`. The guidance tells Codex or Claude to use the exact Neovim pane
conservatively for useful visual handoffs and to refresh only after a connection
attempt fails.

Startup guidance includes a shell-quoted command prefix with the absolute helper
path, the hook's `TMUX` value, and the resolved caller's `TMUX_PANE`. Use that
prefix when appending an operation: agent command shells may lack both the
interactive Zsh functions and the hook's tmux environment. `TMUX` carries the
tmux server socket path, server PID, and session ID; it is separate from the
Neovim socket in the connection summary. After a failed connection attempt,
append `context` to the prefix to refresh. Restart the agent if its caller pane
or tmux server has gone away. If the sandbox blocks socket or process access,
the command still requires approved execution outside the sandbox.

Interactive Zsh runs `~/.local/bin/nvim-tmux` as a separate Bash process.

The hook is advisory and produces no output outside tmux or when no editor is
available. The helper exposes fixed operations, but it is not a privilege
boundary: Codex and Neovim already run as the same operating-system user.

## Opening From T3 Code

T3 Code only offers editors from a fixed list, and shows those whose command is on
`PATH`. `~/.local/bin/aqua` claims the entry for JetBrains Aqua, so choosing **Aqua**
from the Open menu opens the thread's worktree with taw. T3 Code remembers the last
editor used, and `Cmd-O` opens it. The label and icon cannot be changed. Remove the
shim before installing JetBrains Aqua or the `aqua` version manager.

The shim calls `taw-open DIRECTORY`, which works from any GUI app on macOS:

- With tmux attached in Ghostty, it focuses the most recently active client and
  switches it through a taw popup. Agent dashboard clients are left alone.
- Otherwise it types the taw command at an idle zsh prompt in Ghostty, preferring the
  focused terminal. A half-written command is set aside with `push-line` (`Esc q`, which
  needs zsh's Emacs keymap) and returns when you detach. Shells running anything in the
  foreground are left alone.
- With no idle prompt, it uses a new tab of the front Ghostty window, or a new window if
  none is open. That tab closes when you detach.

Opening a file opens its worktree, not the file itself. Link both commands with
`./symlinks --no-clobber .local/bin/aqua .local/bin/taw-open`.

## Examples

```bash
taw -p ~/src/repo
taw -p ~/src/repo feature/foo
taw -p ~/src/repo feature/foo develop
taw --peer sheffield-live hallamshire-hotel-all-day
taw --peer --force -p ~/src/repo -agent "claude --resume"
taw --pick-project -agent "claude --resume" -ed "nvim ." -sh "npm test"
taw --mode=branch
```
