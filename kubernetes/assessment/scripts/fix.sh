#!/usr/bin/env bash
# fix.sh [image|selector]: the reference answer for Task 7. Try the investigation yourself first.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
case "${1:-image}" in
  image)
    say "Fix: put back the right image (the declarative way: apply the file that holds the truth)"
    apply_file 04b-deployment-uses-secret.yaml
    rollout || die "still not healthy: kubectl -n $NS get pods" ;;
  selector)
    say "Fix: apply the Service file again (it holds the right selector)"
    apply_file 02-service.yaml ;;
  *) die "usage: fix.sh [image|selector]" ;;
esac
okc "restored. Check with: ./kubernetes/assessment/scripts/verify.sh"
