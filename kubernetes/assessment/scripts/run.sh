#!/usr/bin/env bash
# run.sh [all|1|2|3|4|5|6]: build the assessment exactly as the README does it, then check it with verify.sh.
#   ./kubernetes/assessment/scripts/run.sh          every task, in order (about 3 minutes), then verify
#   ./kubernetes/assessment/scripts/run.sh 3        only Task 3 (it needs Tasks 1 and 2 already done)
# Safe to run again: kubectl apply only changes what differs.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
which_task=${1:-all}
want() { [ "$which_task" = all ] || [ "$which_task" = "$1" ]; }

say "Namespace '$NS'"; apply_file 00-namespace.yaml
if want 1; then say "Task 1: the Deployment (2 copies of the web app)"; apply_file 01-deployment.yaml; rollout || die "the Deployment did not become ready: kubectl -n $NS get pods ; kubectl -n $NS describe pod -l app=webapp"; fi
if want 2; then say "Task 2: the Service"; apply_file 02-service.yaml; fi
if want 3; then say "Task 3: the ConfigMap, then the Deployment that uses it"; apply_file 03-configmap.yaml 03b-deployment-uses-configmap.yaml; rollout || die "rollout failed after the ConfigMap: kubectl -n $NS get pods"; fi
if want 4; then say "Task 4: the Secret, then the Deployment that uses it"; apply_file 04-secret.yaml 04b-deployment-uses-secret.yaml; rollout || die "rollout failed after the Secret: kubectl -n $NS get pods"; fi
if want 5; then
  say "Task 5: the Job (runs once, about 10 seconds)"
  kubectl -n "$NS" delete job one-time-task --ignore-not-found >/dev/null   # a finished Job cannot be re-run: start fresh
  apply_file 05-job.yaml
  k wait --for=condition=complete job/one-time-task --timeout=180s >/dev/null || die "the Job did not complete: kubectl -n $NS describe job one-time-task ; kubectl -n $NS logs job/one-time-task"
fi
if want 6; then say "Task 6: the CronJob (fires every minute)"; apply_file 06-cronjob.yaml; fi
echo
if [ "$which_task" = all ]; then exec "$(dirname "$0")/verify.sh" --wait 150; fi
