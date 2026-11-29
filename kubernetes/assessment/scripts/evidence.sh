#!/usr/bin/env bash
# evidence.sh: run the kubectl commands for every task and save the output in ONE text file you can paste into your submission.
# Screenshots are still yours to take (the README says which command to screenshot for each task).
set -uo pipefail
. "$(dirname "$0")/lib.sh"
OUT="$HERE/evidence/outputs.txt"; mkdir -p "$HERE/evidence"; : > "$OUT"
sec() { printf '\n==================== %s ====================\n' "$*" >> "$OUT"; }
run() { printf '\n$ %s\n' "$*" >> "$OUT"; bash -c "$*" >> "$OUT" 2>&1; }
sec "Task 1: Deployment"; run "kubectl -n $NS get deployment,pods -o wide"; run "kubectl -n $NS rollout status deploy/webapp"
sec "Task 2: Service"; run "kubectl -n $NS get svc,endpoints webapp"; printf '\n$ (the page, through the Service)\n' >> "$OUT"; page >> "$OUT"
sec "Task 3: ConfigMap"; run "kubectl -n $NS get configmap webapp-config -o yaml"; run "kubectl -n $NS exec deploy/webapp -- printenv APP_NAME APP_ENV WELCOME_MESSAGE"
sec "Task 4: Secret"; run "kubectl -n $NS get secret webapp-secret"; run "kubectl -n $NS get secret webapp-secret -o jsonpath='{.data.DB_USERNAME}' | base64 -d; echo"; run "kubectl -n $NS exec deploy/webapp -- ls -lL /etc/secrets"
sec "Task 5: Job"; run "kubectl -n $NS get job one-time-task"; run "kubectl -n $NS logs job/one-time-task"
sec "Task 6: CronJob"; run "kubectl -n $NS get cronjob every-minute-report"; run "kubectl -n $NS get jobs"
sec "Task 7: Troubleshooting (after the fix)"; run "kubectl -n $NS get pods"; run "kubectl -n $NS rollout history deploy/webapp"
sec "Task 8: Everything in the namespace"; run "kubectl -n $NS get all,configmap,secret"
okc "saved: $OUT"
