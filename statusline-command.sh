#!/bin/bash
# Claude Code statusline — highline instance
# Location: /Users/hgomes/.claude/statusline-command.sh
#
# Line 1: email  ·  dir (basename)  ·  git branch  ·  model  ·  thinking
# Line 2: ctx bar + %  ·  5h limit bar + %  ·  weekly limit bar + %
# Line 3: 5h resets at <time>  ·  weekly resets at <date time>
#
# Data sources:
#   - Lines 1-2: JSON stdin from Claude Code
#   - Rate limits: stdin .rate_limits (live) with OAuth API fallback

# ─── OS detection ────────────────────────────────────────────────────
OS=$(uname -s)

# ─── Self-location (portable across config dirs) ─────────────────────
# Each config dir ships its own copy of this script, so dirname "$0" is
# the config dir — used to find the sibling .claude.json account file.
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)

# ─── Dependency check ────────────────────────────────────────────────
JQ=""
case "$OS" in
    Darwin) jq_paths="/opt/homebrew/bin/jq /usr/local/bin/jq /usr/bin/jq" ;;
    *)      jq_paths="/usr/bin/jq /usr/local/bin/jq /snap/bin/jq" ;;
esac
for p in $jq_paths; do
    [ -x "$p" ] && JQ="$p" && break
done
[ -z "$JQ" ] && JQ=$(command -v jq 2>/dev/null || true)
if [ -z "$JQ" ]; then
    echo "jq not found"
    exit 0
fi

trap 'echo "Claude"' ERR

# ─── Platform helpers ────────────────────────────────────────────────
get_file_mtime() {
    case "$OS" in
        Darwin) stat -f %m "$1" 2>/dev/null || echo 0 ;;
        *)      stat -c %Y "$1" 2>/dev/null || echo 0 ;;
    esac
}

get_oauth_credentials() {
    case "$OS" in
        Darwin) security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null ;;
        *)      cat "$HOME/.claude/.credentials.json" 2>/dev/null ;;
    esac
}

# Format Unix epoch seconds to "10:20pm"
format_epoch_time() {
    local epoch="$1"
    [ -z "$epoch" ] || [ "$epoch" = "null" ] || [ "$epoch" = "0" ] && { echo "?"; return; }
    local out
    case "$OS" in
        Darwin) out=$(date -r "$epoch" "+%I:%M%p" 2>/dev/null) ;;
        *)      out=$(date -d "@$epoch" "+%I:%M%p" 2>/dev/null) ;;
    esac
    [ -z "$out" ] && { echo "?"; return; }
    echo "$out" | sed -E 's/AM/am/g; s/PM/pm/g; s/^0//'
}

# Format Unix epoch seconds to "May 15 at 5pm"
format_epoch_date() {
    local epoch="$1"
    [ -z "$epoch" ] || [ "$epoch" = "null" ] || [ "$epoch" = "0" ] && { echo "?"; return; }
    local out
    case "$OS" in
        Darwin) out=$(date -r "$epoch" "+%b %-d at %I:%M%p" 2>/dev/null) ;;
        *)      out=$(date -d "@$epoch" "+%b %-d at %I:%M%p" 2>/dev/null) ;;
    esac
    [ -z "$out" ] && { echo "?"; return; }
    echo "$out" | sed -E 's/AM/am/g; s/PM/pm/g; s/:00(am|pm)/\1/'
}

# Parse ISO 8601 UTC timestamp to Unix epoch (for OAuth API response)
iso_to_epoch() {
    local t="$1"
    [ -z "$t" ] || [ "$t" = "null" ] && { echo 0; return; }
    local clean
    clean=$(echo "$t" | sed -E 's/\.[0-9]+//; s/(\+|-)[0-9:]+$//; s/Z$//')
    case "$OS" in
        Darwin) TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%S" "$clean" "+%s" 2>/dev/null || echo 0 ;;
        *)      date -d "${clean}Z" "+%s" 2>/dev/null || echo 0 ;;
    esac
}

# ─── ANSI Colors ──────────────────────────────────────────────────────
BLUE='\033[38;2;0;153;255m'
ORANGE='\033[38;2;255;176;85m'
GREEN='\033[38;2;0;160;0m'
CYAN='\033[38;2;46;149;153m'
RED='\033[38;2;255;85;85m'
YELLOW='\033[38;2;230;200;0m'
PURPLE='\033[38;2;180;120;255m'
DIM='\033[2m'
RESET='\033[0m'

# ─── Read stdin ───────────────────────────────────────────────────────
input=$(cat)

