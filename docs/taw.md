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
paths use zsh named-directory abbreviations such as `~`, `~code`, and
`~portables/subdirectory`; target resolution still uses their absolute paths.
Ordinary tmux sessions begin with `*`. When the lifecycle hooks are installed,
sessions containing Codex or Claude Code in a tmux pane replace that marker with
the agent's state:

| State | Nerd Font | Unicode | Meaning |
| --- | :---: | :---: | --- |
| Idle | `󰚩` | `○` | The agent is open and can be idle after startup, interruption or a finished turn |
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
acceptance layout uses trimmed `TAW_AGENT` when set and falls back to `codex --no-daemon`.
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
`codex --no-daemon`. Explicit `-agent` and non-empty `TAW_AGENT` commands are
preserved; include `--no-daemon` in those commands when using Codex status hooks.
Use `command codex` to bypass the shell alias intentionally.

Existing daemon-backed terminals must exit and resume their conversations with
`command codex --no-daemon resume <session-id>`. Record each conversation's ID from
`/status` before exiting. The shared daemon can stay running for other clients.
After updating Portables, reload the shell aliases and tmux configuration;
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
Codex remains hook-driven.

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

## Agent attention queue (proposed)

The user decides when to switch context. The queue will show passive counts in
the tmux status bar. It must never steal focus, switch projects automatically,
play sounds or send desktop notifications.

One queue will cover the current tmux server, including agents launched by hand,
through taw or through Workmux that publish compatible status events. Each live
agent gets at most one [attention item](../GLOSSARY.md), even if its pane appears
in several linked windows or views. A new instruction supersedes the previous result.

- **Needs input** covers permission requests and questions awaiting an answer.
- **Ready for review** covers finished turns, including short answers and
  implementation reports. Idle status alone cannot establish that a turn finished.

For example, if one agent requests permission, another asks a question and a
third finishes a turn, the counts are two needing input and one ready for review.
An agent still working and a freshly launched agent contribute nothing.

Detaching and reattaching preserves outstanding items. Closing an agent removes
its item. A fresh server starts with an empty queue.

### Evidence for attention items

Use [structured lifecycle events](adr/0001-agent-attention-signals.md) from
the [Codex](../machine-tools/agent-status/codex.json) and
[Claude](../machine-tools/agent-status/claude.json) hooks. Keep the existing
pane, window and session indicators, dashboard and Workmux shortcuts. Use
the existing shell tools and tmux metadata for event-driven updates and
lightweight reconciliation. Add no daemon, database server or dependency.

| Evidence | Queue behaviour |
| --- | --- |
| Either agent requests permission | Needs input |
| Codex requests user input, or Claude asks a structured question or requests elicitation | Needs input |
| A turn ends with `Stop`, even if the response contains a plain-text question | Ready for review |
| Claude reports `StopFailure` | Ready for review with a failure marker |
| Startup, interruption or a recovered idle marker alone | No new review |

These rules still respect deliberate visits and active viewing below. Existing
indicators describe agent activity. A dismissed request can still show a waiting
icon on the pane, and a focused pane can show an acknowledgement even when the
queue lacks evidence of a deliberate visit.

### When an item clears

| Event | Needs input | Ready for review |
| --- | --- | --- |
| The user deliberately visits the agent | Keep it counted and distinguish it from unseen requests | Clear the item |
| The event occurs while the user is actively watching | Count it as acknowledged | Skip the item |
| The agent resumes work or exits | Clear the item | Clear the item |

Keep the existing acknowledged marker. Seeing a request gives no evidence that
the user answered it. Where the hooks identify a failed turn, show it for review
with a failure indicator. Deliberate interruptions and tool failures that allow
the agent to keep working create no review item.

Deferring an item moves it behind the other outstanding agents without changing
the count. It becomes eligible again after those agents have been visited.
Dismissal removes only the current item. The agent can still be waiting, and a
new request from that same agent must appear even if it repeats the same question.

### Navigating the queue

The primary shortcut jumps straight to the next agent. A separate searchable
picker lets the user choose a specific item. When the queue is empty, the
next-agent shortcut briefly shows `No agents need attention` and leaves the user in place.

A successful queue jump, explicit keyboard selection or click on the agent
counts as a deliberate visit. Mouse hover, opening or refreshing the dashboard
and reattaching a client do not. The existing focus hooks alone cannot establish
intent. If intent is uncertain, keep the item outstanding and leave unseen
requests unseen. Apply the same rule when deciding whether a user is already
watching an agent.

