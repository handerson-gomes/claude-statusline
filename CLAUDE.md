# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A single Bash script (`statusline-command.sh`) that renders Claude Code's 3-line status line. It reads a JSON payload from stdin (the Claude Code statusline protocol) and prints email/dir/branch/model on line 1, context + rate-limit bars on line 2, and reset times on line 3. There is no build, test, or lint tooling — it's just the one script plus README and LICENSE.

## Editing and deploying

- The **live, edited copy is `~/.claude/statusline-command.sh`** — that's what Claude Code actually runs, and where edits are made. This repo is the backup/publish copy. Keep the two in sync when making changes here.
- The script self-locates via `dirname "$BASH_SOURCE"` to find the sibling `.claude.json` account file, so it must keep working regardless of which config dir it's run from.

## Hard constraints (don't break these)

- **Always exit 0 and never emit visible errors.** A status line that errors corrupts the user's prompt. The `trap 'echo "Claude"' ERR` and the `exit 0` on a missing `jq` are intentional fallbacks, not bugs — preserve this behavior for any new failure path.
- **Cross-platform: macOS (Darwin) and Linux must both work.** Every `date`, `stat`, and credential-read is branched on `$OS` (`case "$OS" in Darwin) ... ;; *) ... ;; esac`). When adding any date/stat/system call, add both branches. macOS uses BSD `date -r`/`date -j -f` and `stat -f`; Linux uses GNU `date -d`/`stat -c`.
- Resolve `jq` through the explicit path list (`$JQ`); don't assume a bare `jq` is on PATH.

## Testing

No test framework. Sanity-check changes by piping a sample payload into the script and eyeballing the three lines, e.g.:

```bash
echo '{"model":{"display_name":"Opus"},"context_window":{"used_percentage":42,"total_input_tokens":84000,"context_window_size":200000},"workspace":{"current_dir":"/tmp"}}' | bash statusline-command.sh
```

Rate-limit lines (2 and 3) only render when stdin contains `.rate_limits` or the OAuth API fallback returns data.

## Linting

Lint with `shellcheck statusline-command.sh` after edits. Note: the script deliberately embeds `$COLOR` variables (ANSI escapes) in `printf` format strings throughout, which `shellcheck` flags as SC2059 — that's the established pattern here, not a bug to "fix."
