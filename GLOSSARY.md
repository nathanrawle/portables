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
