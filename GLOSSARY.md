# Portables

These terms describe how users track work across concurrent agents.

## Language

**Attention queue**:
The collection of outstanding **attention items** across live agents.
_Avoid_: Notification history, activity feed

**Attention item**:
An agent's latest outstanding request or result. Each agent has at most one item.
_Avoid_: Event, task

**Needs input**:
The category for an **attention item** where an agent is waiting for a permission decision or an answer.
_Avoid_: Blocked, unread

**Ready for review**:
The category for an **attention item** where an agent has finished a turn and its response awaits review. The underlying task may still be unfinished.
_Avoid_: Done, succeeded

**Acknowledged request**:
A **Needs input** request the user has seen but has yet to answer.
_Avoid_: Resolved request, answered request

**Deliberate visit**:
An intentional choice to view a particular agent. Simply having the agent visible does not count.
_Avoid_: Focus change, visibility

**Navigation cycle**:
A pass through outstanding **attention items** before revisiting any of them. Each view of the shared queue tracks its own progress.
_Avoid_: Queue lifetime

**Deferral**:
A decision to revisit an **attention item** after the other outstanding agents. The item still counts toward the queue total.
_Avoid_: Snooze, dismissal

**Dismissal**:
A decision to remove the current **attention item** without answering it or silencing future requests from the agent.
_Avoid_: Resolution, mute
