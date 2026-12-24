#!/bin/sh
# Runs the opencode web server in the background so its startup banner (the URL
# line) does not hold up the terminal, and reports crash diagnostics when it dies.
# The wrapper usually survives an OOM kill of the single opencode process, so it
# can print the post-mortem that opencode itself is unable to write.
set -u

LOG_DIR="${HOME}/.local/share/opencode/log"
CONSOLE_LOG="${LOG_DIR}/console.log"
mkdir -p "$LOG_DIR"

opencode serve --hostname "${OPENCODE_HOSTNAME:-0.0.0.0}" --port "${OPENCODE_PORT:-9090}" \
    >>"$CONSOLE_LOG" 2>&1 &
pid=$!

echo "opencode serve started (pid ${pid}); console output -> ${CONSOLE_LOG}" >&2

# Forward docker stop's signal to the child so tini/shutdown work as expected.
trap 'kill -TERM "$pid" 2>/dev/null' TERM INT

wait "$pid"
code=$?

{
    echo "================================================================"
    echo "opencode-run: opencode exited with code ${code} at $(date -Is)"

    case "$code" in
        137) echo "  137 = SIGKILL (likely OOM-killed or force-stopped)" ;;
        139) echo "  139 = SIGSEGV (segfault)" ;;
        134) echo "  134 = SIGABRT (abort, often a heap OOM)" ;;
        143) echo "  143 = SIGTERM (stopped)" ;;
    esac

    # cgroup v2 memory accounting: oom_kill > 0 proves the kernel OOM killer
    # fired against this container.
    if [ -r /sys/fs/cgroup/memory.events ]; then
        echo "--- cgroup memory.events ---"
        cat /sys/fs/cgroup/memory.events
    fi
    if [ -r /sys/fs/cgroup/memory.peak ]; then
        echo "--- cgroup memory.peak / memory.max ---"
        echo "peak=$(cat /sys/fs/cgroup/memory.peak) max=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo unknown)"
    fi
    if [ -r /sys/fs/cgroup/memory.current ]; then
        echo "current=$(cat /sys/fs/cgroup/memory.current)"
    fi

    echo "--- last 50 lines of console.log ---"
    tail -n 50 "$CONSOLE_LOG" 2>/dev/null || echo "(no console.log)"

    echo "--- last 50 lines of opencode.log ---"
    tail -n 50 "${LOG_DIR}/opencode.log" 2>/dev/null || echo "(no opencode.log)"
    echo "================================================================"
} >&2

exit "$code"