# ─── Extract core values ──────────────────────────────────────────────
model=$(echo "$input" | $JQ -r '.model.display_name // "Unknown"')
used_pct=$(echo "$input" | $JQ -r '.context_window.used_percentage // 0')
cwd=$(echo "$input" | $JQ -r '.workspace.current_dir // .cwd // ""')
[ -z "$cwd" ] && cwd="$PWD"
dir_name=$(basename "$cwd")

# ─── Thinking mode ────────────────────────────────────────────────────
# Prefer live stdin .thinking.enabled, fall back to settings.json
thinking_on=$(echo "$input" | $JQ -r '.thinking.enabled // empty' 2>/dev/null)
if [ -z "$thinking_on" ]; then
    CFG="$HOME/.claude/settings.json"
    [ -f "$CFG" ] && thinking_on=$($JQ -r '.alwaysThinkingEnabled // false' "$CFG" 2>/dev/null)
fi
if [ "$thinking_on" = "true" ]; then
    thinking_label="${ORANGE}On${RESET}"
else
    thinking_label="${DIM}Off${RESET}"
fi

# ─── Git branch (skip optional locks) ────────────────────────────────
git_branch=""
if git -C "$cwd" --no-optional-locks rev-parse --is-inside-work-tree &>/dev/null 2>&1; then
    git_branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
        || git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null || echo "")
fi

# ─── Helper: Build colored progress bar ──────────────────────────────
# build_bar <percent> [context|usage]
build_bar() {
    local pct=${1%.*}
    pct=${pct:-0}
    local width=8 mode=${2:-usage}
    local filled=$(( pct * width / 100 ))
    local empty=$(( width - filled ))
    [ $filled -gt $width ] && filled=$width && empty=0
    [ $filled -lt 0 ]      && filled=0      && empty=$width

    local c="${GREEN}"
    if [ "$mode" = "context" ]; then
        [ "$pct" -ge 75 ] 2>/dev/null && c="${RED}"
        [ "$pct" -ge 40 ] 2>/dev/null && [ "$pct" -lt 75 ] 2>/dev/null && c="${YELLOW}"
    else
        [ "$pct" -ge 90 ] 2>/dev/null && c="${RED}"
        [ "$pct" -ge 70 ] 2>/dev/null && [ "$pct" -lt 90 ] 2>/dev/null && c="${YELLOW}"
        [ "$pct" -ge 50 ] 2>/dev/null && [ "$pct" -lt 70 ] 2>/dev/null && c="${ORANGE}"
    fi

    local bar="" i
    for ((i=0; i<filled; i++)); do bar+="●"; done
    for ((i=0; i<empty;  i++)); do bar+="○"; done
    printf "${c}%s${RESET}" "$bar"
}

# ─── Context bar setup ────────────────────────────────────────────────
ctx_bar=$(build_bar "${used_pct%.*}" context)
pct_int=${used_pct%.*}; pct_int=${pct_int:-0}
pct_color="${GREEN}"
[ "$pct_int" -ge 75 ] 2>/dev/null && pct_color="${RED}"
[ "$pct_int" -ge 40 ] 2>/dev/null && [ "$pct_int" -lt 75 ] 2>/dev/null && pct_color="${YELLOW}"

# ─── Context token counts (used / total) ─────────────────────────────
ctx_used_tokens=$(echo "$input" | $JQ -r '.context_window.total_input_tokens // empty')
ctx_total_tokens=$(echo "$input" | $JQ -r '.context_window.context_window_size // empty')

fmt_k() {
    local n="$1"
    if [ -z "$n" ] || [ "$n" = "null" ]; then echo "?"; return; fi
    local k=$(( n / 1000 ))
    if [ "$k" -ge 1 ]; then
        echo "${k}k"
    else
        echo "$n"
    fi
}

ctx_size_label=""
if [ -n "$ctx_used_tokens" ] && [ -n "$ctx_total_tokens" ]; then
    ctx_size_label="$(fmt_k "$ctx_used_tokens")/$(fmt_k "$ctx_total_tokens") "
elif [ -n "$ctx_used_tokens" ]; then
    ctx_size_label="$(fmt_k "$ctx_used_tokens") "
fi

# ─── Rate limits: stdin .rate_limits first, OAuth API fallback ────────
five_pct=""
five_resets_epoch=""
week_pct=""
week_resets_epoch=""

five_pct=$(echo "$input" | $JQ -r '.rate_limits.five_hour.used_percentage // empty' 2>/dev/null)
five_resets_epoch=$(echo "$input" | $JQ -r '.rate_limits.five_hour.resets_at // empty' 2>/dev/null)
week_pct=$(echo "$input" | $JQ -r '.rate_limits.seven_day.used_percentage // empty' 2>/dev/null)
week_resets_epoch=$(echo "$input" | $JQ -r '.rate_limits.seven_day.resets_at // empty' 2>/dev/null)

