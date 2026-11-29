#!/usr/bin/env bash
# cleanup.sh [-y]: remove everything this assessment created (the whole namespace), and wait until it is really gone. Safe to run twice.
set -uo pipefail
. "$(dirname "$0")/lib.sh"
if [ "${1:-}" != "-y" ]; then printf "Delete the namespace '%s' and everything in it? [y/N] " "$NS"; read -r a; [ "$a" = y ] || [ "$a" = Y ] || exit 0; fi
if ! kubectl get ns "$NS" >/dev/null 2>&1; then okc "nothing to clean: namespace '$NS' is already gone"; exit 0; fi
kubectl delete ns "$NS" --wait=false >/dev/null
say "waiting for the namespace to disappear (usually under 30 seconds)"
for _ in $(seq 1 60); do kubectl get ns "$NS" >/dev/null 2>&1 || { okc "cleaned: namespace '$NS' is gone"; exit 0; }; sleep 3; done
die "the namespace is still terminating after 3 minutes: kubectl get ns $NS ; kubectl -n $NS get all"
