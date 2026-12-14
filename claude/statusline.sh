#!/usr/bin/env bash
# Claude Code status line: session name, worktree name, then the status of the
# branch's pull request.
#
# Claude Code pipes the session JSON to this script on stdin and renders
# stdout. Field reference:
# https://code.claude.com/docs/en/statusline

set -uo pipefail

# How long a fetched PR status counts as fresh, in seconds. Older ones are
# still shown while a background fetch replaces them.
pr_ttl="${CLAUDE_STATUSLINE_PR_TTL:-60}"
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline"

# One GraphQL call fetches everything the PR segment shows. Check counts come
# from the *CountsByState fields so a PR with hundreds of checks costs the same
# as one with three.
read -r -d '' pr_query <<'GRAPHQL'
query($owner: String!, $name: String!, $branch: String!) {
  viewer { login }
  repository(owner: $owner, name: $name) {
    pullRequests(headRefName: $branch, first: 1,
                 orderBy: {field: CREATED_AT, direction: DESC}) {
      nodes {
        number url state isDraft reviewDecision mergeable
        reviewThreads(first: 100) {
          nodes { isResolved comments(last: 1) { nodes { author { login } } } }
        }
        commits(last: 1) { nodes { commit { statusCheckRollup {
          contexts(first: 1) {
            checkRunCountsByState { state count }
            statusContextCountsByState { state count }
          }
        } } } }
      }
    }
  }
}
GRAPHQL

