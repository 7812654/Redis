#!/bin/bash
REDIS_HOST="${REDIS_HOST:-127.0.0.1}"
REDIS_PORT="${REDIS_PORT:-6379}"
REDIS_PASSWORD="${REDIS_PASSWORD:-Redis@2025}"
REPORT_FILE="${REPORT_FILE:-/root/Redis/reports/monitor_report.txt}"

mkdir -p "$(dirname "$REPORT_FILE")"
exec > >(tee -a "$REPORT_FILE") 2>&1

echo "=========================================="
echo "Redis Monitor Report"
echo "Time: $(date '+%F %T')"
echo "Host: ${REDIS_HOST}:${REDIS_PORT}"
echo "=========================================="

cli() {
    /opt/redis/current/bin/redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning "$@"
}

if pgrep -x redis-server >/dev/null; then
    echo "[PROCESS] OK, PID: $(pgrep -x redis-server | tr '\n' ' ')"
else
    echo "[PROCESS] CRITICAL: redis-server NOT running"
    exit 2
fi

PING=$(cli PING 2>&1)
if [ "$PING" != "PONG" ]; then
    echo "[CONN] CRITICAL: PING failed: $PING"
    exit 2
fi
echo "[CONN] PING: PONG"

INFO_MEM=$(cli INFO memory)
INFO_STATS=$(cli INFO stats)
INFO_CLIENTS=$(cli INFO clients)
INFO_PERSIST=$(cli INFO persistence)

USED_MEM=$(echo "$INFO_MEM" | grep '^used_memory:' | cut -d: -f2 | tr -d '\r')
USED_MEM_H=$(echo "$INFO_MEM" | grep '^used_memory_human:' | cut -d: -f2 | tr -d '\r')
MAX_MEM=$(echo "$INFO_MEM" | grep '^maxmemory:' | cut -d: -f2 | tr -d '\r')
echo "[MEMORY] used_memory: ${USED_MEM_H} (${USED_MEM} bytes)"
if [ "${MAX_MEM:-0}" -gt 0 ] 2>/dev/null; then
    MEM_PCT=$(awk "BEGIN {printf \"%.2f\", $USED_MEM * 100 / $MAX_MEM}")
    echo "[MEMORY] maxmemory: ${MAX_MEM} bytes, usage: ${MEM_PCT}%"
    awk "BEGIN {exit !($MEM_PCT > 85)}" && echo "[MEMORY] WARNING: usage > 85%"
else
    echo "[MEMORY] maxmemory not set"
fi

HITS=$(echo "$INFO_STATS" | grep '^keyspace_hits:' | cut -d: -f2 | tr -d '\r')
MISSES=$(echo "$INFO_STATS" | grep '^keyspace_misses:' | cut -d: -f2 | tr -d '\r')
TOTAL=$(( ${HITS:-0} + ${MISSES:-0} ))
if [ "$TOTAL" -gt 0 ]; then
    HIT_RATE=$(awk "BEGIN {printf \"%.2f\", ${HITS:-0} * 100 / $TOTAL}")
    echo "[CACHE] keyspace_hits: ${HITS:-0}, keyspace_misses: ${MISSES:-0}, hit_rate: ${HIT_RATE}%"
    awk "BEGIN {exit !($HIT_RATE < 70)}" && echo "[CACHE] WARNING: hit rate < 70%"
else
    echo "[CACHE] no access yet"
fi

CONNECTED=$(echo "$INFO_CLIENTS" | grep '^connected_clients:' | cut -d: -f2 | tr -d '\r')
MAXCLIENTS=$(cli CONFIG GET maxclients | tail -1 | tr -d '\r')
echo "[CLIENTS] connected_clients: ${CONNECTED:-0}, maxclients: ${MAXCLIENTS:-0}"
if [ "${MAXCLIENTS:-0}" -gt 0 ] 2>/dev/null; then
    CLI_PCT=$(awk "BEGIN {printf \"%.2f\", $CONNECTED * 100 / $MAXCLIENTS}")
    awk "BEGIN {exit !($CLI_PCT > 80)}" && echo "[CLIENTS] WARNING: connection usage > 80%"
fi

RDB_STATUS=$(echo "$INFO_PERSIST" | grep '^rdb_last_bgsave_status:' | cut -d: -f2 | tr -d '\r')
AOF_ENABLED=$(echo "$INFO_PERSIST" | grep '^aof_enabled:' | cut -d: -f2 | tr -d '\r')
AOF_REWRITE=$(echo "$INFO_PERSIST" | grep '^aof_last_bgrewrite_status:' | cut -d: -f2 | tr -d '\r')
echo "[PERSIST] rdb_last_bgsave_status: ${RDB_STATUS:-unknown}"
echo "[PERSIST] aof_enabled: ${AOF_ENABLED:-unknown}, aof_last_bgrewrite_status: ${AOF_REWRITE:-unknown}"
[ "$RDB_STATUS" = "err" ] && echo "[PERSIST] CRITICAL: last RDB save failed"
[ "$AOF_REWRITE" = "err" ] && echo "[PERSIST] CRITICAL: last AOF rewrite failed"

echo "=========================================="
echo "Report saved to: $REPORT_FILE"
