#!/bin/sh
# Runs one heavy verification workload in its own memory- and CPU-limited systemd user unit, outside the
# caller's cgroup, so a runaway build or test cannot take the calling terminal or agent session with it.
#
# usage:
#   tools/limited.sh [options] -- command [args...]
#   tools/limited.sh [options] --docker -- [docker run options...] IMAGE [command...]
# options:
#   --name NAME     name of the record files (required)
#   --log DIR       directory for NAME.log and NAME.status (required)
#   --timeout SEC   kill the workload after SEC seconds (default 3600)
#   --cpus LIST     CPUs the workload may use (default 0,1, so nproc and make see two)
#
# Only one workload runs at a time: the unit name is fixed, and systemd refuses a second unit of that name.
# NAME.status ends with "verdict=ok" only if the command exited 0 and nothing was killed. A workload that
# was killed for memory, time or host pressure is "verdict=incomplete": it is not a test result.
# Needs: systemd user manager with the memory and cpuset controllers delegated; docker for --docker.
set -eu

UNIT=bloodc-heavy
HIGH=${BLOODC_MEM_HIGH:-8G}
MAX=${BLOODC_MEM_MAX:-10G}
# Containers live outside the unit's cgroup, so they carry their own hard limit, at the soft value.
CMAX=${BLOODC_CONTAINER_MEM:-8g}
MIN_START_KB=$((6 * 1024 * 1024))
MIN_RUN_KB=$((3 * 1024 * 1024))

die() { echo "limited.sh: $*" >&2; exit 2; }
available_kb() { awk '/^MemAvailable:/ {print $2}' /proc/meminfo; }
own_cgroup() { echo "/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup)"; }
read1() { cat "$1" 2>/dev/null || echo unknown; }

# Runs as ExecStopPost, so it also records workloads whose whole cgroup was killed.
if [ "${1:-}" = --finish ]; then
    status=$2; docker=$3; cg=$(own_cgroup)
    [ "$docker" = 1 ] && docker rm -f "$UNIT" >/dev/null 2>&1 || true
    oom=$(awk '$1 == "oom_kill" {print $2}' "$cg/memory.events" 2>/dev/null || true)
    {
        echo "unit_peak_bytes=$(read1 "$cg/memory.peak")"
        echo "unit_oom_kills=${oom:-unknown}"
        echo "service_result=${SERVICE_RESULT:-unknown}"
        echo "exit=${EXIT_CODE:-unknown}:${EXIT_STATUS:-unknown}"
        echo "finished=$(date -Is)"
        # systemd reports a stopped unit (systemctl stop) as success, so a pass needs the command's own status:
        # it is written only when the command ran to its end.
        clean=0
        if [ "${oom:-0}" = 0 ] && ! grep -qE '^(aborted|container_oom)=' "$status"; then clean=1; fi
        if [ $clean = 1 ] && [ "${SERVICE_RESULT:-}" = success ] && grep -qx 'command_status=0' "$status"; then
            echo verdict=ok
        elif [ $clean = 1 ] && [ "${SERVICE_RESULT:-}" = exit-code ] && grep -q '^command_status=[1-9]' "$status"; then
            echo verdict=failed
        else
            echo verdict=incomplete
        fi
    } >>"$status"
    exit 0
fi