At the start of a cycle, order unseen requests first, then acknowledged
requests, then turns ready for review. Visit the oldest item in each group first.
Permissions and questions have equal priority, as do failed and normally
completed turns. Deferral overrides this order.
Each press advances past items already visited in this cycle.
Show new items immediately in the counts and picker, but append them in arrival
order behind the remaining items in each active cycle. Skip resolved items.
Reapply priorities at the start of the next cycle.

For example, with two unseen requests and a finished turn, jump to the older
request first. Leave it unanswered and press again to reach the second request.
If another permission request arrives now, the next press still goes to the
finished turn, then the following press reaches the new request. The next cycle
includes any unanswered requests and excludes the reviewed turn.

A dedicated return shortcut takes the user back to the session, window and pane
where the first jump began, even after several jumps across projects. Keep that
destination separate from tmux's last-window and last-session history.

Clients on the same server share acknowledgements, reviews, deferrals and
dismissals. Each client tracks its own navigation cycle and return destination.
Prefer the agent's original project session, window and pane over an agents
session or dashboard view. Use another accessible view only if the original
is unavailable.

If the original return pane closes, try another pane in the same window, then
another window in the same session. If the session is gone, stay in place and
explain briefly. Never recreate a closed workspace. Deliberately navigating
elsewhere ends the excursion. The next queue jump saves a fresh destination.
Mouse hover and background dashboard activity leave the destination intact.

### Controls and presentation

| Action | In tmux | Inside the attention picker |
| --- | --- | --- |
| Jump to the next item | Ctrl+Option+F | Enter jumps to the selected item |
| Return to the original pane | Ctrl+Option+B | |
| Open the attention picker | Prefix Q | Esc closes the picker |
| Defer | Prefix Z | Ctrl+Z on the highlighted item |
| Dismiss | Prefix K | Ctrl+K on the highlighted item |
| Undo dismissal | | Ctrl+U |
| Toggle preview | | Tab |

Dismiss immediately without confirmation. Show a brief message offering undo.
Inside the picker, Ctrl+U undoes successive dismissals in reverse order, even
after reopening the picker. Keep undo accessible through Prefix Q even when
the last item was dismissed. Skip items that are no longer relevant. Undo targets
the dismissal history independently of the highlighted row.

Keep the attention picker separate from taw's session and branch modes. Use
the same fzf popup conventions. Search by project, branch, agent and request
type. Display the elapsed time since the item became outstanding. Use the arrow
keys to move through results. Override the three Ctrl shortcuts only inside this
popup so uppercase letters remain available for search.

Prefix Q requires fzf 0.73 or newer for timed updates and selection tracking.
If the popup reports an unsupported option or binding, press Esc to close it,
check `fzf --version` in tmux and update fzf. The session and branch pickers
retain their existing support for older fzf versions.

Refresh the open picker as the queue changes. Preserve the search, highlighted
agent and preview where possible. If the selected item vanishes or a new request
replaces it, cancel any pending action on the old item. Never apply that action
to the replacement, even if it occupies the same row or belongs to the same agent.

Show a toggleable, read-only preview of the highlighted agent's current terminal
contents by default when the popup is wide enough. Neither highlighting a row
nor previewing it counts as a visit.

Reuse the existing tmux glyphs on the left of the top status bar. The picker
respects the existing taw icon preference.

| Category | Example count | Unicode picker glyph | Colour |
| --- | --- | --- | --- |
| Unseen request | `󰹇 2` | `◉` | Orange |
| Acknowledged request | `… 1` | `…` | Yellow |
| Ready for review | `󰚩 3` | `○` | Green |

The review count borrows the idle glyph but counts only confirmed turns awaiting
review. Include failed turns in that count and distinguish them with `✘` in
the picker. Hide zero counts and reclaim the space when the queue is empty.
Centre the window tabs on the top row and the pane tabs on the second row.
Keep both rows steady without flashing or animation.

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

Dashboard operations serialize through a persistent file beside the state
file, using macOS `lockf` (bundled Perl's `flock` on older macOS) or `flock`
on other systems. The OS releases the lock when the operation and its
subprocesses close their descriptors, even
after forced termination. Keep the lock file in place; its existence does
not mean the dashboard is locked. Waiting requests can be cancelled without
leaving a tmux lock queue behind.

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

Interactive Zsh autoloads `nvim-tmux` from `~/.zfuns`; the helper dispatches to
Bash before running its implementation so it preserves the calling shell.

The hook is advisory and produces no output outside tmux or when no editor is
available. The helper exposes fixed operations, but it is not a privilege
boundary: Codex and Neovim already run as the same operating-system user.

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