# If stdin lacks rate_limits, try the OAuth API (cached 300s)
if [ -z "$five_pct" ]; then
    CACHE="/tmp/claude-hl-usage-cache.json"
    TTL=300

    cache_ok() {
        [ -f "$CACHE" ] || return 1
        local age=$(( $(date +%s) - $(get_file_mtime "$CACHE") ))
        [ $age -lt $TTL ]
    }

    fetch_usage() {
        local creds tok exp_ms now_ms resp
        creds=$(get_oauth_credentials) || return 1
        [ -z "$creds" ] && return 1
        tok=$(echo "$creds" | $JQ -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
        [ -z "$tok" ] && return 1
        exp_ms=$(echo "$creds" | $JQ -r '.claudeAiOauth.expiresAt // 0' 2>/dev/null)
        now_ms=$(( $(date +%s) * 1000 ))
        [ "$exp_ms" -gt 0 ] 2>/dev/null && [ "$now_ms" -ge "$exp_ms" ] 2>/dev/null && return 1
        resp=$(curl -s -m 5 \
            -H "Authorization: Bearer $tok" \
            -H "anthropic-beta: oauth-2025-04-20" \
            "https://api.anthropic.com/api/oauth/usage" 2>/dev/null)
        if echo "$resp" | $JQ -e '.five_hour' &>/dev/null; then
            echo "$resp" > "$CACHE"
            return 0
        fi
        return 1
    }

    api_usage=""
    if cache_ok; then
        api_usage=$(cat "$CACHE")
    elif fetch_usage; then
        api_usage=$(cat "$CACHE")
    fi

    if [ -n "$api_usage" ] && echo "$api_usage" | $JQ -e '.five_hour' &>/dev/null; then
        five_pct=$(echo "$api_usage" | $JQ -r '.five_hour.utilization // empty')
        five_iso=$(echo "$api_usage" | $JQ -r '.five_hour.resets_at // empty')
        week_pct=$(echo "$api_usage" | $JQ -r '.seven_day.utilization // empty')
        week_iso=$(echo "$api_usage" | $JQ -r '.seven_day.resets_at // empty')
        [ -n "$five_iso" ] && five_resets_epoch=$(iso_to_epoch "$five_iso")
        [ -n "$week_iso" ] && week_resets_epoch=$(iso_to_epoch "$week_iso")
    fi
fi

# ─── Logged-in account (email · org) ─────────────────────────────────
# Read .oauthAccount from .claude.json. Account file: prefer
# $CLAUDE_CONFIG_DIR, then this script's own dir (each config dir ships
# its own statusline copy), then home root — keeps this script portable.
CLAUDE_JSON=""
for candidate in \
    "${CLAUDE_CONFIG_DIR:+$CLAUDE_CONFIG_DIR/.claude.json}" \
    "${SCRIPT_DIR:+$SCRIPT_DIR/.claude.json}" \
    "$HOME/.claude.json"; do
    [ -n "$candidate" ] && [ -f "$candidate" ] && { CLAUDE_JSON="$candidate"; break; }
done
EMAIL=""
ORG=""
if [ -f "$CLAUDE_JSON" ]; then
    EMAIL=$($JQ -r '.oauthAccount.emailAddress // empty' "$CLAUDE_JSON" 2>/dev/null)
    ORG=$($JQ -r '.oauthAccount.organizationName // empty' "$CLAUDE_JSON" 2>/dev/null)
fi
[ -z "$EMAIL" ] && EMAIL="Claude"
org_label=""
[ -n "$ORG" ] && [ "$ORG" != "$EMAIL" ] && [ "$ORG" != "${EMAIL}'s Organization" ] \
    && org_label="  ${DIM}·${RESET}  ${CYAN}${ORG}${RESET}"

# ─── LINE 1: email · org · dir · branch · model · thinking ───────────
if [ -n "$git_branch" ]; then
    printf "${DIM}%s${RESET}%b  ${DIM}·${RESET}  ${GREEN}%s${RESET}  ${PURPLE}%s${RESET}  ${DIM}·${RESET}  ${BLUE}%s${RESET}  ${DIM}·${RESET}  thinking: %b\n" \
        "$EMAIL" "$org_label" "$dir_name" "$git_branch" "$model" "$thinking_label"
else
    printf "${DIM}%s${RESET}%b  ${DIM}·${RESET}  ${GREEN}%s${RESET}  ${DIM}·${RESET}  ${BLUE}%s${RESET}  ${DIM}·${RESET}  thinking: %b\n" \
        "$EMAIL" "$org_label" "$dir_name" "$model" "$thinking_label"
fi

# ─── LINE 2: ctx bar · 5h bar · weekly bar ───────────────────────────
if [ -n "$five_pct" ] && [ -n "$week_pct" ]; then
    five_bar=$(build_bar "${five_pct%.*}")
    week_bar=$(build_bar "${week_pct%.*}")
    forecast_str=""
    if [ -n "$week_resets_epoch" ] && [ "$week_resets_epoch" -gt 0 ] 2>/dev/null; then
        # Count remaining business days (Mon-Fri) from today through reset
        case "$OS" in
            Darwin) today_midnight=$(date -j -f "%Y-%m-%d %H:%M:%S" "$(date '+%Y-%m-%d') 00:00:00" "+%s" 2>/dev/null) ;;
            *)      today_midnight=$(date -d "$(date +%Y-%m-%d)" "+%s" 2>/dev/null) ;;
        esac
        biz_days_left=0
        cur=${today_midnight:-0}
        while [ "$cur" -gt 0 ] && [ "$cur" -lt "$week_resets_epoch" ]; do
            case "$OS" in
                Darwin) dow=$(date -r "$cur" "+%u" 2>/dev/null) ;;
                *)      dow=$(date -d "@$cur" "+%u" 2>/dev/null) ;;
            esac
            [ "${dow:-6}" -le 5 ] && biz_days_left=$(( biz_days_left + 1 ))
            cur=$(( cur + 86400 ))
        done
        if [ "$biz_days_left" -gt 0 ]; then
            # Consumption pace = standard daily allocation (100% / 5 business
            # days = 20%/day) divided by the budget you can still afford per
            # remaining day (remaining / business days left).
            #   pace = (100/5) / ((100 - used) / business_days_left)
            # pace < 1  → under the daily allocation (ahead)  → green
            # pace = 1  → exactly on the daily allocation
            # pace > 1  → over the daily allocation (behind)  → amber/red
            pace=$(awk "BEGIN {
                rem = 100 - $week_pct;
                if (rem <= 0) { printf \"99.00\"; }
                else { printf \"%.2f\", (100 / 5) / (rem / $biz_days_left); }
            }")
            over1=$(awk "BEGIN { print ($pace > 1.0) ? 1 : 0 }")
            over13=$(awk "BEGIN { print ($pace > 1.3) ? 1 : 0 }")
            pace_color="${GREEN}"
            if [ "$over13" = "1" ]; then
                pace_color="${RED}"
            elif [ "$over1" = "1" ]; then
                pace_color="${ORANGE}"
            fi
            forecast_str=$(printf "${DIM} · ${biz_days_left}d left · ${RESET}${pace_color}${pace}x${RESET}${DIM} pace${RESET}")
        fi
    fi
    printf "${DIM}ctx:${RESET} %b ${DIM}%s${RESET}${pct_color}%.0f%%${RESET}  ${DIM}·${RESET}  ${DIM}5h:${RESET} %b ${CYAN}%.0f%%${RESET}  ${DIM}·${RESET}  ${DIM}weekly:${RESET} %b ${CYAN}%.0f%%%b\n" \
        "$ctx_bar" "$ctx_size_label" "$used_pct" \
        "$five_bar" "$five_pct" \
        "$week_bar" "$week_pct" "$forecast_str"
elif [ -n "$five_pct" ]; then
    five_bar=$(build_bar "${five_pct%.*}")
    printf "${DIM}ctx:${RESET} %b ${DIM}%s${RESET}${pct_color}%.0f%%${RESET}  ${DIM}·${RESET}  ${DIM}5h:${RESET} %b ${CYAN}%.0f%%${RESET}\n" \
        "$ctx_bar" "$ctx_size_label" "$used_pct" \
        "$five_bar" "$five_pct"
else
    printf "${DIM}ctx:${RESET} %b ${DIM}%s${RESET}${pct_color}%.0f%%${RESET}\n" \
        "$ctx_bar" "$ctx_size_label" "$used_pct"
fi

# ─── LINE 3: reset times (only when rate limit data is available) ─────
if [ -n "$five_resets_epoch" ] || [ -n "$week_resets_epoch" ]; then
    five_rst="${DIM}?${RESET}"
    week_rst="${DIM}?${RESET}"
    [ -n "$five_resets_epoch" ] && five_rst="${CYAN}$(format_epoch_time "$five_resets_epoch")${RESET}"
    [ -n "$week_resets_epoch" ] && week_rst="${CYAN}$(format_epoch_date "$week_resets_epoch")${RESET}"
    printf "${DIM}5h resets:${RESET} %b  ${DIM}·${RESET}  ${DIM}weekly resets:${RESET} %b\n" \
        "$five_rst" "$week_rst"
fi
