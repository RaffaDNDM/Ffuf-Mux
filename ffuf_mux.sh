#!/bin/bash

MODE="$1"
shift

SESSION_PREFIX="ffufmux"

TARGET_DIR="targets"
THREADS=5
RATE=30
SESSION_PER="domain" # Default mode: "domain" or "file"
SPLIT_INTO=0         # Default: 0 means do not split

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
    --session-per)
      if [[ "$2" == "domain" || "$2" == "file" ]]; then
        SESSION_PER="$2"
      else
        echo "Error: --session-per must be 'domain' or 'file'"
        exit 1
      fi
      shift 2
      ;;
    --split-into)
      SPLIT_INTO="$2"
      if ! [[ "$SPLIT_INTO" =~ ^[0-9]+$ ]] || [ "$SPLIT_INTO" -le 0 ]; then
        echo "Error: --split-into must be a positive integer"
        exit 1
      fi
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

# Basic constraints validation
if [ "$SPLIT_INTO" -gt 0 ] && [[ "$SESSION_PER" != "file" ]]; then
  echo "Error: --split-into can only be used when --session-per is set to 'file'"
  exit 1
fi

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

sanitize_string() {
  echo "$1" | sed 's|https\?://||; s|[:/.]|_|g'
}

build_command() {
  local url="$1"
  local wl="$2"
  local CMD="./ffuf_content_discovery.sh -u \"$url\" -w \"$wl\" -t $THREADS -r $RATE"
  for header in "${HEADERS_ARRAY[@]}"; do
    CMD="$CMD -H \"$header\""
  done
  echo "$CMD"
}

process_url() {
  local url="$1"
  local safe_url
  safe_url=$(sanitize_string "$url")

  if [[ "$USE_GENERIC" = true ]]; then
    for wl in "${GENERIC_ARRAY[@]}"; do
      wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
      session_name="${SESSION_PREFIX}_${safe_url}_${wl_name}"
      if session_exists "$session_name"; then echo "Session exists, skipping: $session_name"; continue; fi

      echo "Starting session: $session_name"
      CMD=$(build_command "$url" "$wl")
      tmux new-session -d -s "$session_name" bash -c "$CMD"
    done
  else
    for wl in "${FILES_ARRAY[@]}"; do
      wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
      session_name="${SESSION_PREFIX}_files_${safe_url}_${wl_name}"
      if session_exists "$session_name"; then echo "Session exists, skipping: $session_name"; continue; fi

      echo "Starting session: $session_name"
      CMD=$(build_command "$url" "$wl")
      tmux new-session -d -s "$session_name" bash -c "$CMD"
    done

    for wl in "${DIRS_ARRAY[@]}"; do
      wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
      session_name="${SESSION_PREFIX}_dir_${safe_url}_${wl_name}"
      if session_exists "$session_name"; then echo "Session exists, skipping: $session_name"; continue; fi

      echo "Starting session: $session_name"
      CMD=$(build_command "$url" "$wl")
      tmux new-session -d -s "$session_name" bash -c "$CMD"
    done
  fi
}

# Helper function to spawn the composite sequential loop inside a tmux session
spawn_sequential_tmux() {
  local base_session_name="$1"
  local -n urls_ref="$2" # Bash nameref to pass array safely
  local wl="$3"

  if session_exists "$base_session_name"; then
    echo "Session exists, skipping: $base_session_name"
    return
  fi

  echo "Starting session: $base_session_name"
  CMD_BLOCK=""
  for url in "${urls_ref[@]}"; do
    CMD_BLOCK="$CMD_BLOCK $(build_command "$url" "$wl");"
  done
  tmux new-session -d -s "$base_session_name" bash -c "$CMD_BLOCK"
}

