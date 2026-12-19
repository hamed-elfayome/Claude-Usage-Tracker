import Foundation

/// Service for managing Claude Code statusline configuration.
/// This service handles installation, configuration, and management of the statusline feature
/// for Claude Code terminal integration.
class StatuslineService {
    static let shared = StatuslineService()

    private init() {}

    // MARK: - Embedded Scripts

    /// Swift script that fetches Claude usage data from the API.
    /// Installed to ~/.claude/fetch-claude-usage.swift and executed by the bash statusline script.
    /// The session key and organization ID are injected into this script when statusline is enabled.
    private func generateSwiftScript(cookieHeader: String, organizationId: String) -> String {
        return """
#!/usr/bin/env swift

import Foundation
func readCookieHeader() -> String? {
    // Cookie header (sessionKey + Cloudflare clearance cookies) injected by Claude Usage app.
    // claude.ai rejects bare-sessionKey requests, so the app's current clearance
    // cookies ride along; they refresh whenever the statusline is reinstalled.
    let injectedHeader = "\(cookieHeader)"
    let trimmedHeader = injectedHeader.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmedHeader.isEmpty ? nil : trimmedHeader
}
func readOrganizationId() -> String? {
    // Organization ID injected from settings by Claude Usage app
    let injectedOrgId = "\(organizationId)"
    let trimmedOrgId = injectedOrgId.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmedOrgId.isEmpty ? nil : trimmedOrgId
}
func fetchUsageData(cookieHeader: String, orgId: String) async throws -> (utilization: Int, resetsAt: String?) {
    // Build URL safely - validate orgId doesn't contain path traversal
    guard !orgId.contains(".."), !orgId.contains("/") else {
        throw NSError(domain: "ClaudeAPI", code: 5, userInfo: [NSLocalizedDescriptionKey: "Invalid organization ID"])
    }

    guard let url = URL(string: "https://claude.ai/api/organizations/\\(orgId)/usage") else {
        throw NSError(domain: "ClaudeAPI", code: 0, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])
    }

    var request = URLRequest(url: url)
    request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
    request.httpMethod = "GET"

    let (data, response) = try await URLSession.shared.data(for: request)

    guard let httpResponse = response as? HTTPURLResponse,
          httpResponse.statusCode == 200 else {
        throw NSError(domain: "ClaudeAPI", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to fetch usage"])
    }

    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw NSError(domain: "ClaudeAPI", code: 4, userInfo: [NSLocalizedDescriptionKey: "Invalid response format"])
    }

    if let fiveHour = json["five_hour"] as? [String: Any],
       let utilization = fiveHour["utilization"] as? Int {
        let resetsAt = fiveHour["resets_at"] as? String
        return (utilization, resetsAt)
    }

    // Plans without a 5-hour window (e.g. Ultra) return five_hour: null,
    // so fall back to the weekly window. Weekly utilization can be fractional.
    if json["five_hour"] is NSNull || json["five_hour"] == nil,
       let sevenDay = json["seven_day"] as? [String: Any],
       let utilization = (sevenDay["utilization"] as? NSNumber)?.intValue {
        let resetsAt = sevenDay["resets_at"] as? String
        return (utilization, resetsAt)
    }

    throw NSError(domain: "ClaudeAPI", code: 4, userInfo: [NSLocalizedDescriptionKey: "Invalid response format"])
}

// Main execution
// Use Task to run async code, RunLoop keeps script alive until exit() is called
Task {
    guard let cookieHeader = readCookieHeader() else {
        print("ERROR:NO_SESSION_KEY")
        exit(1)
    }

    guard let orgId = readOrganizationId() else {
        print("ERROR:NO_ORG_CONFIGURED")
        exit(1)
    }

    do {
        let (utilization, resetsAt) = try await fetchUsageData(cookieHeader: cookieHeader, orgId: orgId)

        // Output format: UTILIZATION|RESETS_AT
        if let resets = resetsAt {
            print("\\(utilization)|\\(resets)")
        } else {
            print("\\(utilization)|")
        }
        exit(0)
    } catch {
        print("ERROR:\\(error.localizedDescription)")
        exit(1)
    }
}

// Keep script alive while async Task executes
RunLoop.main.run()
"""
    }

    /// Placeholder Swift script for when statusline is disabled
    /// This script returns an error indicating no session key is available
    private let placeholderSwiftScript = """
#!/usr/bin/env swift

import Foundation

// No session key available - statusline is disabled
print("ERROR:NO_SESSION_KEY")
exit(1)
"""

