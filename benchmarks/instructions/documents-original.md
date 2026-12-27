## Subagents

- Prefer parallel subagents when work naturally divides into independent tasks, such as exploring separate components of a large codebase or implementing independent parts of a larger change.
- Avoid delegation where coordination costs outweigh the benefit.
- Subagents must use at least one reasoning effort level below their parent. If the parent is already at the lowest effort, use the next less powerful model at high reasoning effort.
- Wait for delegated work to complete. Reuse existing agents for related follow-up work.