# Runs inside the unit: starts the workload, samples memory and watches the host.
if [ "${1:-}" = --inner ]; then
    status=$2; docker=$3; cpus=$4; shift 4
    cg=$(own_cgroup)
    {
        echo "cgroup=${cg#/sys/fs/cgroup}"
        echo "memory.high=$(read1 "$cg/memory.high")"
        echo "memory.max=$(read1 "$cg/memory.max")"
        echo "memory.swap.max=$(read1 "$cg/memory.swap.max")"
        echo "cpus_effective=$(nproc)"
    } >>"$status"
    if [ "$docker" = 1 ]; then
        docker run --rm --name "$UNIT" --memory "$CMAX" --memory-swap "$CMAX" --cpuset-cpus "$cpus" \
            --pids-limit 4096 "$@" &
    else
        "$@" &
    fi
    pid=$!
    dcg=; cpeak=0
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$docker" = 1 ]; then
            if [ -z "$dcg" ]; then
                id=$(docker inspect -f '{{.Id}}' "$UNIT" 2>/dev/null || true)
                if [ -n "$id" ] && [ -d "/sys/fs/cgroup/system.slice/docker-$id.scope" ]; then
                    dcg=/sys/fs/cgroup/system.slice/docker-$id.scope
                    echo "container_memory.max=$(read1 "$dcg/memory.max")" >>"$status"
                    echo "container_cpus=$(read1 "$dcg/cpuset.cpus.effective")" >>"$status"
                fi
            fi
            if [ -n "$dcg" ]; then
                v=$(cat "$dcg/memory.peak" 2>/dev/null || echo 0); [ "$v" -gt "$cpeak" ] && cpeak=$v
                k=$(awk '$1 == "oom_kill" {print $2}' "$dcg/memory.events" 2>/dev/null || true)
                if [ "${k:-0}" != 0 ] && ! grep -q '^container_oom=' "$status"; then echo "container_oom=$k" >>"$status"; fi
            fi
        fi
        if [ "$(available_kb)" -lt "$MIN_RUN_KB" ]; then
            echo "aborted=host_memory_low available_kb=$(available_kb)" >>"$status"
            [ "$docker" = 1 ] && docker kill "$UNIT" >/dev/null 2>&1 || true
            kill "$pid" 2>/dev/null || true
            break
        fi
        sleep 1
    done
    rc=0; wait "$pid" || rc=$?
    [ "$docker" = 1 ] && echo "container_peak_bytes=$cpeak" >>"$status"
    echo "command_status=$rc" >>"$status"
    exit "$rc"
fi

name=; log=; timeout=3600; cpus=0,1; docker=0
while [ $# -gt 0 ]; do
    case $1 in
        --name) name=$2; shift 2 ;;
        --log) log=$2; shift 2 ;;
        --timeout) timeout=$2; shift 2 ;;
        --cpus) cpus=$2; shift 2 ;;
        --docker) docker=1; shift ;;
        --) shift; break ;;
        *) die "unknown option $1" ;;
    esac
done
[ -n "$name" ] && [ -n "$log" ] && [ $# -gt 0 ] || die "usage: limited.sh --name NAME --log DIR [--docker] -- command..."
systemctl --user is-active --quiet "$UNIT.service" && die "another heavy workload is active ($UNIT.service)"
[ "$(available_kb)" -ge "$MIN_START_KB" ] || die "less than 6 GiB available on the host"
mkdir -p "$log"; log=$(realpath "$log")
status=$log/$name.status; out=$log/$name.log
[ ! -e "$status" ] || die "$status exists; records are never overwritten"
self=$(realpath "$0")
{
    echo "name=$name"
    echo "started=$(date -Is)"
    echo "cwd=$(pwd)"
    echo "command=$*"
    echo "timeout_s=$timeout"
    echo "host_available_kb_at_start=$(available_kb)"
} >"$status"
systemctl --user reset-failed "$UNIT.service" 2>/dev/null || true
rc=0
systemd-run --user --quiet --wait --collect --unit="$UNIT" --slice=bloodc-verify.slice \
    --working-directory="$(pwd)" --setenv=PATH="$PATH" --setenv=HOME="$HOME" \
    -p MemoryHigh="$HIGH" -p MemoryMax="$MAX" -p MemorySwapMax=0 -p AllowedCPUs="$cpus" \
    -p OOMPolicy=kill -p OOMScoreAdjust=500 -p TasksMax=4096 -p RuntimeMaxSec="$timeout" \
    -p StandardOutput=append:"$out" -p StandardError=append:"$out" \
    -p ExecStopPost="/bin/sh \"$self\" --finish \"$status\" $docker" \
    /bin/sh "$self" --inner "$status" "$docker" "$cpus" "$@" || rc=$?
cat "$status"
grep -q '^verdict=ok$' "$status" && exit 0
[ "$rc" -ne 0 ] || rc=1
exit "$rc"