    /// Bash script that builds the statusline display.
    /// Installed to ~/.claude/statusline-command.sh and configured in Claude Code settings.json.
    /// Reads user preferences from ~/.claude/statusline-config.txt and displays selected components.
    /// Internal so tests can run the script that gets installed.
    let bashScript = """
#!/bin/bash
config_file="$HOME/.claude/statusline-config.txt"
if [ -f "$config_file" ]; then
  source "$config_file"
  show_model=$SHOW_MODEL
  show_dir=$SHOW_DIRECTORY
  show_branch=$SHOW_BRANCH
  show_context=$SHOW_CONTEXT
  context_as_tokens=$CONTEXT_AS_TOKENS
  show_usage=$SHOW_USAGE
  show_bar=$SHOW_PROGRESS_BAR
  show_pace_marker=$SHOW_PACE_MARKER
  show_reset=$SHOW_RESET_TIME
  use_24h=$USE_24_HOUR_TIME
  show_context_label=$SHOW_CONTEXT_LABEL
  show_usage_label=$SHOW_USAGE_LABEL
  show_reset_label=$SHOW_RESET_LABEL
  color_mode=$COLOR_MODE
  single_color=$SINGLE_COLOR
  show_profile=$SHOW_PROFILE
  profile_name="$PROFILE_NAME"
  pace_marker_step_colors=$PACE_MARKER_STEP_COLORS
  show_weekly=$SHOW_WEEKLY
  show_weekly_bar=$SHOW_WEEKLY_BAR
  show_weekly_pace_marker=$SHOW_WEEKLY_PACE_MARKER
  show_weekly_reset=$SHOW_WEEKLY_RESET_TIME
  show_weekly_label=$SHOW_WEEKLY_LABEL
  show_extra_usage=$SHOW_EXTRA_USAGE
  show_fable=$SHOW_FABLE
  show_effort=$SHOW_EFFORT
  show_cache=$SHOW_CACHE
  element_color_dir=$ELEMENT_COLOR_DIR
  element_color_branch=$ELEMENT_COLOR_BRANCH
  element_color_model=$ELEMENT_COLOR_MODEL
  element_color_profile=$ELEMENT_COLOR_PROFILE
  element_color_context=$ELEMENT_COLOR_CONTEXT
  element_color_separator=$ELEMENT_COLOR_SEPARATOR
  element_color_usage=$ELEMENT_COLOR_USAGE
  element_color_pace=$ELEMENT_COLOR_PACE
  element_color_weekly=$ELEMENT_COLOR_WEEKLY
  element_color_extra=$ELEMENT_COLOR_EXTRA
else
  show_model=1
  show_dir=1
  show_branch=1
  show_context=1
  context_as_tokens=0
  show_usage=1
  show_bar=1
  show_pace_marker=1
  show_reset=1
  use_24h=0
  show_context_label=1
  show_usage_label=1
  show_reset_label=1
  color_mode="colored"
  single_color="#00BFFF"
  show_profile=0
  profile_name=""
  pace_marker_step_colors=1
  show_weekly=0
  show_weekly_bar=1
  show_weekly_pace_marker=1
  show_weekly_reset=1
  show_weekly_label=1
  show_extra_usage=0
  show_fable=0
  show_effort=0
  show_cache=0
  element_color_dir="#0000EE"
  element_color_branch="#00BB00"
  element_color_model="#BBBB00"
  element_color_profile="#BB00BB"
  element_color_context="#00BBBB"
  element_color_separator="#808080"
  element_color_usage=""
  element_color_pace=""
  element_color_weekly=""
  element_color_extra=""
fi

input=$(cat)
current_dir_path=$(echo "$input" | grep -o '"current_dir":"[^"]*"' | sed 's/"current_dir":"//;s/"$//')
current_dir=$(basename "$current_dir_path")
model=$(echo "$input" | grep -o '"display_name":"[^"]*"' | sed 's/"display_name":"//;s/"$//')
# Live reasoning effort of this session (#376): Claude Code sends "effort":{"level":"high"}
# only for models that support it. Lowercase letters only, so nothing else reaches the terminal.
effort=$(echo "$input" | tr -d '\\n' | grep -o '"effort"[[:space:]]*:[[:space:]]*{[^}]*}' | grep -o '"level"[[:space:]]*:[[:space:]]*"[a-z]*"' | sed 's/.*"\\([a-z]*\\)"$/\\1/')

# Function to convert hex color to ANSI escape code
hex_to_ansi() {
  local hex=$1
  hex=${hex#\\#}

  local r=$((16#${hex:0:2}))
  local g=$((16#${hex:2:2}))
  local b=$((16#${hex:4:2}))

  printf '\\033[38;2;%d;%d;%dm' "$r" "$g" "$b"
}

# Set colors based on mode
RESET=$'\\033[0m'

if [ "$color_mode" = "monochrome" ]; then
  # Monochrome mode - no colors
  BLUE=""
  GREEN=""
  GRAY=""
  YELLOW=""
  CYAN=""
  MAGENTA=""
  LEVEL_1=""
  LEVEL_2=""
  LEVEL_3=""
  LEVEL_4=""
  LEVEL_5=""
  LEVEL_6=""
  LEVEL_7=""
  LEVEL_8=""
  LEVEL_9=""
  LEVEL_10=""
  PACE_COMFORTABLE=""
  PACE_ON_TRACK=""
  PACE_WARMING=""
  PACE_PRESSING=""
  PACE_CRITICAL=""
  PACE_RUNAWAY=""
elif [ "$color_mode" = "singleColor" ]; then
  # Single color mode - use user's chosen color for everything
  single_ansi=$(hex_to_ansi "$single_color")
  BLUE=$single_ansi
  GREEN=$single_ansi
  GRAY=$single_ansi
  YELLOW=$single_ansi
  CYAN=$single_ansi
  MAGENTA=$single_ansi
  LEVEL_1=$single_ansi
  LEVEL_2=$single_ansi
  LEVEL_3=$single_ansi
  LEVEL_4=$single_ansi
  LEVEL_5=$single_ansi
  LEVEL_6=$single_ansi
  LEVEL_7=$single_ansi
  LEVEL_8=$single_ansi
  LEVEL_9=$single_ansi
  LEVEL_10=$single_ansi
  PACE_COMFORTABLE=$single_ansi
  PACE_ON_TRACK=$single_ansi
  PACE_WARMING=$single_ansi
  PACE_PRESSING=$single_ansi
  PACE_CRITICAL=$single_ansi
  PACE_RUNAWAY=$single_ansi
elif [ "$color_mode" = "perElement" ]; then
  # Per-element mode - each element uses its own user-defined color
  BLUE=$(hex_to_ansi "$element_color_dir")
  GREEN=$(hex_to_ansi "$element_color_branch")
  YELLOW=$(hex_to_ansi "$element_color_model")
  MAGENTA=$(hex_to_ansi "$element_color_profile")
  CYAN=$(hex_to_ansi "$element_color_context")
  GRAY=$(hex_to_ansi "$element_color_separator")

  # Usage gradient: override all levels if a base color is set, else use standard gradient
  if [ -n "$element_color_usage" ]; then
    usage_override=$(hex_to_ansi "$element_color_usage")
    LEVEL_1=$usage_override
    LEVEL_2=$usage_override
    LEVEL_3=$usage_override
    LEVEL_4=$usage_override
    LEVEL_5=$usage_override
    LEVEL_6=$usage_override
    LEVEL_7=$usage_override
    LEVEL_8=$usage_override
    LEVEL_9=$usage_override
    LEVEL_10=$usage_override
  else
    LEVEL_1=$'\\033[38;5;22m'
    LEVEL_2=$'\\033[38;5;28m'
    LEVEL_3=$'\\033[38;5;34m'
    LEVEL_4=$'\\033[38;5;100m'
    LEVEL_5=$'\\033[38;5;142m'
    LEVEL_6=$'\\033[38;5;178m'
    LEVEL_7=$'\\033[38;5;172m'
    LEVEL_8=$'\\033[38;5;166m'
    LEVEL_9=$'\\033[38;5;160m'
    LEVEL_10=$'\\033[38;5;124m'
  fi

  # Pace colors: override all tiers if a base color is set, else use standard 6-tier
  if [ -n "$element_color_pace" ]; then
    pace_override=$(hex_to_ansi "$element_color_pace")
    PACE_COMFORTABLE=$pace_override
    PACE_ON_TRACK=$pace_override
    PACE_WARMING=$pace_override
    PACE_PRESSING=$pace_override
    PACE_CRITICAL=$pace_override
    PACE_RUNAWAY=$pace_override
  else
    PACE_COMFORTABLE=$'\\033[38;5;34m'
    PACE_ON_TRACK=$'\\033[38;5;37m'
    PACE_WARMING=$'\\033[38;5;178m'
    PACE_PRESSING=$'\\033[38;5;208m'
    PACE_CRITICAL=$'\\033[38;5;160m'
    PACE_RUNAWAY=$'\\033[38;5;135m'
  fi
else
  # Colored mode (default) - use full color palette
  BLUE=$'\\033[0;34m'
  GREEN=$'\\033[0;32m'
  GRAY=$'\\033[0;90m'
  YELLOW=$'\\033[0;33m'
  CYAN=$'\\033[0;36m'
  MAGENTA=$'\\033[0;35m'

  # 10-level gradient: dark green → deep red
  LEVEL_1=$'\\033[38;5;22m'   # dark green
  LEVEL_2=$'\\033[38;5;28m'   # soft green
  LEVEL_3=$'\\033[38;5;34m'   # medium green
  LEVEL_4=$'\\033[38;5;100m'  # green-yellowish dark
  LEVEL_5=$'\\033[38;5;142m'  # olive/yellow-green dark
  LEVEL_6=$'\\033[38;5;178m'  # muted yellow
  LEVEL_7=$'\\033[38;5;172m'  # muted yellow-orange
  LEVEL_8=$'\\033[38;5;166m'  # darker orange
  LEVEL_9=$'\\033[38;5;160m'  # dark red
  LEVEL_10=$'\\033[38;5;124m' # deep red

  # 6-tier pace marker colors
  PACE_COMFORTABLE=$'\\033[38;5;34m'  # green
  PACE_ON_TRACK=$'\\033[38;5;37m'     # teal
  PACE_WARMING=$'\\033[38;5;178m'     # yellow
  PACE_PRESSING=$'\\033[38;5;208m'    # orange
  PACE_CRITICAL=$'\\033[38;5;160m'    # red
  PACE_RUNAWAY=$'\\033[38;5;135m'     # purple
fi

# When pace step colors enabled, use real 6-tier colors (but not in monochrome mode)
if [ "$pace_marker_step_colors" != "0" ] && [ "$color_mode" != "monochrome" ]; then
  PACE_COMFORTABLE=$'\\033[38;5;34m'
  PACE_ON_TRACK=$'\\033[38;5;37m'
  PACE_WARMING=$'\\033[38;5;178m'
  PACE_PRESSING=$'\\033[38;5;208m'
  PACE_CRITICAL=$'\\033[38;5;160m'
  PACE_RUNAWAY=$'\\033[38;5;135m'
fi

# Build components (without separators)
dir_text=""
if [ "$show_dir" = "1" ]; then
  dir_text="${BLUE}${current_dir}${RESET}"
fi

branch_text=""
if [ "$show_branch" = "1" ]; then
  if git rev-parse --git-dir > /dev/null 2>&1; then
    branch=$(git branch --show-current 2>/dev/null)
    [ -n "$branch" ] && branch_text="${GREEN}⎇ ${branch}${RESET}"
  fi
fi

model_text=""
if [ "$show_model" = "1" ] && [ -n "$model" ]; then
  if [ "$show_effort" = "1" ] && [ -n "$effort" ]; then
    model_text="${YELLOW}${model} · ${effort}${RESET}"
  else
    model_text="${YELLOW}${model}${RESET}"
  fi
fi

profile_text=""
if [ "$show_profile" = "1" ] && [ -n "$profile_name" ]; then
  profile_text="${MAGENTA}${profile_name}${RESET}"
fi

# Context percentage calculation from current_usage tokens
context_text=""
if [ "$show_context" = "1" ]; then
  input_tokens=$(echo "$input" | grep -o '"input_tokens":[0-9]*' | head -1 | sed 's/"input_tokens"://')
  cache_create=$(echo "$input" | grep -o '"cache_creation_input_tokens":[0-9]*' | sed 's/"cache_creation_input_tokens"://')
  cache_read=$(echo "$input" | grep -o '"cache_read_input_tokens":[0-9]*' | sed 's/"cache_read_input_tokens"://')
  context_size=$(echo "$input" | grep -o '"context_window_size":[0-9]*' | sed 's/"context_window_size"://')

  [ -z "$input_tokens" ] && input_tokens=0
  [ -z "$cache_create" ] && cache_create=0
  [ -z "$cache_read" ] && cache_read=0

  if [ -n "$context_size" ] && [ "$context_size" -gt 0 ]; then
    current_tokens=$((input_tokens + cache_create + cache_read))
    context_pct=$((current_tokens * 100 / context_size))

    # Determine color based on percentage
    if [ "$context_pct" -le 50 ]; then
      context_color="$CYAN"
    elif [ "$context_pct" -le 75 ]; then
      context_color="$YELLOW"
    else
      context_color="$LEVEL_9"
    fi

    # Integer percentage for display
    context_int=$context_pct

    # Display as tokens or percentage
    ctx_label=""
    [ "$show_context_label" = "1" ] && ctx_label="Ctx: "

    if [ "$context_as_tokens" = "1" ]; then
      if [ "$current_tokens" -ge 1000 ]; then
        tokens_k=$((current_tokens / 1000))
        context_text="${context_color}${ctx_label}${tokens_k}K${RESET}"
      else
        context_text="${context_color}${ctx_label}${current_tokens}${RESET}"
      fi
    else
      context_text="${context_color}${ctx_label}${context_int}%${RESET}"
    fi
  fi
fi

usage_text=""
if [ "$show_usage" = "1" ]; then
  # Try reading from cache first (written by Claude Usage app on each refresh)
  cache_file="$HOME/.claude/.statusline-usage-cache"
  swift_result=""
  if [ -f "$cache_file" ]; then
    cache_ts=$(grep "^TIMESTAMP=" "$cache_file" 2>/dev/null | cut -d= -f2)
    now_ts=$(date +%s)
    if [ -n "$cache_ts" ]; then
      cache_age=$((now_ts - cache_ts))
      if [ "$cache_age" -lt 300 ]; then
        cache_util=$(grep "^UTILIZATION=" "$cache_file" | cut -d= -f2)
        cache_reset=$(grep "^RESETS_AT=" "$cache_file" | cut -d= -f2)
        # The app leaves RESETS_AT empty when claude.ai reported no reset (#391);
        # Claude Code's own five-hour reset on stdin is then the best source.
        if [ -n "$cache_util" ] && [ -z "$cache_reset" ]; then
          stdin_reset=$(echo "$input" | grep -o '"five_hour": *{[^}]*}' | head -1 | grep -o '"resets_at": *[0-9]*' | sed 's/.*: *//')
          [ -n "$stdin_reset" ] && cache_reset=$(date -u -r "$stdin_reset" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null)
        fi
        if [ -n "$cache_util" ]; then
          swift_result="${cache_util}|${cache_reset}"
        fi
      fi
    fi
  fi

  # The app's cache is older than 5 minutes (it refreshes less often than that
  # in ordinary use, #322). Claude Code reports the session's own rate limits on
  # stdin, so use those before anything slower.
  stale_note=""
  if [ -z "$swift_result" ]; then
    rl_block=$(echo "$input" | grep -o '"five_hour": *{[^}]*}' | head -1)
    rl_pct=$(echo "$rl_block" | grep -o '"used_percentage": *[0-9.]*' | sed 's/.*: *//')
    rl_reset=$(echo "$rl_block" | grep -o '"resets_at": *[0-9]*' | sed 's/.*: *//')
    if [ -n "$rl_pct" ]; then
      rl_iso=""
      [ -n "$rl_reset" ] && rl_iso=$(date -u -r "$rl_reset" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null)
      swift_result="$(printf '%.0f' "$rl_pct")|${rl_iso}"
    fi
  fi

  # Then the swift script
  if [ -z "$swift_result" ]; then
    swift_result=$(swift "$HOME/.claude/fetch-claude-usage.swift" 2>/dev/null)
  fi

  # Last resort: the old cached reading, marked with its age, for up to 6 hours.
  # A dated number is more use than a blank segment.
  if [ -z "$swift_result" ] && [ -f "$cache_file" ] && [ -n "$cache_ts" ] && [ "$cache_age" -lt 21600 ]; then
    cache_util=$(grep "^UTILIZATION=" "$cache_file" | cut -d= -f2)
    cache_reset=$(grep "^RESETS_AT=" "$cache_file" | cut -d= -f2)
    if [ -n "$cache_util" ]; then
      swift_result="${cache_util}|${cache_reset}"
      if [ "$cache_age" -ge 3600 ]; then
        stale_note=" (stale $((cache_age / 3600))h)"
      else
        stale_note=" (stale $((cache_age / 60))m)"
      fi
    fi
  fi

  if [ -n "$swift_result" ]; then
    utilization=$(echo "$swift_result" | cut -d'|' -f1)
    resets_at=$(echo "$swift_result" | cut -d'|' -f2)

    # Parse reset epoch once for shared use by pace marker and reset time display
      reset_epoch=""
      if [ -n "$resets_at" ] && [ "$resets_at" != "null" ]; then
        iso_time=$(echo "$resets_at" | sed 's/\\.[0-9]*Z$//')
        reset_epoch=$(date -ju -f "%Y-%m-%dT%H:%M:%S" "$iso_time" "+%s" 2>/dev/null)
      fi

    if [ -n "$utilization" ] && [ "$utilization" != "ERROR" ]; then
      if [ "$utilization" -le 10 ]; then
        usage_color="$LEVEL_1"
      elif [ "$utilization" -le 20 ]; then
        usage_color="$LEVEL_2"
      elif [ "$utilization" -le 30 ]; then
        usage_color="$LEVEL_3"
      elif [ "$utilization" -le 40 ]; then
        usage_color="$LEVEL_4"
      elif [ "$utilization" -le 50 ]; then
        usage_color="$LEVEL_5"
      elif [ "$utilization" -le 60 ]; then
        usage_color="$LEVEL_6"
      elif [ "$utilization" -le 70 ]; then
        usage_color="$LEVEL_7"
      elif [ "$utilization" -le 80 ]; then
        usage_color="$LEVEL_8"
      elif [ "$utilization" -le 90 ]; then
        usage_color="$LEVEL_9"
      else
        usage_color="$LEVEL_10"
      fi

      if [ "$show_bar" = "1" ]; then
        if [ "$utilization" -eq 0 ]; then
          filled_blocks=0
        elif [ "$utilization" -eq 100 ]; then
          filled_blocks=10
        else
          filled_blocks=$(( (utilization * 10 + 50) / 100 ))
        fi
        [ "$filled_blocks" -lt 0 ] && filled_blocks=0
        [ "$filled_blocks" -gt 10 ] && filled_blocks=10
        empty_blocks=$((10 - filled_blocks))

        # Build progress bar safely without seq
        progress_bar=" "
        i=0
        while [ $i -lt $filled_blocks ]; do
          progress_bar="${progress_bar}▓"
          i=$((i + 1))
        done
        i=0
        while [ $i -lt $empty_blocks ]; do
          progress_bar="${progress_bar}░"
          i=$((i + 1))
        done
      else
        progress_bar=""
      fi

      # Pace marker: insert colored │ at elapsed time position
      if [ "$show_pace_marker" = "1" ] && [ "$show_bar" = "1" ] && [ -n "$reset_epoch" ]; then
        now_epoch=$(date +%s)
        remaining=$((reset_epoch - now_epoch))
        if [ $remaining -gt 0 ] && [ $remaining -lt 18000 ]; then
          elapsed_secs=$((18000 - remaining))
          marker_pos=$(( (elapsed_secs * 10 + 9000) / 18000 ))
          [ $marker_pos -gt 9 ] && marker_pos=9
          [ $marker_pos -lt 0 ] && marker_pos=0

          # Compute pace color; fall back to usage_color (empty in monochrome = no color)
          pace_color="$usage_color"
          if [ "$pace_marker_step_colors" != "0" ] && [ $elapsed_secs -ge 540 ]; then
            projected_pct=$((utilization * 18000 / elapsed_secs))
            if [ $projected_pct -lt 50 ]; then
              pace_color="$PACE_COMFORTABLE"
            elif [ $projected_pct -lt 75 ]; then
              pace_color="$PACE_ON_TRACK"
            elif [ $projected_pct -lt 90 ]; then
              pace_color="$PACE_WARMING"
            elif [ $projected_pct -lt 100 ]; then
              pace_color="$PACE_PRESSING"
            elif [ $projected_pct -lt 120 ]; then
              pace_color="$PACE_CRITICAL"
            else
              pace_color="$PACE_RUNAWAY"
            fi
          fi

          # Always insert marker (color may be empty in monochrome = terminal default)
          left="${progress_bar:0:$((marker_pos + 1))}"
          right="${progress_bar:$((marker_pos + 2))}"
          progress_bar="${left}${pace_color}┃${RESET}${usage_color}${right}"
        fi
      fi

      reset_time_display=""
      if [ "$show_reset" = "1" ] && [ -n "$reset_epoch" ]; then
        epoch=$reset_epoch

        if [ -n "$epoch" ]; then
          # Round to nearest minute to prevent pinballing (e.g., 6:59:45 -> 7:00)
          seconds_part=$((epoch % 60))
          if [ "$seconds_part" -ge 30 ]; then
            epoch=$((epoch + (60 - seconds_part)))
          else
            epoch=$((epoch - seconds_part))
          fi

          # Use user's time format preference from config
          if [ "$use_24h" = "1" ]; then
            # 24-hour format
            reset_time=$(date -r "$epoch" "+%H:%M" 2>/dev/null)
          else
            # 12-hour format (default)
            reset_time=$(date -r "$epoch" "+%I:%M %p" 2>/dev/null)
          fi
          if [ "$show_reset_label" = "1" ]; then
            [ -n "$reset_time" ] && reset_time_display=$(printf " → Reset: %s" "$reset_time")
          else
            [ -n "$reset_time" ] && reset_time_display=$(printf " → %s" "$reset_time")
          fi
        fi
      fi

      if [ "$show_usage_label" = "1" ]; then
        usage_text="${usage_color}Usage: ${utilization}%${progress_bar}${reset_time_display}${stale_note}${RESET}"
      else
        usage_text="${usage_color}${utilization}%${progress_bar}${reset_time_display}${stale_note}${RESET}"
      fi
    else
      if [ "$show_usage_label" = "1" ]; then
        usage_text="${YELLOW}Usage: ~${RESET}"
      else
        usage_text="${YELLOW}~${RESET}"
      fi
    fi
  else
    if [ "$show_usage_label" = "1" ]; then
      usage_text="${YELLOW}Usage: ~${RESET}"
    else
      usage_text="${YELLOW}~${RESET}"
    fi
  fi
fi

weekly_text=""
if [ "$show_weekly" = "1" ] && [ "$show_usage" = "1" ]; then
  cache_file="$HOME/.claude/.statusline-usage-cache"
  weekly_util=""
  weekly_reset=""
  if [ -f "$cache_file" ]; then
    cache_ts=$(grep "^TIMESTAMP=" "$cache_file" 2>/dev/null | cut -d= -f2)
    now_ts=$(date +%s)
    if [ -n "$cache_ts" ]; then
      cache_age=$((now_ts - cache_ts))
      if [ "$cache_age" -lt 300 ]; then
        weekly_util=$(grep "^WEEKLY_UTILIZATION=" "$cache_file" | cut -d= -f2)
        weekly_reset=$(grep "^WEEKLY_RESETS_AT=" "$cache_file" | cut -d= -f2)
        if [ -n "$weekly_util" ] && [ -z "$weekly_reset" ]; then
          stdin_wreset=$(echo "$input" | grep -o '"seven_day": *{[^}]*}' | head -1 | grep -o '"resets_at": *[0-9]*' | sed 's/.*: *//')
          [ -n "$stdin_wreset" ] && weekly_reset=$(date -u -r "$stdin_wreset" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null)
        fi
      fi
    fi
  fi

  # Cache too old: take the weekly window Claude Code reports on stdin (#322)
  if [ -z "$weekly_util" ]; then
    rl_block=$(echo "$input" | grep -o '"seven_day": *{[^}]*}' | head -1)
    rl_pct=$(echo "$rl_block" | grep -o '"used_percentage": *[0-9.]*' | sed 's/.*: *//')
    rl_reset=$(echo "$rl_block" | grep -o '"resets_at": *[0-9]*' | sed 's/.*: *//')
    if [ -n "$rl_pct" ]; then
      weekly_util=$(printf '%.0f' "$rl_pct")
      [ -n "$rl_reset" ] && weekly_reset=$(date -u -r "$rl_reset" "+%Y-%m-%dT%H:%M:%SZ" 2>/dev/null)
    fi
  fi

  if [ -n "$weekly_util" ]; then
    if [ "$weekly_util" -le 10 ]; then
      weekly_color="$LEVEL_1"
    elif [ "$weekly_util" -le 20 ]; then
      weekly_color="$LEVEL_2"
    elif [ "$weekly_util" -le 30 ]; then
      weekly_color="$LEVEL_3"
    elif [ "$weekly_util" -le 40 ]; then
      weekly_color="$LEVEL_4"
    elif [ "$weekly_util" -le 50 ]; then
      weekly_color="$LEVEL_5"
    elif [ "$weekly_util" -le 60 ]; then
      weekly_color="$LEVEL_6"
    elif [ "$weekly_util" -le 70 ]; then
      weekly_color="$LEVEL_7"
    elif [ "$weekly_util" -le 80 ]; then
      weekly_color="$LEVEL_8"
    elif [ "$weekly_util" -le 90 ]; then
      weekly_color="$LEVEL_9"
    else
      weekly_color="$LEVEL_10"
    fi

    # Per-element override: weekly gets its own fixed color when set
    if [ "$color_mode" = "perElement" ] && [ -n "$element_color_weekly" ]; then
      weekly_color=$(hex_to_ansi "$element_color_weekly")
    fi

    if [ "$show_weekly_bar" = "1" ]; then
      if [ "$weekly_util" -eq 0 ]; then
        w_filled=0
      elif [ "$weekly_util" -eq 100 ]; then
        w_filled=10
      else
        w_filled=$(( (weekly_util * 10 + 50) / 100 ))
      fi
      [ "$w_filled" -lt 0 ] && w_filled=0
      [ "$w_filled" -gt 10 ] && w_filled=10
      w_empty=$((10 - w_filled))

      weekly_bar=" "
      i=0
      while [ $i -lt $w_filled ]; do
        weekly_bar="${weekly_bar}▓"
        i=$((i + 1))
      done
      i=0
      while [ $i -lt $w_empty ]; do
        weekly_bar="${weekly_bar}░"
        i=$((i + 1))
      done
    else
      weekly_bar=""
    fi

    if [ "$show_weekly_pace_marker" = "1" ] && [ "$show_weekly_bar" = "1" ] && [ -n "$weekly_reset" ] && [ "$weekly_reset" != "null" ]; then
      w_iso=$(echo "$weekly_reset" | sed 's/\\.[0-9]*Z$//')
      w_reset_epoch=$(date -ju -f "%Y-%m-%dT%H:%M:%S" "$w_iso" "+%s" 2>/dev/null)
      if [ -n "$w_reset_epoch" ]; then
        now_epoch=$(date +%s)
        w_remaining=$((w_reset_epoch - now_epoch))
        if [ $w_remaining -gt 0 ] && [ $w_remaining -lt 604800 ]; then
          w_elapsed=$((604800 - w_remaining))
          w_marker_pos=$(( (w_elapsed * 10 + 302400) / 604800 ))
          [ $w_marker_pos -gt 9 ] && w_marker_pos=9
          [ $w_marker_pos -lt 0 ] && w_marker_pos=0

          w_pace_color="$weekly_color"
          if [ "$pace_marker_step_colors" != "0" ] && [ $w_elapsed -ge 3024 ]; then
            w_projected=$((weekly_util * 604800 / w_elapsed))
            if [ $w_projected -lt 50 ]; then
              w_pace_color="$PACE_COMFORTABLE"
            elif [ $w_projected -lt 75 ]; then
              w_pace_color="$PACE_ON_TRACK"
            elif [ $w_projected -lt 90 ]; then
              w_pace_color="$PACE_WARMING"
            elif [ $w_projected -lt 100 ]; then
              w_pace_color="$PACE_PRESSING"
            elif [ $w_projected -lt 120 ]; then
              w_pace_color="$PACE_CRITICAL"
            else
              w_pace_color="$PACE_RUNAWAY"
            fi
          fi

          # Always insert marker; w_pace_color may be empty (monochrome = no color wrap)
          w_left="${weekly_bar:0:$((w_marker_pos + 1))}"
          w_right="${weekly_bar:$((w_marker_pos + 2))}"
          weekly_bar="${w_left}${w_pace_color}┃${RESET}${weekly_color}${w_right}"
        fi
      fi
    fi

    weekly_reset_display=""
    if [ "$show_weekly_reset" = "1" ] && [ -n "$weekly_reset" ] && [ "$weekly_reset" != "null" ]; then
      w_iso=$(echo "$weekly_reset" | sed 's/\\.[0-9]*Z$//')
      w_reset_epoch=$(date -ju -f "%Y-%m-%dT%H:%M:%S" "$w_iso" "+%s" 2>/dev/null)
      if [ -n "$w_reset_epoch" ]; then
        seconds_part=$((w_reset_epoch % 60))
        if [ "$seconds_part" -ge 30 ]; then
          w_reset_epoch=$((w_reset_epoch + (60 - seconds_part)))
        else
          w_reset_epoch=$((w_reset_epoch - seconds_part))
        fi
        if [ "$use_24h" = "1" ]; then
          w_reset_time=$(date -r "$w_reset_epoch" "+%a %H:%M" 2>/dev/null)
        else
          w_reset_time=$(date -r "$w_reset_epoch" "+%a %I:%M %p" 2>/dev/null)
        fi
        [ -n "$w_reset_time" ] && weekly_reset_display=$(printf " → %s" "$w_reset_time")
      fi
    fi

    if [ "$show_weekly_label" = "1" ]; then
      weekly_text="${weekly_color}Weekly: ${weekly_util}%${weekly_bar}${weekly_reset_display}${RESET}"
    else
      weekly_text="${weekly_color}${weekly_util}%${weekly_bar}${weekly_reset_display}${RESET}"
    fi
  fi
fi

extra_usage_text=""
if [ "$show_extra_usage" = "1" ] && [ "$show_usage" = "1" ]; then
  cache_file="$HOME/.claude/.statusline-usage-cache"
  cost_used=""
  cost_limit=""
  cost_currency=""
  if [ -f "$cache_file" ]; then
    cache_ts=$(grep "^TIMESTAMP=" "$cache_file" 2>/dev/null | cut -d= -f2)
    now_ts=$(date +%s)
    if [ -n "$cache_ts" ]; then
      cache_age=$((now_ts - cache_ts))
      if [ "$cache_age" -lt 300 ]; then
        cost_used=$(grep "^COST_USED=" "$cache_file" | cut -d= -f2)
        cost_limit=$(grep "^COST_LIMIT=" "$cache_file" | cut -d= -f2)
        cost_currency=$(grep "^COST_CURRENCY=" "$cache_file" | cut -d= -f2)
      fi
    fi
  fi

  if [ -n "$cost_used" ] && [ -n "$cost_limit" ] && [ -n "$cost_currency" ]; then
    cost_pct=$(awk "BEGIN { p = int($cost_used / $cost_limit * 100); if (p > 100) p = 100; if (p < 0) p = 0; print p }")
    if [ "$cost_pct" -le 10 ]; then
      cost_color="$LEVEL_1"
    elif [ "$cost_pct" -le 20 ]; then
      cost_color="$LEVEL_2"
    elif [ "$cost_pct" -le 30 ]; then
      cost_color="$LEVEL_3"
    elif [ "$cost_pct" -le 40 ]; then
      cost_color="$LEVEL_4"
    elif [ "$cost_pct" -le 50 ]; then
      cost_color="$LEVEL_5"
    elif [ "$cost_pct" -le 60 ]; then
      cost_color="$LEVEL_6"
    elif [ "$cost_pct" -le 70 ]; then
      cost_color="$LEVEL_7"
    elif [ "$cost_pct" -le 80 ]; then
      cost_color="$LEVEL_8"
    elif [ "$cost_pct" -le 90 ]; then
      cost_color="$LEVEL_9"
    else
      cost_color="$LEVEL_10"
    fi
    # Per-element override: extra usage gets its own fixed color when set
    if [ "$color_mode" = "perElement" ] && [ -n "$element_color_extra" ]; then
      cost_color=$(hex_to_ansi "$element_color_extra")
    fi
    extra_usage_text="${cost_color}${cost_used} ${cost_currency}${RESET}"
  fi
fi

# Fable weekly limit, from the cache the app writes on each refresh (#323).
# Hidden when the account has no Fable limit or the cache is stale.
fable_text=""
if [ "$show_fable" = "1" ] && [ "$show_usage" = "1" ]; then
  cache_file="$HOME/.claude/.statusline-usage-cache"
  if [ -f "$cache_file" ]; then
    cache_ts=$(grep "^TIMESTAMP=" "$cache_file" 2>/dev/null | cut -d= -f2)
    fable_util=$(grep "^FABLE_UTILIZATION=" "$cache_file" 2>/dev/null | cut -d= -f2)
    if [ -n "$cache_ts" ] && [ -n "$fable_util" ] && [ $(( $(date +%s) - cache_ts )) -lt 300 ]; then
      fable_level=$(( (fable_util + 9) / 10 ))
      [ "$fable_level" -lt 1 ] && fable_level=1
      [ "$fable_level" -gt 10 ] && fable_level=10
      fable_level_var="LEVEL_${fable_level}"
      fable_text="${!fable_level_var}Fable: ${fable_util}%${RESET}"
    fi
  fi
fi

# Prompt-cache health: Claude Code reports it under "prompt_cache" once the first
# API response has landed (hit_ratio 0-1, warm flag, and the likely cause of the
# last miss). Absent until then, so the element simply stays hidden.
cache_text=""
if [ "$show_cache" = "1" ]; then
  hit_ratio=$(echo "$input" | grep -o '"hit_ratio": *[0-9.]*' | head -1 | sed 's/.*: *//')
  cache_warm=$(echo "$input" | grep -o '"warm": *\\(true\\|false\\)' | head -1 | sed 's/.*: *//')
  miss_cause=$(echo "$input" | grep -o '"causes": *\\["[a-z0-9_]*"' | head -1 | sed 's/.*\\["//;s/"$//')
  last_miss_at=$(echo "$input" | grep -o '"last_miss_at": *[0-9]*' | head -1 | sed 's/.*: *//')

  if [ -n "$hit_ratio" ]; then
    cache_pct=$(awk "BEGIN { print int($hit_ratio * 100 + 0.5) }")
    if [ "$cache_warm" = "false" ]; then
      cache_color="$GRAY"
    elif [ "$cache_pct" -ge 90 ]; then
      cache_color="$LEVEL_3"
    elif [ "$cache_pct" -ge 70 ]; then
      cache_color="$LEVEL_6"
    else
      cache_color="$LEVEL_9"
    fi
    cache_text="${cache_color}⚡ ${cache_pct}%${RESET}"

    # A miss inside the last ten minutes is annotated with its likely cause
    if [ -n "$miss_cause" ] && [ -n "$last_miss_at" ]; then
      miss_age=$(( $(date +%s) - last_miss_at ))
      if [ "$miss_age" -ge 0 ] && [ "$miss_age" -lt 600 ]; then
        case "$miss_cause" in
          system_prompt_changed) miss_label="system" ;;
          tools_changed) miss_label="tools" ;;
          model_changed) miss_label="model" ;;
          messages_rewritten) miss_label="history" ;;
          ttl_expired_5m|ttl_expired_1h) miss_label="ttl" ;;
          likely_server_side) miss_label="server" ;;
          *) miss_label="$miss_cause" ;;
        esac
        cache_text="${cache_text}${LEVEL_9} ✗ ${miss_label}${RESET}"
      fi
    fi
  fi
fi

output=""
separator="${GRAY} │ ${RESET}"

# New order: Directory → Branch → Model → Context → Usage
# Directory comes first
[ -n "$dir_text" ] && output="${dir_text}"

# Then branch
if [ -n "$branch_text" ]; then
  [ -n "$output" ] && output="${output}${separator}"
  output="${output}${branch_text}"
fi

# Then model
if [ -n "$model_text" ]; then
  [ -n "$output" ] && output="${output}${separator}"
  output="${output}${model_text}"
fi

# Then profile
if [ -n "$profile_text" ]; then
  [ -n "$output" ] && output="${output}${separator}"
  output="${output}${profile_text}"
fi

# Then context
if [ -n "$context_text" ]; then
  [ -n "$output" ] && output="${output}${separator}"
  output="${output}${context_text}"
fi

# Finally usage
if [ -n "$usage_text" ]; then
  [ -n "$output" ] && output="${output}${separator}"
  output="${output}${usage_text}"
fi

# Then weekly usage
if [ -n "$weekly_text" ]; then
  [ -n "$output" ] && output="${output}${separator}"
  output="${output}${weekly_text}"
fi

# Then Fable weekly
if [ -n "$fable_text" ]; then
  [ -n "$output" ] && output="${output}${separator}"
  output="${output}${fable_text}"
fi

# Then extra usage
if [ -n "$extra_usage_text" ]; then
  [ -n "$output" ] && output="${output}${separator}"
  output="${output}${extra_usage_text}"
fi

# Then prompt cache
if [ -n "$cache_text" ]; then
  [ -n "$output" ] && output="${output}${separator}"
  output="${output}${cache_text}"
fi

printf "%s\\n" "$output"
"""

