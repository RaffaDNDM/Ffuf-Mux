#!/bin/bash

usage() {
    echo "Usage: $0 -u <url_or_file> -w <wordlist> [-t <threads>] [-r <rate>] [-H \"Header: value\"]"
    echo
    echo "  -u <url_or_file>     : Single URL OR file containing URLs"
    echo "  -w <wordlist>        : Wordlist file"
    echo "  -t <threads>         : Threads (default: 5)"
    echo "  -r <rate>            : Max request rate (default: 30)"
    echo "  -H \"Header: value\"  : Custom HTTP header (repeatable)"
    exit 1
}

THREADS=5
RATE=30
HEADERS=()

while getopts "u:w:t:r:H:" opt; do
    case "$opt" in
        u) URL_INPUT="$OPTARG" ;;
        w) WORDLIST="$OPTARG" ;;
        t) THREADS="$OPTARG" ;;
        r) RATE="$OPTARG" ;;
        H) HEADERS+=("$OPTARG") ;;
        *) usage ;;
    esac
done

if [ -z "$URL_INPUT" ] || [ -z "$WORDLIST" ]; then
    echo "Error: Missing required arguments"
    usage
fi

if [ ! -f "$WORDLIST" ]; then
    echo "Error: Wordlist file '$WORDLIST' does not exist."
    exit 3
fi

# -------------------------
# Detect mode (file or single URL)
# -------------------------
URLS=()

if [ -f "$URL_INPUT" ]; then
    # File mode
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        URLS+=("$line")
    done < "$URL_INPUT"
else
    # Single URL mode
    URLS+=("$URL_INPUT")
fi

# -------------------------
# Prepare wordlist naming
# -------------------------
WORDLIST_NAME=$(basename "$WORDLIST")
WL_CLEAN=$(echo "$WORDLIST_NAME" | sed 's/\.[^.]*$//')

# -------------------------
# Ensure results folder
# -------------------------
mkdir -p "./results"

# -------------------------
# Build header arguments
# -------------------------
HEADER_ARGS=()
for header in "${HEADERS[@]}"; do
    HEADER_ARGS+=(-H "$header")
done

# -------------------------
# Start fuzzing
# -------------------------
for url in "${URLS[@]}"; do

    echo "Fuzzing $url"

    SAFE_URL=$(echo "$url" | sed 's|https\?://||; s|[:/.]|_|g')
    OUTPUT_FILE="./results/${SAFE_URL}_${WL_CLEAN}.csv"

    ffuf \
        -u "$url/FUZZ" \
        -ac \
        -w "$WORDLIST" \
        -t "$THREADS" \
        -rate "$RATE" \
        -o "$OUTPUT_FILE" \
        -of csv \
        -r \
        -v \
        "${HEADER_ARGS[@]}"

done