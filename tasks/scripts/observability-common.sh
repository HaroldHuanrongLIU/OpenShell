# shellcheck shell=bash
# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0
#
# Shared context resolution for the observability tasks. Sourced, not executed.
#
# Every kubectl call in these tasks goes through kctl(), which pins --context.
# The teardown deletes a whole namespace, and "observability" is a plausible
# namespace name in a real cluster.

# shellcheck disable=SC2034  # consumed by the sourcing scripts
NAMESPACE="observability"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# Cluster naming matches helm-k3s-local.sh so both target the same k3d cluster:
# one per worktree, derived from the branch name.
_branch="$(git -C "${ROOT}" rev-parse --abbrev-ref HEAD 2>/dev/null)" || _branch=""
_suffix="$(printf '%s' "${_branch##*/}" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/-*$//')"
CLUSTER_NAME="${HELM_K3S_CLUSTER_NAME:-openshell-dev${_suffix:+-${_suffix}}}"
KUBE_CONTEXT="${OBSERVABILITY_KUBE_CONTEXT:-k3d-${CLUSTER_NAME}}"

require_context() {
    if ! kubectl config get-contexts -o name 2>/dev/null | grep -qx "${KUBE_CONTEXT}"; then
        echo "error: kube context '${KUBE_CONTEXT}' not found." >&2
        echo "Start the local cluster with 'mise run helm:k3s:local create', or set" >&2
        echo "OBSERVABILITY_KUBE_CONTEXT to target a different one." >&2
        exit 1
    fi
}

kctl() {
    kubectl --context "${KUBE_CONTEXT}" "$@"
}