    // MARK: - Installation

    /// Installs statusline scripts with session key injection from active profile
    /// - Parameter injectSessionKey: If true, injects the session key from active profile into the Swift script
    func installScripts(injectSessionKey: Bool = false) throws {
        // Statusline is Claude Code infrastructure. When the active profile's
        // provider has no CLI account sync (e.g. Codex), THROW rather than
        // silently return: callers rely on the install-or-throw invariant —
        // updateClaudeCodeSettings(enabled: true) would otherwise proceed to
        // point ~/.claude/settings.json at a script that was never installed.
        if injectSessionKey,
           let activeProfile = ProfileManager.shared.cliSwapProfile,
           !activeProfile.provider.descriptor.capabilities.cliAccountSync {
            throw StatuslineError.providerNotSupported
        }

        let claudeDir = Constants.ClaudePaths.claudeDirectory

        if !FileManager.default.fileExists(atPath: claudeDir.path) {
            try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        }

        // Install Swift script (with or without session key)
        let swiftDestination = claudeDir.appendingPathComponent("fetch-claude-usage.swift")
        let swiftScriptContent: String

        if injectSessionKey {
            // Load session key and org ID from active profile
            guard let activeProfile = ProfileManager.shared.cliSwapProfile else {
                throw StatuslineError.noActiveProfile
            }

            guard let sessionKey = activeProfile.claudeSessionKey else {
                throw StatuslineError.sessionKeyNotFound
            }

            guard let organizationId = activeProfile.organizationId else {
                throw StatuslineError.organizationNotConfigured
            }

            // Inject the full cookie header, not a bare sessionKey: claude.ai's
            // Cloudflare config rejects cookie-less-looking requests (#277 class).
            let usageURL = URL(string: "https://claude.ai/api/organizations/\(organizationId)/usage")!
            let cookieHeader = ClaudeAPIService.sessionCookieHeader(sessionKey: sessionKey, url: usageURL)
            swiftScriptContent = generateSwiftScript(cookieHeader: cookieHeader, organizationId: organizationId)
            LoggingService.shared.log("Injected session key and org ID from profile '\(activeProfile.name)' into statusline")
        } else {
            // Install placeholder script
            swiftScriptContent = placeholderSwiftScript
            LoggingService.shared.log("Installed placeholder statusline Swift script")
        }

        try swiftScriptContent.write(to: swiftDestination, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            // Owner-only: the script embeds the raw session key (GHSA-mfxh-xpwm-23c7 / #267)
            // and is only ever executed by Claude Code running as the same user.
            [.posixPermissions: 0o700],
            ofItemAtPath: swiftDestination.path
        )

        // Install bash script
        let bashDestination = claudeDir.appendingPathComponent("statusline-command.sh")
        if Self.shouldWriteBashScript(
            installed: try? String(contentsOf: bashDestination, encoding: .utf8),
            new: bashScript
        ) {
            backUpEditedBashScriptIfNeeded(at: bashDestination)
            try bashScript.write(to: bashDestination, atomically: true, encoding: .utf8)
            UserDefaults.standard.set(Self.contentFingerprint(bashScript), forKey: Self.lastWrittenBashScriptKey)
        }
        try FileManager.default.setAttributes(
            // Owner-only: the script embeds the raw session key (GHSA-mfxh-xpwm-23c7 / #267)
            // and is only ever executed by Claude Code running as the same user.
            [.posixPermissions: 0o700],
            ofItemAtPath: bashDestination.path
        )

        print("[StatuslineService] Bash script installed to: \(bashDestination.path)")
    }

