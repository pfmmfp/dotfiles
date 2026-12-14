# dotfiles

Config that follows me between machines. It sets up Claude Code with:

- a status line showing **the session name**, **the worktree name** and **the
  status of the branch's pull request**
- the [Chrome DevTools MCP](https://github.com/ChromeDevTools/chrome-devtools-mcp)
  plugin (MCP server + skills), installed at user scope so every project has it

```
fix-login-bug | my-feature | #123 ready for review · ✗ changes requested · ✗ 2 failing · ↩ 3 to reply
```

## Install

```bash
git clone https://github.com/pfmmfp/dotfiles.git ~/dotfiles && ~/dotfiles/install.sh
```

Any tool that follows the [dotfiles convention](https://dotfiles.github.io/)
picks this repo up on its own: they clone it and run the first bootstrap script
they recognise, and `install.sh` is the first name on that list. Point one at
this repo's URL and it does the rest.

`install.sh` symlinks `claude/statusline.sh` into `~/.claude/` and merges a
`statusLine` key into `~/.claude/settings.json`, leaving every other setting
alone. It backs up anything it would otherwise overwrite and is safe to re-run,
which is also how you update after pulling.

It then installs each plugin listed in `plugins=(...)` in `install.sh`: it adds
the plugin's marketplace (or refreshes it if it's already there) and runs
`claude plugin install --scope user`. A plugin that fails to install prints a
warning without stopping the rest. If `claude` isn't on PATH yet, this step is
skipped; re-run `install.sh` after installing Claude Code. To add another
plugin, append `"<marketplace source> <plugin>@<marketplace>"` to that list.

Needs `jq` on PATH (`apt-get install -y jq`, `brew install jq`). The PR status
needs the [GitHub CLI](https://cli.github.com) logged in (`gh auth login`);
without it the line leaves that part out. The Chrome
DevTools MCP also needs Node (it starts with `npx`) and Chrome.

## What each part of the line shows

| Part | Source | Falls back to |
| --- | --- | --- |
| Session | `session_name`: the name from `/rename` or `--name`, else the AI-generated session title | `agent.name` (set with `--agent`), then `model.display_name`, then `claude` |
| Worktree | `worktree.name` in a Claude worktree session, else `workspace.git_worktree` for a tree made with `git worktree add` | the checkout directory's name, so a main working tree reads as the repo name |
| PR status | the GitHub PR whose head is the current branch, from one `gh api graphql` call | left out on the default branch, a detached HEAD, a branch with no PR, or without `gh` |

Field reference: <https://code.claude.com/docs/en/statusline>

### PR status

The PR number links to the PR (Cmd/Ctrl+click). Then, in order:

| Shows | Means |
| --- | --- |
| `draft` / `ready for review` / `merged` / `closed` | the PR's state. A merged or closed PR shows nothing else. |
| `✓ approved` / `✗ changes requested` / `○ awaiting approval` | the review decision. `awaiting approval` is left out on drafts. |
| `✗ 2 failing` / `● 4 running` / `✓ checks` | check runs and commit statuses on the head commit. Failed, cancelled and timed-out count as failing. |
| `↩ 3 to reply` | unresolved review threads whose last comment isn't yours: the conversations waiting on you. |
| `⚠ conflicts` | the PR can't merge cleanly into its base. |

Fetching takes about a second, so the status line never waits for it: it shows
the last status it fetched and, once that is more than 60 seconds old, fetches a
new one in the background. `install.sh` sets `refreshInterval` so the new status
appears within 20 seconds even when the session is idle. Fetched statuses live
in `~/.cache/claude-statusline/` (or `$XDG_CACHE_HOME`), one file per repo and
branch.

| Variable | Default | Effect |
| --- | --- | --- |
| `CLAUDE_STATUSLINE_PR` | `1` | `0` turns the PR status off. |
| `CLAUDE_STATUSLINE_PR_TTL` | `60` | seconds before a fetched status is refreshed. |

## Try it without installing

```bash
echo '{"session_name":"fix-login-bug","worktree":{"name":"my-feature"}}' \
  | ./claude/statusline.sh
```

Set `NO_COLOR=1` to drop the ANSI colors.
