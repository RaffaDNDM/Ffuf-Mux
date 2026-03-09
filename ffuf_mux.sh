#!/bin/bash

MODE="$1"
shift

SESSION_PREFIX="ffufmux"

TARGET_DIR="targets"
THREADS=5
RATE=30

DEFAULT_FILES_WL="/usr/share/seclists/Discovery/Web-Content/raft-medium-files.txt"
DEFAULT_DIRS_WL="/usr/share/seclists/Discovery/Web-Content/raft-medium-directories.txt"

FILES_ARRAY=()
DIRS_ARRAY=()
GENERIC_ARRAY=()
HEADERS_ARRAY=()
URL_ARRAY=()

# -------------------------
# Argument Parsing
# -------------------------
while [[ $# -gt 0 ]]; do
  case "$1" in
    --targets)
      TARGET_DIR="$2"
      shift 2
      ;;
    --url)
      URL_ARRAY+=("$2")
      shift 2
      ;;
    --files)
      FILES_ARRAY+=("$2")
      shift 2
      ;;
    --dirs)
      DIRS_ARRAY+=("$2")
      shift 2
      ;;
    --wordlist)
      GENERIC_ARRAY+=("$2")
      shift 2
      ;;
    --header)
      HEADERS_ARRAY+=("$2")
      shift 2
      ;;
    --threads)
      THREADS="$2"
      shift 2
      ;;
    --rate)
      RATE="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1"
      exit 1
      ;;
  esac
done

USE_GENERIC=false
if [[ ${#GENERIC_ARRAY[@]} -gt 0 ]]; then
  USE_GENERIC=true
fi

if [[ "$USE_GENERIC" = false ]]; then
  [[ ${#FILES_ARRAY[@]} -eq 0 ]] && FILES_ARRAY+=("$DEFAULT_FILES_WL")
  [[ ${#DIRS_ARRAY[@]} -eq 0 ]] && DIRS_ARRAY+=("$DEFAULT_DIRS_WL")
fi

session_exists() {
  tmux has-session -t "$1" 2>/dev/null
}

list_ffufmux_sessions() {
  tmux list-sessions -F '#S' 2>/dev/null | grep "^${SESSION_PREFIX}_"
}

sanitize_url() {
  echo "$1" | sed 's|https\?://||; s|[:/.]|_|g'
}

process_url() {
  local url="$1"
  local safe_url
  safe_url=$(sanitize_url "$url")

  if [[ "$USE_GENERIC" = true ]]; then
    for wl in "${GENERIC_ARRAY[@]}"; do
      wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
      session_name="${SESSION_PREFIX}_${safe_url}_${wl_name}"

      if session_exists "$session_name"; then
        echo "Session exists, skipping: $session_name"
        continue
      fi

      echo "Starting session: $session_name"

      # Build command string
      CMD="./ffuf_content_discovery.sh -u \"$url\" -w \"$wl\" -t $THREADS -r $RATE"
      for header in "${HEADERS_ARRAY[@]}"; do
        CMD="$CMD -H \"$header\""
      done

      # Launch in tmux using bash -c
      tmux new-session -d -s "$session_name" bash -c "$CMD"
    done
  else
    for wl in "${FILES_ARRAY[@]}"; do
      wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
      session_name="${SESSION_PREFIX}_files_${safe_url}_${wl_name}"

      if session_exists "$session_name"; then
        echo "Session exists, skipping: $session_name"
        continue
      fi

      echo "Starting session: $session_name"
      CMD="./ffuf_content_discovery.sh -u \"$url\" -w \"$wl\" -t $THREADS -r $RATE"
      for header in "${HEADERS_ARRAY[@]}"; do
        CMD="$CMD -H \"$header\""
      done
      tmux new-session -d -s "$session_name" bash -c "$CMD"
    done

    for wl in "${DIRS_ARRAY[@]}"; do
      wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
      session_name="${SESSION_PREFIX}_dir_${safe_url}_${wl_name}"

      if session_exists "$session_name"; then
        echo "Session exists, skipping: $session_name"
        continue
      fi

      echo "Starting session: $session_name"
      CMD="./ffuf_content_discovery.sh -u \"$url\" -w \"$wl\" -t $THREADS -r $RATE"
      for header in "${HEADERS_ARRAY[@]}"; do
        CMD="$CMD -H \"$header\""
      done
      tmux new-session -d -s "$session_name" bash -c "$CMD"
    done
  fi
}

start_sessions() {
  # If URLs provided directly → use them
  if [[ ${#URL_ARRAY[@]} -gt 0 ]]; then
    for url in "${URL_ARRAY[@]}"; do
      process_url "$url"
    done
    echo "All ffufmux sessions started!"
    return
  fi

  # Otherwise fallback to targets folder
  if [[ ! -d "$TARGET_DIR" ]]; then
    echo "Target directory does not exist: $TARGET_DIR"
    exit 1
  fi

  for target_file in "$TARGET_DIR"/*.txt; do
    [[ -f "$target_file" ]] || continue
    while IFS= read -r url; do
      [[ -z "$url" ]] && continue
      process_url "$url"
    done < "$target_file"
  done

  echo "All ffufmux sessions started!"
}

control_sessions() {
  list_ffufmux_sessions | while read session; do
    echo "Triggering: $session"
    tmux send-keys -t "$session" C-m
  done
}

kill_sessions() {
  list_ffufmux_sessions | while read session; do
    echo "Killing: $session"
    tmux kill-session -t "$session"
  done
}

case "$MODE" in
  start)
    start_sessions
    ;;
  pause|restart)
    control_sessions
    ;;
  kill)
    kill_sessions
    ;;
  *)
    echo "Usage:"
    echo "  $0 start [--url URL] [--targets DIR] [options]"
    echo "  $0 pause"
    echo "  $0 restart"
    echo "  $0 kill"
    exit 1
    ;;
esac