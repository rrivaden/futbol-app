---
inclusion: always
---

# Git remote and publishing

- The project's GitHub repository is `https://github.com/rrivaden/futbol-app`, a private personal repository. It is the remote `origin`; the branch `main` tracks `origin/main`.
- The repository must stay self-contained: everything needed to rebuild the project and its Kiro context (`.kiro/specs/`, `.kiro/steering/`, scripts, docs) is committed. `docs/setup.md` describes how to restore a machine.
- "Push the latest code" means: commit all uncommitted work, including the `.kiro/` folders, then push `main` to `origin`. Keep build output, dependency folders, logs, `.worktrees/`, agent workflow files in `.agents/` (a few older reports there are tracked on purpose) and the Garmin developer key (`developer_key.*`) out of Git; `.gitignore` covers them.
- Because the repository is private and personal, no scan for internal or sensitive content is needed before pushing. Still never commit credentials or signing keys.
- Push over HTTPS non-interactively: `GIT_TERMINAL_PROMPT=0 git push`. Do not switch the remote to SSH and do not rely on the `gh` CLI; they may not be set up on the build machine. Never force-push `main`.