    // MARK: - Protecting hand-edited scripts (#321)

    /// UserDefaults key holding the fingerprint of the bash script this app last wrote.
    static let lastWrittenBashScriptKey = "statuslineLastWrittenBashScriptFingerprint"

    /// A stable fingerprint of a script's text.
    static func contentFingerprint(_ content: String) -> String {
        ClaudeCodeSyncService.shared.sha256HexPrefix(content, length: 64)
    }

    /// The installed script is only rewritten when the shipped one differs from it,
    /// so a launch that changes nothing leaves the file (and its modification date) alone.
    static func shouldWriteBashScript(installed: String?, new: String) -> Bool {
        installed != new
    }

    /// Whether the installed script was changed by someone other than this app:
    /// it differs from the text this app last wrote. With no record of a previous
    /// write (first launch after this check was added) the script counts as edited,
    /// so the one unknown case errs towards keeping a copy.
    static func isUserEdited(installed: String, lastWrittenFingerprint: String?) -> Bool {
        contentFingerprint(installed) != lastWrittenFingerprint
    }

    /// Copies a hand-edited `statusline-command.sh` to `statusline-command.sh.backup`
    /// before it is replaced, and logs that it did so.
    private func backUpEditedBashScriptIfNeeded(at url: URL) {
        guard let installed = try? String(contentsOf: url, encoding: .utf8),
              Self.isUserEdited(
                  installed: installed,
                  lastWrittenFingerprint: UserDefaults.standard.string(forKey: Self.lastWrittenBashScriptKey)
              ) else {
            return
        }
        let backupURL = url.appendingPathExtension("backup")
        do {
            try installed.write(to: backupURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: backupURL.path)
            LoggingService.shared.log("Statusline: the installed script had local changes; saved a copy to \(backupURL.lastPathComponent) before updating it")
        } catch {
            LoggingService.shared.logError("Statusline: could not back up the edited script before updating it", error: error)
        }
    }

