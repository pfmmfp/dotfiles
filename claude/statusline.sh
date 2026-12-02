#!/usr/bin/env bash
# Claude Code status line: session name, then worktree name.
#
# Claude Code pipes the session JSON to this script on stdin and renders the
# first line of stdout. Field reference:
# https://code.claude.com/docs/en/statusline

set -uo pipefail

input=$(cat)

session=""
worktree=""
cwd=""

# One jq call for every field, one value per line. Tab-delimiting looks tempting,
# but a tab is an IFS whitespace character, so `read` folds an empty middle field
# into its neighbour.
#
#   .session_name   the name from /rename or --name, else the AI-generated
#                   session title; absent until the session has either.
#   .agent.name     set only with --agent or configured agent settings.
#   .model.display_name  last resort: that is who you are talking to.
#   .worktree.name  a Claude worktree session.
#   .git_worktree   any tree made with `git worktree add`.
# The last two are both absent in a repo's main working tree.
#
# jq can be on PATH yet unable to run (a wrong-arch binary, say), so trust its
# exit status rather than `command -v`, and keep its errors off the status line.
parsed=$(printf '%s' "$input" | jq -r '
    (.session_name // .agent.name // .model.display_name // ""),
    (.worktree.name // .workspace.git_worktree // ""),
    (.workspace.current_dir // .cwd // "")' 2>/dev/null) || parsed=""

{
    IFS= read -r session
    IFS= read -r worktree
    IFS= read -r cwd
} <<<"$parsed"

[ -n "$session" ] || session="claude"

if [ -z "$worktree" ]; then
    # Main working tree: name it after the checkout directory.
    toplevel=$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null) || toplevel=""
    if [ -n "$toplevel" ]; then
        worktree=$(basename "$toplevel")
    else
        worktree=$(basename "${cwd:-$PWD}")
    fi
fi

if [ -n "${NO_COLOR:-}" ]; then
    printf '%s | %s\n' "$session" "$worktree"
else
    printf '\033[36m%s\033[0m \033[2m|\033[0m \033[32m%s\033[0m\n' "$session" "$worktree"
fi
