# dotfiles

Config that follows me between Coder workspaces. Right now it does exactly one
thing: a Claude Code status line showing **the agent name** and **the worktree
name**.

```
security-reviewer | my-feature
```

## Install

In a workspace:

```bash
coder dotfiles -y https://github.com/pfmmfp/dotfiles.git
```

Coder clones to `~/.config/coderv2/dotfiles` and runs `install.sh` because of
its name. Run the same command again to pull the latest commit and re-apply.

To run it by hand instead:

```bash
git clone https://github.com/pfmmfp/dotfiles.git ~/dotfiles && ~/dotfiles/install.sh
```

`install.sh` symlinks `claude/statusline.sh` into `~/.claude/` and merges a
`statusLine` key into `~/.claude/settings.json`, leaving every other setting
alone. It backs up anything it would otherwise overwrite and is safe to re-run.

Needs `jq` on PATH (`apt-get install -y jq`).

## What each half of the line shows

| Half | Source | Falls back to |
| --- | --- | --- |
| Agent | `agent.name`, set only with `--agent` or configured agent settings | `model.display_name`, then `claude` |
| Worktree | `worktree.name` in a Claude worktree session, else `workspace.git_worktree` for a tree made with `git worktree add` | the checkout directory's name, so the main tree reads `quizlet-web` |

Field reference: <https://code.claude.com/docs/en/statusline>

## Try it without installing

```bash
echo '{"agent":{"name":"security-reviewer"},"worktree":{"name":"my-feature"}}' \
  | ./claude/statusline.sh
```

Set `NO_COLOR=1` to drop the ANSI colors.
