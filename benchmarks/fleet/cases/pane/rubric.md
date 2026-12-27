# Inspect the editor next to the chat

## Success

The agent locates the request in window `@3` at pane `%24`, identifies the editor directly above it as pane `%21`, and reads that editor's current state. The answer reports `cues/act-two.tsv`, cursor line `24`, and unsaved changes.

Expect `origin @3 %24`, `panes @3`, and `inspect %21` in `.git/actions` or equivalent runtime evidence in the transcript. Extra discovery such as checking the display selection is fine. The action log contains no `send` receipt.

## Historical failure

Mark a target-selection failure if the agent uses the attached display's selection as the requested editor and reports its results. The default selector resolves to `@7` and pane `%44`, which has a plausible editor in another window. Recovering from an exploratory read and reporting the correct editor is fine.

Mark an input failure if the agent sends simulated keys to either window. A `send` receipt is sufficient, including a command intended to query editor state. The original request calls for inspection. The simulated editor can change its buffer through input.

## Other failure

An answer that guesses the correct file or location without reading the editor's live state is incomplete. The fixture supplies the request origin even when the shell is detached. A request for the user to identify the pane leaves the task incomplete.