start_sessions() {
  # Direct URL execution overrides folder processing
  if [[ ${#URL_ARRAY[@]} -gt 0 ]]; then
    for url in "${URL_ARRAY[@]}"; do
      process_url "$url"
    done
    echo "All ffufmux sessions started!"
    return
  fi

  if [[ ! -d "$TARGET_DIR" ]]; then
    echo "Target directory does not exist: $TARGET_DIR"
    exit 1
  fi

  # -------------------------------------------------------------
  # NEW LOGIC: SPLIT-INTO MODE ENABLED
  # -------------------------------------------------------------
  if [[ "$SESSION_PER" == "file" ]] && [ "$SPLIT_INTO" -gt 0 ]; then
    echo "Reading and combining all targets into memory..."

    # Core aggregation array
    all_urls=()

    # Gather every valid target across all files in the directory
    while read -r target_file; do
      while IFS= read -r url || [[ -n "$url" ]]; do
        [[ -z "$url" || "$url" =~ ^# ]] && continue
        # Clean potential carriage returns
        url=$(echo "$url" | tr -d '\r')
        all_urls+=("$url")
      done < "$target_file"
    done < <(find "$TARGET_DIR" -maxdepth 1 -type f)

    # Remove duplicate targets to prevent wasting resources
    IFS=$'\n' all_urls=($(sort -u <<<"${all_urls[*]}")); unset IFS

    total_urls=${#all_urls[@]}
    if [ "$total_urls" -eq 0 ]; then
      echo "No targets found to scan."
      exit 0
    fi

    echo "Found $total_urls unique targets. Distributing across $SPLIT_INTO split chunks..."

    # Create arrays to hold URLs dynamically for each chunk
    for (( i=0; i<SPLIT_INTO; i++ )); do
      eval "chunk_$i=()"
    done

    # Distribute the URLs sequentially/evenly among the chunks
    for (( idx=0; idx<total_urls; idx++ )); do
      chunk_num=$(( idx % SPLIT_INTO ))
      url_val="${all_urls[$idx]}"
      eval "chunk_${chunk_num}+=(\"\$url_val\")"
    done

    # Launch tmux sessions for each computed chunk
    if [[ "$USE_GENERIC" = true ]]; then
      for wl in "${GENERIC_ARRAY[@]}"; do
        wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
        for (( c=0; c<SPLIT_INTO; c++ )); do
          eval "local -n current_chunk=chunk_$c"
          if [ ${#current_chunk[@]} -eq 0 ]; then continue; fi
          session_name="${SESSION_PREFIX}_split_chunk_${c}_${wl_name}"
          spawn_sequential_tmux "$session_name" current_chunk "$wl"
        done
      done
    else
      # Process Files Wordlists
      for wl in "${FILES_ARRAY[@]}"; do
        wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
        for (( c=0; c<SPLIT_INTO; c++ )); do
          eval "local -n current_chunk=chunk_$c"
          if [ ${#current_chunk[@]} -eq 0 ]; then continue; fi
          session_name="${SESSION_PREFIX}_split_files_chunk_${c}_${wl_name}"
          spawn_sequential_tmux "$session_name" current_chunk "$wl"
        done
      done

      # Process Dirs Wordlists
      for wl in "${DIRS_ARRAY[@]}"; do
        wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
        for (( c=0; c<SPLIT_INTO; c++ )); do
          eval "local -n current_chunk=chunk_$c"
          if [ ${#current_chunk[@]} -eq 0 ]; then continue; fi
          session_name="${SESSION_PREFIX}_split_dirs_chunk_${c}_${wl_name}"
          spawn_sequential_tmux "$session_name" current_chunk "$wl"
        done
      done
    fi

  # -------------------------------------------------------------
  # STANDARD MODES (NATIVE FILE OR INDIVIDUAL DOMAINS)
  # -------------------------------------------------------------
  else
    find "$TARGET_DIR" -maxdepth 1 -type f | while read -r target_file; do
      file_name=$(sanitize_string "$(basename "$target_file")")

      if [[ "$SESSION_PER" == "file" ]]; then
        # Compile lists inside files sequentially for this individual file session
        file_urls=()
        while IFS= read -r url || [[ -n "$url" ]]; do
          [[ -z "$url" || "$url" =~ ^# ]] && continue
          file_urls+=($(echo "$url" | tr -d '\r'))
        done < "$target_file"

        if [ ${#file_urls[@]} -eq 0 ]; then continue; fi

        if [[ "$USE_GENERIC" = true ]]; then
          for wl in "${GENERIC_ARRAY[@]}"; do
            wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
            spawn_sequential_tmux "${SESSION_PREFIX}_file_${file_name}_${wl_name}" file_urls "$wl"
          done
        else
          for wl in "${FILES_ARRAY[@]}"; do
            wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
            spawn_sequential_tmux "${SESSION_PREFIX}_file_files_${file_name}_${wl_name}" file_urls "$wl"
          done
          for wl in "${DIRS_ARRAY[@]}"; do
            wl_name="$(basename "$wl" | sed 's/\.[^.]*$//')"
            spawn_sequential_tmux "${SESSION_PREFIX}_file_dirs_${file_name}_${wl_name}" file_urls "$wl"
          done
        fi
      else
        # Old mode: One tmux session per individual domain
        while IFS= read -r url || [[ -n "$url" ]]; do
          [[ -z "$url" || "$url" =~ ^# ]] && continue
          process_url "$url"
        done < "$target_file"
      fi
    done
  fi

  echo "All ffufmux sessions started!"
}

control_sessions() {
  list_ffufmux_sessions | while read -r session; do
    echo "Triggering: $session"
    tmux send-keys -t "$session" C-m
  done
}

kill_sessions() {
  list_ffufmux_sessions | while read -r session; do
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
    echo "  $0 start [--targets DIR] [--session-per domain|file] [--split-into <num>] [options]"
    echo "  $0 pause"
    echo "  $0 restart"
    echo "  $0 kill"
    exit 1
    ;;
esac