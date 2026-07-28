#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0
#
# Port-forward the local trace backend:
#   4317  OTLP/gRPC ingest — point a locally-run gateway here
#   16686 Jaeger query UI
#
# Runs until interrupted.

set -euo pipefail

# shellcheck source=tasks/scripts/observability-common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/observability-common.sh"

require_context

if ! kctl get namespace "${NAMESPACE}" >/dev/null 2>&1; then
    echo "error: namespace '${NAMESPACE}' not found in context '${KUBE_CONTEXT}';" >&2
    echo "run 'mise run observability:k8s:setup' first" >&2
    exit 1
fi

# A port-forward killed without its trap running (or orphaned by a teardown)
# keeps its listener, so the next run fails to bind. Reclaim our own; refuse to
# touch anything else.
release_port() {
    local port="$1" pid cmd
    command -v lsof >/dev/null 2>&1 || return 0

    for pid in $(lsof -nP -iTCP:"${port}" -sTCP:LISTEN -t 2>/dev/null || true); do
        cmd="$(ps -o command= -p "${pid}" 2>/dev/null || true)"
        case "${cmd}" in
            *port-forward*svc/jaeger-*)
                echo "Reclaiming port ${port} from a stale port-forward (pid ${pid})."
                kill "${pid}" 2>/dev/null || true
                ;;
            *)
                echo "error: port ${port} is held by pid ${pid}:" >&2
                echo "  ${cmd}" >&2
                echo "Free the port, then retry." >&2
                exit 1
                ;;
        esac
    done
}

release_port 4317
release_port 16686

interrupted=0
# shellcheck disable=SC2329  # invoked via trap
cleanup() {
    [[ -n "${COLLECTOR_PID:-}" ]] && kill "${COLLECTOR_PID}" 2>/dev/null
    [[ -n "${QUERY_PID:-}" ]] && kill "${QUERY_PID}" 2>/dev/null
    return 0
}
trap cleanup EXIT
trap 'interrupted=1' INT TERM

kctl -n "${NAMESPACE}" port-forward svc/jaeger-collector 4317:4317 &
COLLECTOR_PID=$!

kctl -n "${NAMESPACE}" port-forward svc/jaeger-query 16686:16686 &
QUERY_PID=$!

echo ""
echo "  Context:      ${KUBE_CONTEXT}"
echo "  OTLP ingest:  http://127.0.0.1:4317"
echo "  Jaeger UI:    http://127.0.0.1:16686"
echo ""
echo "Press Ctrl-C to stop."

# Exit as soon as either forward dies. Plain `wait` would keep waiting on the
# survivor, leaving half the backend silently unreachable.
while kill -0 "${COLLECTOR_PID}" 2>/dev/null && kill -0 "${QUERY_PID}" 2>/dev/null; do
    sleep 1
done

if [[ "${interrupted}" -eq 1 ]]; then
    exit 0
fi

echo "error: a port-forward exited; stopping the other." >&2
exit 1
