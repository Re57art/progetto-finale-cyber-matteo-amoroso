#!/usr/bin/env bash
set -euo pipefail

# ---------- Defaults ----------
NUM_REQUESTS=1000
MAX_PARALLEL_REQUESTS=200
PAYLOAD_SIZE=50000

MIN_TIMEOUT="${MIN_TIMEOUT:-2}"
MAX_TIMEOUT="${MAX_TIMEOUT:-30}"
TIMEOUT_MULTIPLIER="${TIMEOUT_MULTIPLIER:-3}"

MIN_FREE_MEMORY_MB="${MIN_FREE_MEMORY_MB:-512}"
MEMORY_CHECK_INTERVAL="${MEMORY_CHECK_INTERVAL:-10}"


MONITOR_INTERVAL=1
HTTP_HEADER_OVERHEAD_BYTES=500

RUN_ID="$(date '+%Y%m%d-%H%M%S')"
RESULTS_FILE="load-test-${RUN_ID}.csv"

if [[ -t 1 && "${TERM:-dumb}" != "dumb" ]]; then
    cat << "LOGO"

[0;97m▄─▄[0;37m [0;97m▄[0;37m   [0;97m▄─▄[0;37m [0;97m▄─▄[0;37m [0;97m▄[0;37m [0;97m▄[0;37m [0;97m▄─▄─▄[0;37m [0;97m─▄─[0;37m [0;97m──▄[0;37m [0;97m▄─▄[0m
[0;97;47m▓[0;97m─▌[0;37m [0;97;47m▓[0;37m   [0;97;47m▓[0;97m─[0;97;47m▓[0;37m [0;97;47m▓[0;37m   [0;97;47m▓[0;97m─▀[0;37m   [0;97;47m▓[0;37m    [0;97;47m▓[0;37m  [0;97;47m▓[0;37m [0;97;47m▓[0;37m [0;97;47m▓[0;97m─[0;37m [0m
[0;97m▀─▀[0;37m [0;97m▀─▀[0;37m [0;97m▀[0;37m [0;97m▀[0;37m [0;97m▀─▀[0;37m [0;97m▀[0;37m [0;97m▀[0;37m   [0;97m▀[0;37m   [0;97m─▀─[0;37m [0;97m──▀[0;37m [0;97m▀─▀[0m
                               by M.A.

LOGO
else
    printf '  BlackTide\n  by M.A.\n\n'
fi

# ---------- Terminal UI ----------
if [[ -t 1 && "${TERM:-dumb}" != "dumb" ]]; then
    BOLD=$'\033[1m'; DIM=$'\033[2m'; CYAN=$'\033[36m'; BLUE=$'\033[34m'
    GREEN=$'\033[32m'; YELLOW=$'\033[33m'; RED=$'\033[31m'; RESET=$'\033[0m'
    CLEAR_LINE=$'\033[2K\r'
else
    BOLD=''; DIM=''; CYAN=''; BLUE=''; GREEN=''; YELLOW=''; RED=''; RESET=''; CLEAR_LINE=''
fi

section() {
    printf '\n%s%s%s\n' "$BOLD$CYAN" "$1" "$RESET"
    printf '%s────────────────────────────────────────────────────────%s\n' "$DIM" "$RESET"
}

progress_bar() {
    local done="$1" total="$2" width=24 filled i bar=''
    (( total > 0 )) || total=1
    filled=$(( done * width / total ))
    (( filled > width )) && filled=$width
    for ((i=0; i<width; i++)); do
        if (( i < filled )); then bar+="█"; else bar+="░"; fi
    done
    printf '%s' "$bar"
}

# ---------- Helpers ----------
usage() {
    cat <<EOF
Usage: $0 [URL] [-r requests] [-p parallel] [-s payload_bytes]

Arguments:
  URL                    Target URL, e.g. http://cyber.blog:8000/articles/search

Options:
  -r NUM_REQUESTS        Total requests (default: $NUM_REQUESTS)
  -p MAX_PARALLEL        Maximum concurrent requests (default: $MAX_PARALLEL_REQUESTS)
  -s PAYLOAD_SIZE        Random payload size in bytes (default: $PAYLOAD_SIZE)
  -h                     Show this help

Environment overrides:
  MIN_TIMEOUT            Minimum adaptive timeout in seconds (default: $MIN_TIMEOUT)
  MAX_TIMEOUT            Maximum adaptive timeout in seconds (default: $MAX_TIMEOUT)
  TIMEOUT_MULTIPLIER     Baseline response-time multiplier (default: $TIMEOUT_MULTIPLIER)
  MIN_FREE_MEMORY_MB     Pause below this estimated available memory (default: $MIN_FREE_MEMORY_MB)
EOF
}

log() {
    printf '%s%s%s %s•%s %s\n' "$DIM" "$(date '+%H:%M:%S')" "$RESET" "$CYAN" "$RESET" "$*"
}

validate_positive_integer() {
    local name="$1"
    local value="$2"

    if [[ ! "$value" =~ ^[1-9][0-9]*$ ]]; then
        echo "Error: $name must be a positive integer (got: '$value')." >&2
        exit 1
    fi
}

# ---------- Parse URL and options ----------
URL=""

# Remove it before getopts so options can appear after it.
if [[ $# -gt 0 && "$1" != -* ]]; then
    URL="$1"
    shift
fi

while getopts ":r:p:s:h" opt; do
    case "$opt" in
        r) NUM_REQUESTS="$OPTARG" ;;
        p) MAX_PARALLEL_REQUESTS="$OPTARG" ;;
        s) PAYLOAD_SIZE="$OPTARG" ;;
        h) usage; exit 0 ;;
        \?) echo "Error: invalid option -$OPTARG" >&2; usage >&2; exit 1 ;;
        :)  echo "Error: option -$OPTARG requires a value." >&2; usage >&2; exit 1 ;;
    esac
done

# ---------- Prompt for missing URL ----------
if [ -z "$URL" ]; then
    read -rp "Enter the target URL: " URL
fi

# ---------- Validate inputs ----------
validate_positive_integer "NUM_REQUESTS" "$NUM_REQUESTS"
validate_positive_integer "MAX_PARALLEL_REQUESTS" "$MAX_PARALLEL_REQUESTS"
validate_positive_integer "PAYLOAD_SIZE" "$PAYLOAD_SIZE"
validate_positive_integer "MIN_TIMEOUT" "$MIN_TIMEOUT"
validate_positive_integer "MAX_TIMEOUT" "$MAX_TIMEOUT"
validate_positive_integer "TIMEOUT_MULTIPLIER" "$TIMEOUT_MULTIPLIER"
validate_positive_integer "MIN_FREE_MEMORY_MB" "$MIN_FREE_MEMORY_MB"

if (( MAX_TIMEOUT < MIN_TIMEOUT )); then
    echo "Error: MAX_TIMEOUT cannot be lower than MIN_TIMEOUT." >&2
    exit 1
fi

# ---------- Memory guard ----------
available_memory_mb() {
    case "$(uname -s)" in
        Linux)
            awk '/^MemAvailable:/ { print int($2 / 1024); exit }' /proc/meminfo
            ;;

        Darwin)
            local page_size
            page_size="$(vm_stat | sed -nE 's/.*page size of ([0-9]+) bytes.*/\1/p')"

            vm_stat | awk -v page_size="$page_size" '
                /Pages free:/ || /Pages inactive:/ || /Pages speculative:/ {
                    gsub(/[.]/, "", $3)
                    pages += $3
                }
                END {
                    if (page_size > 0) {
                        print int(pages * page_size / 1048576)
                    } else {
                        exit 1
                    }
                }
            '
            ;;

        *)
            return 1
            ;;
    esac
}

check_memory() {
    local available

    while true; do
        if ! available="$(available_memory_mb)"; then
            echo "Error: unable to determine available memory on this operating system." >&2
            return 1
        fi

        log "Estimated available memory: ${available} MB"

        if (( available >= MIN_FREE_MEMORY_MB )); then
            return 0
        fi

        log "Low memory: below ${MIN_FREE_MEMORY_MB} MB."
        log "Pausing for ${MEMORY_CHECK_INTERVAL}s. Press Ctrl+C to stop."
        sleep "$MEMORY_CHECK_INTERVAL"
    done
}

check_memory

# ---------- Adaptive timeout ----------
measure_baseline_ms() {
    local elapsed

    elapsed="$(curl -sS -G \
        --data-urlencode "query=adaptive-timeout-probe" \
        -o /dev/null \
        -w '%{time_total}' \
        "$URL" 2>/dev/null || true)"

    if [ -z "$elapsed" ]; then
        printf '0\n'
        return
    fi

    awk -v seconds="$elapsed" 'BEGIN { printf "%d", seconds * 1000 }'
}

BASELINE_MS="$(measure_baseline_ms)"

if (( BASELINE_MS == 0 )); then
    REQUEST_TIMEOUT="$MAX_TIMEOUT"
    log "Could not measure baseline response; using maximum timeout: ${MAX_TIMEOUT}s."
else
    REQUEST_TIMEOUT=$(( BASELINE_MS * TIMEOUT_MULTIPLIER / 1000 ))

    if (( REQUEST_TIMEOUT < MIN_TIMEOUT )); then
        REQUEST_TIMEOUT="$MIN_TIMEOUT"
    fi

    if (( REQUEST_TIMEOUT > MAX_TIMEOUT )); then
        REQUEST_TIMEOUT="$MAX_TIMEOUT"
    fi

    log "Baseline response time: ${BASELINE_MS} ms"
    log "Adaptive request timeout: ${REQUEST_TIMEOUT}s"
fi

# ---------- Payload ----------
log "Generating ${PAYLOAD_SIZE}-byte random payload..."
LARGE_PAYLOAD="$(head -c "$PAYLOAD_SIZE" /dev/urandom | base64 | tr -d '\n')"

# ---------- Request function ----------
send_request() {
    local response status elapsed

    response="$(curl -sS -G \
        --max-time "$REQUEST_TIMEOUT" \
        --data-urlencode "query=$LARGE_PAYLOAD" \
        -o /dev/null \
        -w '%{http_code} %{time_total}' \
        "$URL" 2>/dev/null || true)"

    status="${response%% *}"
    elapsed="${response##* }"

    printf '%s,%s,%s,%s,%s\n' \
        "$(date '+%Y-%m-%d %H:%M:%S')" \
        "${request_id:-0}" \
        "${status:-000}" \
        "${elapsed:-0}" \
        "$PAYLOAD_SIZE"
}

export -f send_request
export URL LARGE_PAYLOAD REQUEST_TIMEOUT PAYLOAD_SIZE

# ---------- Traffic tracking ----------
total_bytes_per_request=$(( PAYLOAD_SIZE + HTTP_HEADER_OVERHEAD_BYTES ))

START_TIME=$(date +%s)
LAST_COMPLETED=0
LAST_SAMPLE_TIME="$START_TIME"
CUMULATIVE_BYTES=0
DASHBOARD_STARTED=0

cleanup() {
    log "Stopping load test..."
    kill 0 2>/dev/null || true
    wait 2>/dev/null || true
    log "Partial results saved to: $RESULTS_FILE"
    exit 130
}
trap cleanup INT TERM

section "RUN CONFIGURATION"
log "Target: $URL"
log "Requests: $NUM_REQUESTS  •  Workers: up to $MAX_PARALLEL_REQUESTS"
log "Payload: ${PAYLOAD_SIZE} bytes  •  Timeout: ${REQUEST_TIMEOUT}s"
log "CSV: $RESULTS_FILE"
log "Live monitor refreshes every ${MONITOR_INTERVAL}s. Press Ctrl+C to stop."

# ---------- Results CSV ----------
{
    echo "request_timestamp,request_id,server_http_status,response_total_seconds,request_payload_bytes"
} > "$RESULTS_FILE"

seq 1 "$NUM_REQUESTS" |
    xargs -P "$MAX_PARALLEL_REQUESTS" -I{} bash -c '
        request_id="{}"
        export request_id
        send_request
    ' >> "$RESULTS_FILE" &
XARGS_PID=$!

# ---------- Live monitor ----------
while kill -0 "$XARGS_PID" 2>/dev/null; do
    sleep "$MONITOR_INTERVAL"

    NOW=$(date +%s)
    ELAPSED=$((NOW - START_TIME))

    if [ -f "$RESULTS_FILE" ]; then
        # Subtract one line for the CSV header.
        COMPLETED=$(($(wc -l < "$RESULTS_FILE" | tr -d ' ') - 1))
    else
        COMPLETED=0
    fi

    if (( COMPLETED < 0 )); then
        COMPLETED=0
    fi

    INTERVAL_COMPLETED=$((COMPLETED - LAST_COMPLETED))
    INTERVAL_SECONDS=$((NOW - LAST_SAMPLE_TIME))

    if (( INTERVAL_SECONDS > 0 )); then
        RPS=$((INTERVAL_COMPLETED / INTERVAL_SECONDS))
    else
        RPS=0
    fi

    REMAINING=$((NUM_REQUESTS - COMPLETED))

    if (( REMAINING > MAX_PARALLEL_REQUESTS )); then
        WORKERS=$MAX_PARALLEL_REQUESTS
    elif (( REMAINING < 0 )); then
        WORKERS=0
    else
        WORKERS=$REMAINING
    fi

    INTERVAL_BYTES=$((INTERVAL_COMPLETED * total_bytes_per_request))
    CUMULATIVE_BYTES=$((CUMULATIVE_BYTES + INTERVAL_BYTES))

    OUTBOUND_MBPS=$(awk -v b="$INTERVAL_BYTES" -v s="$INTERVAL_SECONDS" \
        'BEGIN { if (s > 0) printf "%.2f", (b * 8) / s / 1000000; else print "0.00" }')

    CUMULATIVE_MB=$(awk -v b="$CUMULATIVE_BYTES" \
        'BEGIN { printf "%.2f", b / 1048576 }')

    # Server-response metrics from the per-request CSV.
    read -r OK_COUNT CLIENT_ERRORS SERVER_ERRORS FAILED_COUNT AVG_RESPONSE_MS <<EOF
$(awk -F, '
    NR > 1 {
        status = $3
        response_seconds = $4 + 0

        total_response_seconds += response_seconds
        response_count++

        if (status ~ /^2/) ok++
        else if (status ~ /^4/) client_errors++
        else if (status ~ /^5/) server_errors++
        else if (status == "000") failed++
    }
    END {
        avg_ms = 0
        if (response_count > 0) {
            avg_ms = total_response_seconds * 1000 / response_count
        }

        printf "%d %d %d %d %.0f\n", \
            ok + 0, client_errors + 0, server_errors + 0, failed + 0, avg_ms
    }
' "$RESULTS_FILE" 2>/dev/null)
EOF

    PERCENT=$((COMPLETED * 100 / NUM_REQUESTS))
    BAR="$(progress_bar "$COMPLETED" "$NUM_REQUESTS")"
    printf '%s%s%s %3d%% %s %d/%d · %ds · %s%d req/s%s · ~%d workers · %s%s Mbps%s · %s2xx %d%s %s4xx %d%s %s5xx %d%s %sfail %d%s · %d ms avg' \
        "$CLEAR_LINE" "$BOLD" "$CYAN" "$PERCENT" "$BAR" "$COMPLETED" "$NUM_REQUESTS" "$ELAPSED" \
        "$GREEN" "$RPS" "$RESET" "$WORKERS" "$BLUE" "$OUTBOUND_MBPS" "$RESET" \
        "$GREEN" "$OK_COUNT" "$RESET" "$YELLOW" "$CLIENT_ERRORS" "$RESET" \
        "$RED" "$SERVER_ERRORS" "$RESET" "$RED" "$FAILED_COUNT" "$RESET" "$AVG_RESPONSE_MS"
    if [[ ! -t 1 ]]; then printf '\n'; fi
    DASHBOARD_STARTED=1

    LAST_COMPLETED="$COMPLETED"
    LAST_SAMPLE_TIME="$NOW"
done

if [[ -t 1 ]]; then printf '\n'; fi
log "All requests launched; waiting for remaining requests to finish..."

set +e
wait "$XARGS_PID"
XARGS_EXIT_CODE=$?
set -e

trap - INT TERM

log "Load test generator finished with exit code: $XARGS_EXIT_CODE"

END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

# ---------- Summary ----------
section "RUN SUMMARY"
if [ -f "$RESULTS_FILE" ]; then
    TOTAL=$(($(wc -l < "$RESULTS_FILE" | tr -d ' ') - 1))
else
    TOTAL=0
fi

if (( TOTAL < 0 )); then
    TOTAL=0
fi

OK=$(cut -d, -f3 "$RESULTS_FILE" 2>/dev/null | grep -c '^2' || true)
CLIENT_ERRORS=$(cut -d, -f3 "$RESULTS_FILE" 2>/dev/null | grep -c '^4' || true)
SERVER_ERRORS=$(cut -d, -f3 "$RESULTS_FILE" 2>/dev/null | grep -c '^5' || true)
FAILED=$(cut -d, -f3 "$RESULTS_FILE" 2>/dev/null | grep -c '^000$' || true)

REQUESTS_PER_SECOND=0
if [ "$DURATION" -gt 0 ]; then
    REQUESTS_PER_SECOND=$((TOTAL / DURATION))
fi

CUMULATIVE_MB=$(awk -v b="$CUMULATIVE_BYTES" \
    'BEGIN { printf "%.2f", b / 1048576 }')

log "✨ Load test finished."
log "Duration: ${DURATION}s"
log "Average throughput: ${REQUESTS_PER_SECOND} requests/second"
log "Total outbound traffic: ${CUMULATIVE_MB} MB"
log "Results saved to: $RESULTS_FILE"
log "Total requests recorded: $TOTAL"
log "2xx success: $OK"
log "4xx client errors: $CLIENT_ERRORS"
log "5xx server errors: $SERVER_ERRORS"
log "Failed/timed out: $FAILED"

if [ "$FAILED" -gt 0 ] || [ "$SERVER_ERRORS" -gt 0 ]; then
    log "Overload indicators detected: timeouts or 5xx responses."
else
    log "All requests received an HTTP response."
fi

log "Load test completed successfully."
exit 0
