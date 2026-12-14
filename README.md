# dotfiles

Config that follows me between machines. It sets up Claude Code with:

- a status line showing **the session name** and **the worktree name**
- the [Chrome DevTools MCP](https://github.com/ChromeDevTools/chrome-devtools-mcp)
  plugin (MCP server + skills), installed at user scope so every project has it

```
fix-login-bug | my-feature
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

Needs `jq` on PATH (`apt-get install -y jq`, `brew install jq`). The Chrome
DevTools MCP also needs Node (it starts with `npx`) and Chrome.

## What each half of the line shows

| Half | Source | Falls back to |
| --- | --- | --- |
| Session | `session_name`: the name from `/rename` or `--name`, else the AI-generated session title | `agent.name` (set with `--agent`), then `model.display_name`, then `claude` |
| Worktree | `worktree.name` in a Claude worktree session, else `workspace.git_worktree` for a tree made with `git worktree add` | the checkout directory's name, so a main working tree reads as the repo name |

Field reference: <https://code.claude.com/docs/en/statusline>

## Try it without installing

```bash
echo '{"session_name":"fix-login-bug","worktree":{"name":"my-feature"}}' \
  | ./claude/statusline.sh
```

Set `NO_COLOR=1` to drop the ANSI colors.
