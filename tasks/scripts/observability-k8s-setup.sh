#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2025-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
# SPDX-License-Identifier: Apache-2.0
#
# One-time trace backend setup for the local k3s cluster.
#
# Installs Jaeger all-in-one, which accepts OTLP/gRPC on 4317 directly and
# serves a query UI on 16686. A separate OpenTelemetry Collector is not used:
# for a single gateway process it would only add a hop, and the gateway's
# exporter speaks OTLP to Jaeger natively.
#
# Idempotent: safe to re-run.
#
# Usage:
#   mise run observability:k8s:setup
#
# The gateway is configured by TOML, not env vars, so point it at the
# collector with an [openshell.gateway.otlp] table:
#
#   [openshell.gateway.otlp]
#   endpoint = "http://jaeger-collector.observability.svc.cluster.local:4317"
#
# To drive a locally-run gateway against this backend, port-forward 4317 and
# use "http://127.0.0.1:4317" instead. See mise run observability:port-forward.

set -euo pipefail

# shellcheck source=tasks/scripts/observability-common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/observability-common.sh"

require_context

JAEGER_IMAGE="${JAEGER_IMAGE:-jaegertracing/all-in-one:1.62.0}"
HEALTH_TIMEOUT="${JAEGER_HEALTH_TIMEOUT:-120}"

echo "Creating namespace '${NAMESPACE}' in context '${KUBE_CONTEXT}'..."
kctl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kctl apply -f -

kctl apply -f - <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: jaeger
  namespace: ${NAMESPACE}
spec:
  replicas: 1
  selector:
    matchLabels:
      app: jaeger
  template:
    metadata:
      labels:
        app: jaeger
    spec:
      containers:
        - name: jaeger
          image: ${JAEGER_IMAGE}
          env:
            - name: COLLECTOR_OTLP_ENABLED
              value: "true"
          ports:
            - name: otlp-grpc
              containerPort: 4317
            - name: query
              containerPort: 16686
          readinessProbe:
            httpGet:
              path: /
              port: 16686
            initialDelaySeconds: 5
            periodSeconds: 5
            failureThreshold: 12
          resources:
            requests:
              cpu: 100m
              memory: 256Mi
            limits:
              memory: 1Gi
---
apiVersion: v1
kind: Service
metadata:
  name: jaeger-collector
  namespace: ${NAMESPACE}
spec:
  selector:
    app: jaeger
  ports:
    - name: otlp-grpc
      port: 4317
      targetPort: 4317
---
apiVersion: v1
kind: Service
metadata:
  name: jaeger-query
  namespace: ${NAMESPACE}
spec:
  selector:
    app: jaeger
  ports:
    - name: query
      port: 16686
      targetPort: 16686
EOF

echo "Waiting for Jaeger to be ready (up to ${HEALTH_TIMEOUT}s)..."
kctl rollout status deployment/jaeger -n "${NAMESPACE}" --timeout="${HEALTH_TIMEOUT}s"

echo ""
echo "Jaeger is ready."
echo ""
echo "  In-cluster OTLP endpoint:"
echo "    http://jaeger-collector.${NAMESPACE}.svc.cluster.local:4317"
echo ""
echo "  To view traces and drive a locally-run gateway:"
echo "    mise run observability:port-forward"
echo ""
echo "  Then add to your gateway.toml:"
echo ""
echo "    [openshell.gateway.otlp]"
echo "    endpoint = \"http://127.0.0.1:4317\""
echo ""