# Reduce the GraphQL answer to one value per line, the order fetch_pr_status
# writes and render_pr reads. No PR for the branch prints nothing.
#
#   to_reply  unresolved review threads whose last comment is someone else's:
#             the conversations waiting on you.
read -r -d '' pr_summary <<'JQ'
.data.viewer.login as $me
| .data.repository.pullRequests.nodes[0] // empty
| (.commits.nodes[0].commit.statusCheckRollup.contexts // {}) as $c
| (($c.checkRunCountsByState // []) + ($c.statusContextCountsByState // [])
   | group_by(.state)
   | map({key: .[0].state, value: (map(.count) | add)})
   | from_entries) as $n
| (if .state == "OPEN" and .isDraft then "DRAFT" else .state end),
  .number,
  .url,
  (.reviewDecision // ""),
  (.mergeable // ""),
  ([$n.FAILURE, $n.ERROR, $n.TIMED_OUT, $n.STARTUP_FAILURE, $n.CANCELLED,
    $n.ACTION_REQUIRED] | add // 0),
  ([$n.PENDING, $n.EXPECTED, $n.QUEUED, $n.IN_PROGRESS, $n.WAITING]
    | add // 0),
  ([$n.SUCCESS, $n.NEUTRAL, $n.SKIPPED, $n.COMPLETED, $n.STALE] | add // 0),
  ([.reviewThreads.nodes[]
    | select((.isResolved | not)
             and (.comments.nodes[0].author.login // "") != $me)] | length)
JQ

input=$(cat)

session=""
worktree=""
cwd=""
owner=""
repo=""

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
#   .workspace.repo the origin remote, parsed. Absent outside a git repo.
#
# jq can be on PATH yet unable to run (a wrong-arch binary, say), so trust its
# exit status rather than `command -v`, and keep its errors off the status line.
parsed=$(printf '%s' "$input" | jq -r '
    (.session_name // .agent.name // .model.display_name // ""),
    (.worktree.name // .workspace.git_worktree // ""),
    (.workspace.current_dir // .cwd // ""),
    (.workspace.repo.owner // ""),
    (.workspace.repo.name // "")' 2>/dev/null) || parsed=""

{
    IFS= read -r session
    IFS= read -r worktree
    IFS= read -r cwd
    IFS= read -r owner
    IFS= read -r repo
} <<<"$parsed"

[ -n "$session" ] || session="claude"

toplevel=$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null) || toplevel=""

if [ -z "$worktree" ]; then
    # Main working tree: name it after the checkout directory.
    if [ -n "$toplevel" ]; then
        worktree=$(basename "$toplevel")
    else
        worktree=$(basename "${cwd:-$PWD}")
    fi
fi

# --- PR status ---------------------------------------------------------------

# Write the summary for $branch to $1. Runs in the background: it takes about a
# second, and the status line must not wait on the network. Leaves the previous
# file alone when gh fails (offline, not logged in), so a stale status beats a
# blank one.
fetch_pr_status() {
    local dest="$1" response repo_args
    # -f sends a value as a string; -F would turn a branch named 1234 into a
    # number. Only -F expands {owner} and {repo}, gh's placeholders for the
    # current directory's repo, used when the session JSON didn't name one.
    if [ -n "$owner" ] && [ -n "$repo" ]; then
        repo_args=(-f owner="$owner" -f name="$repo")
    else
        repo_args=(-F owner='{owner}' -F name='{repo}')
    fi
    response=$(cd "$toplevel" && gh api graphql "${repo_args[@]}" \
        -f branch="$branch" -f query="$pr_query") || return
    { date +%s; printf '%s' "$response" | jq -r "$pr_summary"; } \
        >"$dest.$$" 2>/dev/null && mv "$dest.$$" "$dest"
    rm -f "$dest.$$"
}

# Print the PR segment from a summary file. Prints nothing when the branch has
# no PR.
render_pr() {
    local fetched state number url review mergeable failed pending passed to_reply
    {
        IFS= read -r fetched
        IFS= read -r state
        IFS= read -r number
        IFS= read -r url
        IFS= read -r review
        IFS= read -r mergeable
        IFS= read -r failed
        IFS= read -r pending
        IFS= read -r passed
        IFS= read -r to_reply
    } <"$1"
    [ -n "$number" ] || return 0

    local parts=() part segment
    case "$state" in
        DRAFT) parts+=("$(paint 2 draft)") ;;
        OPEN) parts+=("$(paint 32 'ready for review')") ;;
        MERGED) parts+=("$(paint 35 merged)") ;;
        CLOSED) parts+=("$(paint 31 closed)") ;;
    esac

    # Nothing is pending on a PR that is merged or closed.
    if [ "$state" = DRAFT ] || [ "$state" = OPEN ]; then
        case "$review" in
            APPROVED) parts+=("$(paint 32 '✓ approved')") ;;
            CHANGES_REQUESTED) parts+=("$(paint 31 '✗ changes requested')") ;;
            # A draft isn't asking for review yet, so don't nag about it.
            REVIEW_REQUIRED) [ "$state" = DRAFT ] ||
                parts+=("$(paint 33 '○ awaiting approval')") ;;
        esac

        [ "${failed:-0}" -gt 0 ] && parts+=("$(paint 31 "✗ $failed failing")")
        [ "${pending:-0}" -gt 0 ] && parts+=("$(paint 33 "● $pending running")")
        if [ "${failed:-0}" -eq 0 ] && [ "${pending:-0}" -eq 0 ] &&
            [ "${passed:-0}" -gt 0 ]; then
            parts+=("$(paint 32 '✓ checks')")
        fi

        [ "${to_reply:-0}" -gt 0 ] && parts+=("$(paint 33 "↩ $to_reply to reply")")

        [ "$mergeable" = CONFLICTING ] && parts+=("$(paint 31 '⚠ conflicts')")
    fi

    local number_label="#$number"
    if [ -z "${NO_COLOR:-}" ] && [ -n "$url" ]; then
        # OSC 8: Cmd/Ctrl+click the number to open the PR.
        number_label=$'\033]8;;'"$url"$'\033\\'"#$number"$'\033]8;;\033\\'
    fi

    segment="$number_label"
    for part in "${parts[@]}"; do
        if [ "$segment" = "$number_label" ]; then
            segment="$segment $part"
        else
            segment="$segment $(paint 2 '·') $part"
        fi
    done
    printf '%s' "$segment"
}

# paint SGR TEXT: TEXT in the given color, unless NO_COLOR is set.
paint() {
    if [ -n "${NO_COLOR:-}" ]; then
        printf '%s' "$2"
    else
        printf '\033[%sm%s\033[0m' "$1" "$2"
    fi
}

pr_segment=""
branch=""
if [ "${CLAUDE_STATUSLINE_PR:-1}" != 0 ] && [ -n "$toplevel" ] &&
    command -v gh >/dev/null 2>&1; then
    branch=$(git -C "$toplevel" symbolic-ref --short -q HEAD 2>/dev/null) || branch=""
    default_branch=$(git -C "$toplevel" symbolic-ref --short -q \
        refs/remotes/origin/HEAD 2>/dev/null) || default_branch=""
    default_branch="${default_branch#origin/}"
    case "$branch" in
        # Detached HEAD, or the default branch: there is no PR to show.
        "" | "${default_branch:-main}" | main | master) branch="" ;;
    esac
fi

if [ -n "$branch" ]; then
    # cksum is POSIX, so this works the same on macOS and Linux.
    key=$(printf '%s\n%s' "$toplevel" "$branch" | cksum | cut -d' ' -f1)
    cache="$cache_dir/pr-$key"
    now=$(date +%s)
    fetched=0
    [ -f "$cache" ] && { IFS= read -r fetched <"$cache" || fetched=0; }

    if [ $((now - ${fetched:-0})) -ge "$pr_ttl" ]; then
        mkdir -p "$cache_dir"
        # Stamp the cache as fresh before fetching, so the next few renders
        # don't each start a fetch of their own while this one runs.
        if [ -f "$cache" ]; then
            { echo "$now"; tail -n +2 "$cache"; } >"$cache.$$" && mv "$cache.$$" "$cache"
        else
            echo "$now" >"$cache"
        fi
        (fetch_pr_status "$cache" </dev/null >/dev/null 2>&1 &)
    fi

    pr_segment=$(render_pr "$cache" 2>/dev/null) || pr_segment=""
fi

# --- Output ------------------------------------------------------------------

line="$(paint 36 "$session") $(paint 2 '|') $(paint 32 "$worktree")"
[ -n "$pr_segment" ] && line="$line $(paint 2 '|') $pr_segment"
printf '%s\n' "$line"
