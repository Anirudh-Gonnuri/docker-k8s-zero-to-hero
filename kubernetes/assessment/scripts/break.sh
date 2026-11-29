#!/usr/bin/env bash
# break.sh [image|selector]: TASK 7. Introduce a fault on purpose. Then YOU find it with kubectl and fix it.
#   image     a typo in the image name  → a new Pod cannot start (ImagePullBackOff). Default.
#   selector  a typo in the Service's selector → the Service points at no Pod (no endpoints).
# Do not look at fix.sh first: finding the cause is the task.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
case "${1:-image}" in
  image)
    k set image deploy/webapp nginx=nginx:1.27-alpne >/dev/null
    say "Fault introduced: someone 'updated' the Deployment. The web app still answers (old Pods keep serving), but something is wrong."
    echo "   Find it:  kubectl -n $NS get pods      then      kubectl -n $NS describe pod <the-new-pod>      then      kubectl -n $NS get events --sort-by=.lastTimestamp | tail" ;;
  selector)
    k patch svc webapp --type=merge -p '{"spec":{"selector":{"app":"webap"}}}' >/dev/null
    say "Fault introduced: customers can no longer reach the app, though all Pods look Running."
    echo "   Find it:  kubectl -n $NS get endpoints webapp      then compare:   kubectl -n $NS get svc webapp -o yaml | grep -A2 selector   and   kubectl -n $NS get pods --show-labels" ;;
  *) die "usage: break.sh [image|selector]" ;;
esac
