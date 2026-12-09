#!/usr/bin/env bash
# Install or upgrade the monitoring add-ons from git.
#
# Usage:
#   scripts/monitoring-addons.sh <release>...   install/upgrade the named releases, in order
#   scripts/monitoring-addons.sh all            all releases (tempo only if already installed)
#   scripts/monitoring-addons.sh versions       print the pinned chart versions
#
# Releases:    kps | postgres-exporter | loki | alloy | alloy-events | tempo
# Environment: MON_NAMESPACE (default: monitoring)
#
# Run on the server from an up-to-date main. Chart versions: k3s/cluster-addons/versions.conf.
set -euo pipefail

ROOT=$(git rev-parse --show-toplevel)
ADDONS="$ROOT/k3s/cluster-addons"
NS=${MON_NAMESPACE:-monitoring}
# shellcheck source=/dev/null
. "$ADDONS/versions.conf"

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
[ $# -ge 1 ] || usage

if [ "$1" = "versions" ]; then
  grep -E '^[A-Z_]+=' "$ADDONS/versions.conf"
  exit 0
fi

# Only install what is committed.
if ! git -C "$ROOT" diff --quiet HEAD -- "$ADDONS"; then
  echo "monitoring-addons: uncommitted changes under k3s/cluster-addons/ - commit or stash them first" >&2
  exit 1
fi

ensure_repos() {
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update > /dev/null
  helm repo add grafana https://grafana.github.io/helm-charts --force-update > /dev/null
  helm repo add grafana-community https://grafana-community.github.io/helm-charts --force-update > /dev/null
  helm repo update prometheus-community grafana grafana-community > /dev/null
}

install_release() {
  local release=$1
  echo "== $release"
  case "$release" in
    kps)
      helm upgrade --install kps prometheus-community/kube-prometheus-stack \
        --namespace "$NS" --version "$KPS_CHART_VERSION" \
        -f "$ADDONS/kube-prometheus-stack/values.yaml" \
        --wait --timeout 10m ;;
    postgres-exporter)
      helm upgrade --install postgres-exporter prometheus-community/prometheus-postgres-exporter \
        --namespace "$NS" --version "$PGEXP_CHART_VERSION" \
        -f "$ADDONS/postgres-exporter/values.yaml" \
        --wait ;;
    loki)
      helm upgrade --install loki grafana-community/loki \
        --namespace "$NS" --version "$LOKI_CHART_VERSION" \
        -f "$ADDONS/loki/values.yaml" \
        --wait --timeout 10m ;;
    alloy)
      helm upgrade --install alloy grafana/alloy \
        --namespace "$NS" --version "$ALLOY_CHART_VERSION" \
        -f "$ADDONS/alloy/values-node.yaml" \
        --set-file alloy.configMap.content="$ADDONS/alloy/node.alloy" \
        --wait ;;
    alloy-events)
      helm upgrade --install alloy-events grafana/alloy \
        --namespace "$NS" --version "$ALLOY_CHART_VERSION" \
        -f "$ADDONS/alloy/values-events.yaml" \
        --set-file alloy.configMap.content="$ADDONS/alloy/events.alloy" \
        --wait ;;
    tempo)
      helm upgrade --install tempo grafana-community/tempo \
        --namespace "$NS" --version "$TEMPO_CHART_VERSION" \
        -f "$ADDONS/tempo/values.yaml" \
        --wait ;;
    *)
      echo "monitoring-addons: unknown release '$release'" >&2
      usage ;;
  esac
}

if [ "$1" = "all" ]; then
  set -- kps postgres-exporter loki alloy alloy-events
  if helm status tempo -n "$NS" > /dev/null 2>&1; then
    set -- "$@" tempo
  fi
fi

# Validate all release names before changing anything.
for r in "$@"; do
  case "$r" in kps|postgres-exporter|loki|alloy|alloy-events|tempo) ;; *) echo "monitoring-addons: unknown release '$r'" >&2; usage ;; esac
done

ensure_repos
for r in "$@"; do
  install_release "$r"
done
helm list -n "$NS"