    /// Removes the session key from the statusline Swift script
    func removeSessionKeyFromScript() throws {
        let swiftDestination = Constants.ClaudePaths.claudeDirectory
            .appendingPathComponent("fetch-claude-usage.swift")

        // Replace with placeholder script that returns error
        try placeholderSwiftScript.write(to: swiftDestination, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            // Owner-only: the script embeds the raw session key (GHSA-mfxh-xpwm-23c7 / #267)
            // and is only ever executed by Claude Code running as the same user.
            [.posixPermissions: 0o700],
            ofItemAtPath: swiftDestination.path
        )

        LoggingService.shared.log("Removed session key from statusline Swift script")
    }

    // MARK: - Configuration

    func updateConfiguration(
        showModel: Bool,
        showDirectory: Bool,
        showBranch: Bool,
        showContext: Bool,
        contextAsTokens: Bool,
        showUsage: Bool,
        showProgressBar: Bool,
        showPaceMarker: Bool = true,
        paceMarkerStepColors: Bool = true,
        showResetTime: Bool,
        use24HourTime: Bool = false,
        showContextLabel: Bool = true,
        showUsageLabel: Bool = true,
        showResetLabel: Bool = true,
        colorMode: StatuslineColorMode = .colored,
        singleColorHex: String = "#00BFFF",
        showProfile: Bool,
        profileName: String,
        showWeekly: Bool = false,
        showWeeklyBar: Bool = true,
        showWeeklyPaceMarker: Bool = true,
        showWeeklyResetTime: Bool = true,
        showWeeklyLabel: Bool = true,
        showExtraUsage: Bool = false,
        showCache: Bool = false,
        showFable: Bool = false,
        showEffort: Bool = false
    ) throws {
        let configPath = Constants.ClaudePaths.claudeDirectory
            .appendingPathComponent("statusline-config.txt")

        let colorModeString: String
        switch colorMode {
        case .colored:
            colorModeString = "colored"
        case .monochrome:
            colorModeString = "monochrome"
        case .singleColor:
            colorModeString = "singleColor"
        case .perElement:
            colorModeString = "perElement"
        }

        let elementColors = SharedDataStore.shared.loadStatuslineElementColors()

        let config = """
SHOW_MODEL=\(showModel ? "1" : "0")
SHOW_DIRECTORY=\(showDirectory ? "1" : "0")
SHOW_BRANCH=\(showBranch ? "1" : "0")
SHOW_CONTEXT=\(showContext ? "1" : "0")
CONTEXT_AS_TOKENS=\(contextAsTokens ? "1" : "0")
SHOW_USAGE=\(showUsage ? "1" : "0")
SHOW_PROGRESS_BAR=\(showProgressBar ? "1" : "0")
SHOW_PACE_MARKER=\(showPaceMarker ? "1" : "0")
PACE_MARKER_STEP_COLORS=\(paceMarkerStepColors ? "1" : "0")
SHOW_RESET_TIME=\(showResetTime ? "1" : "0")
USE_24_HOUR_TIME=\(use24HourTime ? "1" : "0")
SHOW_CONTEXT_LABEL=\(showContextLabel ? "1" : "0")
SHOW_USAGE_LABEL=\(showUsageLabel ? "1" : "0")
SHOW_RESET_LABEL=\(showResetLabel ? "1" : "0")
COLOR_MODE=\(colorModeString)
SINGLE_COLOR=\(singleColorHex)
SHOW_PROFILE=\(showProfile ? "1" : "0")
PROFILE_NAME="\(profileName)"
SHOW_WEEKLY=\(showWeekly ? "1" : "0")
SHOW_WEEKLY_BAR=\(showWeeklyBar ? "1" : "0")
SHOW_WEEKLY_PACE_MARKER=\(showWeeklyPaceMarker ? "1" : "0")
SHOW_WEEKLY_RESET_TIME=\(showWeeklyResetTime ? "1" : "0")
SHOW_WEEKLY_LABEL=\(showWeeklyLabel ? "1" : "0")
SHOW_EXTRA_USAGE=\(showExtraUsage ? "1" : "0")
SHOW_FABLE=\(showFable ? "1" : "0")
SHOW_EFFORT=\(showEffort ? "1" : "0")
SHOW_CACHE=\(showCache ? "1" : "0")
ELEMENT_COLOR_DIR=\(elementColors.directoryHex)
ELEMENT_COLOR_BRANCH=\(elementColors.branchHex)
ELEMENT_COLOR_MODEL=\(elementColors.modelHex)
ELEMENT_COLOR_PROFILE=\(elementColors.profileHex)
ELEMENT_COLOR_CONTEXT=\(elementColors.contextHex)
ELEMENT_COLOR_SEPARATOR=\(elementColors.separatorHex)
ELEMENT_COLOR_USAGE=\(elementColors.usageBaseHex ?? "")
ELEMENT_COLOR_PACE=\(elementColors.paceBaseHex ?? "")
ELEMENT_COLOR_WEEKLY=\(elementColors.weeklyBaseHex ?? "")
ELEMENT_COLOR_EXTRA=\(elementColors.extraUsageBaseHex ?? "")
"""

        try config.write(to: configPath, atomically: true, encoding: .utf8)

        // Debug: Log what was written
        print("[StatuslineService] Config written to: \(configPath.path)")
        print("[StatuslineService] Config content:\n\(config)")
    }

