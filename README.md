# claude-statusline

A custom [status line](https://docs.claude.com/en/docs/claude-code/statusline) for [Claude Code](https://claude.com/claude-code). `statusline-command.sh` reads the JSON payload Claude Code pipes to it on stdin and prints a compact, color-coded three-line summary of your session: who you are, where you are, how much context you've used, and how close you are to your usage limits.

## Sample output

![claude-statusline rendered in a terminal](docs/statusline.png)

The same output without color:

```
handerson.gomes@gmail.com  ·  claude-statusline  main  ·  Opus 4.8  ·  thinking: On
ctx: ○○○○○○○○ 48k/1000k 5%  ·  5h: ○○○○○○○○ 12%  ·  weekly: ●○○○○○○○ 19% · 2d left · 0.49x pace
5h resets: 2:00pm  ·  weekly resets: Jul 1 at 07pm
```

> The `▶▶ auto mode on` line in the screenshot is Claude Code's own UI, not part of this status line.

## What each line shows

**Line 1 — identity & session**
- **Email** (and organization, if you belong to one) of the logged-in account
- **Directory** — basename of the current working directory
- **Git branch** — current branch, or short commit hash on a detached HEAD (omitted outside a repo)
- **Model** — active model's display name
- **Thinking** — whether extended thinking is on or off

**Line 2 — usage bars** (8-segment `●`/`○` bars, colored by how full they are)
- **ctx** — context window used, shown as `used/total` tokens and a percentage
- **5h** — rolling 5-hour rate-limit utilization
- **weekly** — 7-day rate-limit utilization, plus a forecast: business days left until reset and a **pace** multiplier (`<1x` you're under the daily allocation, `>1x` you're burning through it faster than the weekly budget allows)

**Line 3 — reset times** (shown only when rate-limit data is available)
- When the 5-hour window resets, and when the weekly window resets

### Colors

Bars and percentages shift color as they fill, so problems stand out at a glance:
- **Context:** green → yellow (≥40%) → red (≥75%)
- **5h / weekly:** green → orange (≥50%) → yellow (≥70%) → red (≥90%)
- **Pace:** green → orange (>1x) → red (>1.3x)

## Data sources

- **Identity, directory, model, thinking, context** come from the JSON Claude Code sends on stdin.
- **Rate limits** come from `.rate_limits` in that JSON when present. If it's missing, the script falls back to the Claude OAuth usage API (`/api/oauth/usage`), using your local Claude Code credentials, and caches the result in `/tmp` for 5 minutes.
- **Account email/org** are read from `.claude.json` (`$CLAUDE_CONFIG_DIR`, then the script's own directory, then `$HOME`).

## Requirements

- **Bash** and **`jq`** (the only hard dependency; the script exits quietly if `jq` is missing).
- **macOS or Linux** — date, file-stat, and credential lookups are branched per-OS, so both are supported.
- Optional: `curl` and a logged-in Claude Code session, used only for the OAuth rate-limit fallback.

## Installation

### Option 1 — use the `/statusline` command (recommended)

Claude Code has a built-in `/statusline` command that generates and wires up a status line script for you. You can use it to install this one in a single step.

Inside a Claude Code session, run:

```
/statusline use the script at ~/path/to/claude-statusline/statusline-command.sh
```

Claude Code copies the script, makes it executable, and updates `~/.claude/settings.json` automatically. Changes take effect on the next interaction.

You can also use `/statusline` later to tweak what's displayed (described further below), or remove the status line entirely:

```
/statusline delete
```

### Option 2 — manual

Copy the script to your Claude config directory and point your settings at it:

```bash
cp statusline-command.sh ~/.claude/statusline-command.sh
chmod +x ~/.claude/statusline-command.sh
```

Then add it to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/statusline-command.sh"
  }
}
```

## Updating

The `/statusline` command also works for updates. Describe what you want changed in natural language and Claude Code will rewrite the script and reload the config:

```
/statusline also show the organization name next to the email
/statusline remove the thinking indicator from line 1
```

If you prefer to edit the script directly, the live copy is `~/.claude/statusline-command.sh` — changes there take effect immediately without touching settings.

## Try it

You can render the status line without Claude Code by piping it a sample payload:

```bash
echo '{
  "model": {"display_name": "Opus 4.8"},
  "context_window": {"used_percentage": 5, "total_input_tokens": 48000, "context_window_size": 1000000},
  "workspace": {"current_dir": "'"$PWD"'"},
  "thinking": {"enabled": true},
  "rate_limits": {
    "five_hour": {"used_percentage": 12, "resets_at": 0},
    "seven_day": {"used_percentage": 19, "resets_at": 0}
  }
}' | bash statusline-command.sh
```
