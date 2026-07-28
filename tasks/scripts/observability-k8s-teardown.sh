#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0
#
# Remove the trace backend from the local k3s cluster.

set -euo pipefail

# shellcheck source=tasks/scripts/observability-common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/observability-common.sh"

require_context

# Deleting the namespace strands any running port-forward, which keeps holding
# its local port and blocks the next setup.
if command -v lsof >/dev/null 2>&1; then
    for port in 4317 16686; do
        for pid in $(lsof -nP -iTCP:"${port}" -sTCP:LISTEN -t 2>/dev/null || true); do
            case "$(ps -o command= -p "${pid}" 2>/dev/null || true)" in
                *port-forward*svc/jaeger-*)
                    echo "Stopping port-forward on ${port} (pid ${pid})."
                    kill "${pid}" 2>/dev/null || true
                    ;;
            esac
        done
    done
fi

echo "Deleting namespace '${NAMESPACE}' from context '${KUBE_CONTEXT}'..."
kctl delete namespace "${NAMESPACE}" --ignore-not-found