    /// Updates only the profile name in the statusline config file.
    /// Called during profile switches to keep the config in sync.
    func updateProfileNameInConfig(_ profileName: String) throws {
        let configPath = Constants.ClaudePaths.claudeDirectory
            .appendingPathComponent("statusline-config.txt")

        guard FileManager.default.fileExists(atPath: configPath.path) else { return }

        var content = try String(contentsOf: configPath, encoding: .utf8)

        if let range = content.range(of: #"PROFILE_NAME="[^"]*""#, options: .regularExpression) {
            content.replaceSubrange(range, with: "PROFILE_NAME=\"\(profileName)\"")
        } else {
            content += "\nPROFILE_NAME=\"\(profileName)\"\n"
        }

        try content.write(to: configPath, atomically: true, encoding: .utf8)
    }

    /// Enables or disables statusline in Claude Code settings.json
    /// When enabling, also injects the session key into the Swift script
    /// When disabling, removes the session key from the Swift script
    func updateClaudeCodeSettings(enabled: Bool) throws {
        let settingsPath = Constants.ClaudePaths.claudeDirectory
            .appendingPathComponent("settings.json")

        let homeDir = Constants.ClaudePaths.homeDirectory.path
        let commandPath = "\(homeDir)/.claude/statusline-command.sh"

        if enabled {
            // Install scripts with session key injection
            try installScripts(injectSessionKey: true)

            // Update settings.json
            var settings: [String: Any] = [:]

            if FileManager.default.fileExists(atPath: settingsPath.path) {
                let existingData = try Data(contentsOf: settingsPath)
                if let existing = try JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
                    settings = existing
                }
            }

            settings["statusLine"] = [
                "type": "command",
                "command": "bash \(commandPath)"
            ]

            let jsonData = try JSONSerialization.data(withJSONObject: settings, options: .prettyPrinted)
            try jsonData.write(to: settingsPath)
        } else {
            // Remove session key from Swift script
            try removeSessionKeyFromScript()

            // Update settings.json
            if FileManager.default.fileExists(atPath: settingsPath.path) {
                let existingData = try Data(contentsOf: settingsPath)
                if var settings = try JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
                    settings.removeValue(forKey: "statusLine")

                    let jsonData = try JSONSerialization.data(withJSONObject: settings, options: .prettyPrinted)
                    try jsonData.write(to: settingsPath)
                }
            }
        }
    }

    // MARK: - Status

    var isInstalled: Bool {
        let swiftScript = Constants.ClaudePaths.claudeDirectory
            .appendingPathComponent("fetch-claude-usage.swift")

        let bashScript = Constants.ClaudePaths.claudeDirectory
            .appendingPathComponent("statusline-command.sh")

        return FileManager.default.fileExists(atPath: swiftScript.path) &&
               FileManager.default.fileExists(atPath: bashScript.path)
    }

    /// Writes usage data to cache file for fast bash script access
    func writeUsageCache(usage: ClaudeUsage, profileName: String? = nil) {
        let cachePath = Constants.ClaudePaths.claudeDirectory
            .appendingPathComponent(".statusline-usage-cache")

        let formatter = ISO8601DateFormatter()
        // Without a session limit the "Usage:" segment shows weekly instead
        let utilization = usage.hasSessionLimit ? usage.effectiveSessionPercentage : usage.weeklyPercentage
        // Empty when the provider reported no reset (#391): the script then uses the
        // reset Claude Code passes on stdin instead of a made-up one.
        let resetsAt = usage.hasSessionLimit ? usage.knownSessionResetTime : usage.knownWeeklyResetTime
        var cacheContent = """
        UTILIZATION=\(Int(utilization))
        RESETS_AT=\(resetsAt.map { formatter.string(from: $0) } ?? "")
        TIMESTAMP=\(Int(Date().timeIntervalSince1970))
        """

        if let name = profileName {
            cacheContent += "\nPROFILE_NAME=\(name)"
        }

        let weeklyPct = Int(usage.weeklyPercentage)
        cacheContent += "\nWEEKLY_UTILIZATION=\(weeklyPct)"
        cacheContent += "\nWEEKLY_RESETS_AT=\(usage.knownWeeklyResetTime.map { formatter.string(from: $0) } ?? "")"

        // Only accounts with a Fable weekly limit report one (#323)
        if usage.fableWeeklyTokensUsed > 0 || usage.fableWeeklyPercentage > 0 || usage.fableWeeklyResetTime != nil {
            cacheContent += "\nFABLE_UTILIZATION=\(Int(usage.fableWeeklyPercentage))"
        }

        if let costUsed = usage.costUsed, let costLimit = usage.costLimit, let costCurrency = usage.costCurrency, costLimit > 0 {
            let usedStr = String(format: "%.2f", costUsed / 100.0)
            let limitStr = String(format: "%.2f", costLimit / 100.0)
            cacheContent += "\nCOST_USED=\(usedStr)"
            cacheContent += "\nCOST_LIMIT=\(limitStr)"
            cacheContent += "\nCOST_CURRENCY=\(costCurrency)"
        }

        try? cacheContent.write(to: cachePath, atomically: true, encoding: .utf8)
    }

    /// Updates scripts only if already installed (installation is optional)
    func updateScriptsIfInstalled() throws {
        // Script files left behind after the statusline was reset, or while the user
        // runs a statusline of their own, are not touched: refreshing them would put
        // the session key back on disk for a feature that is switched off (#191).
        guard isInstalled, isEnabledInClaudeSettings else { return }
        try installScripts(injectSessionKey: true)
    }

    /// Whether Claude Code's settings.json currently runs this app's statusline.
    var isEnabledInClaudeSettings: Bool {
        let settingsPath = Constants.ClaudePaths.claudeDirectory.appendingPathComponent("settings.json")
        guard let data = try? Data(contentsOf: settingsPath),
              let settings = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return Self.statusLineUsesOurScript(settings)
    }

    static func statusLineUsesOurScript(_ settings: [String: Any]) -> Bool {
        guard let statusLine = settings["statusLine"] as? [String: Any],
              let command = statusLine["command"] as? String else {
            return false
        }
        return command.contains("statusline-command.sh")
    }

    /// Checks if active profile has a valid session key
    func hasValidSessionKey() -> Bool {
        guard let activeProfile = ProfileManager.shared.cliSwapProfile,
              let key = activeProfile.claudeSessionKey else {
            return false
        }

        // Use professional validator for comprehensive validation
        let validator = SessionKeyValidator()
        return validator.isValid(key)
    }
}

// MARK: - StatuslineError

enum StatuslineError: Error, LocalizedError {
    case noActiveProfile
    case sessionKeyNotFound
    case organizationNotConfigured
    case providerNotSupported

    var errorDescription: String? {
        switch self {
        case .noActiveProfile:
            return "No active profile found. Please create or select a profile first."
        case .sessionKeyNotFound:
            return "Session key not found in active profile. Please configure your session key first."
        case .organizationNotConfigured:
            return "Organization not configured in active profile. Please select an organization in the app settings."
        case .providerNotSupported:
            return "The statusline requires a profile on a provider with Claude Code support. Switch to an Anthropic profile and try again."
        }
    }
}
