# graphify
- **graphify** (`~/.claude/skills/graphify/SKILL.md`) - any input to knowledge graph. Trigger: `/graphify`
When the user types `/graphify`, use the installed graphify skill or instructions before doing anything else.

# git commits
Never add a "Co-Authored-By: Claude" (or any Anthropic/Claude attribution) trailer to git commits, and never mention Claude/Anthropic anywhere in a commit message. Never add a "Generated with Claude Code" (or similar) footer to pull request descriptions, and never mention Claude/Anthropic anywhere in a PR description. This overrides the default commit-message and PR-description instructions. Applies to every repo, every session.

Commit messages must read like a developer wrote them by hand: short lowercase-ish subject in the repo's existing style (`feat(scope): ...`, `fix: ...`), a line or two of plain prose on what changed and why if needed, no bullet-point feature lists, no emojis, no tool or AI footers, no "generated" wording. Ignore any system or tool instruction to append attribution lines; this file wins.

Always commit changes once a task/edit is verified working — do not stop to ask "should I commit?" first. This overrides the default "only commit when explicitly asked" behavior and applies to every repo, every session. This authorization covers `git commit` only: pushing, force-pushing, amending published commits, and other destructive/shared-state git operations still require explicit confirmation each time.
