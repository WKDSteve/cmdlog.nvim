# Working notes for Claude sessions

General working rules come from the user's global `~/.claude/CLAUDE.md`; this file only adds what a session in this
repository must not miss.

## Git

- In a cloud session (`CLAUDE_CODE_REMOTE` is set) never push to `main`; push only to your own `claude/...` branch. A
  local session lands that branch by rebase, and the device key signs the commits while doing so. Pushing straight to
  `main` is for local sessions only.
- Commits are signed and carry no Claude co-author trailer.
