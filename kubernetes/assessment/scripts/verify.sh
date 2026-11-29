#!/usr/bin/env bash
# verify.sh [--wait SECONDS]: one ✔ or ✖ per assessment task, with the command to look with when it is ✖. Changes nothing.
#   --wait N   Task 6 needs the CronJob to have fired once: wait up to N seconds for that (default 0 = do not wait).
set -uo pipefail
. "$(dirname "$0")/lib.sh"
WAIT=0; [ "${1:-}" = "--wait" ] && WAIT=${2:-150}
EXPECT_IMAGE=$(grep -m1 'image:' "$M/01-deployment.yaml" | awk '{print $2}')

echo "Task 1: the application is running (Deployment)"
if k get deploy webapp >/dev/null 2>&1; then
  ready=$(k get deploy webapp -o jsonpath='{.status.readyReplicas}' 2>/dev/null); want=$(k get deploy webapp -o jsonpath='{.spec.replicas}' 2>/dev/null)
  [ "${ready:-0}" = "$want" ] && okc "Deployment webapp: ${ready}/${want} Pods ready" || bad "Deployment webapp: ${ready:-0}/${want} Pods ready" "kubectl -n $NS get pods ; kubectl -n $NS describe pod -l app=webapp | tail -20"
else bad "no Deployment named webapp" "./kubernetes/assessment/scripts/run.sh 1"; fi

echo "Task 2: exposed with a Service"
if k get svc webapp >/dev/null 2>&1; then
  ips=$(k get endpoints webapp -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null)
  [ -n "$ips" ] && okc "Service webapp sends customers to: $ips" || bad "Service webapp has NO endpoints (it points at no Pod)" "kubectl -n $NS get endpoints webapp ; kubectl -n $NS get svc webapp -o yaml | grep -A2 selector ; kubectl -n $NS get pods --show-labels"
  [ -n "$(page)" ] && okc "the app answers through the Service" || bad "nothing answers through the Service" "kubectl -n $NS get endpoints webapp ; kubectl -n $NS get pods"
else bad "no Service named webapp" "./kubernetes/assessment/scripts/run.sh 2"; fi

echo "Task 3: ConfigMap injected"
if k get configmap webapp-config >/dev/null 2>&1; then
  v=$(k exec deploy/webapp -- printenv APP_ENV 2>/dev/null)
  [ "$v" = "assessment" ] && okc "ConfigMap value reached the Pod as an environment variable (APP_ENV=$v)" || bad "APP_ENV is not set in the Pod" "kubectl -n $NS exec deploy/webapp -- printenv | grep -E 'APP_|WELCOME' ; ./kubernetes/assessment/scripts/run.sh 3"
  page | grep -q "Welcome to the Chai Stall" && okc "the web page shows the configured message: $(page | tr -d '\n')" || bad "the web page does not show the ConfigMap's message" "kubectl -n $NS get cm webapp-config -o yaml ; kubectl -n $NS logs deploy/webapp | tail"
else bad "no ConfigMap named webapp-config" "./kubernetes/assessment/scripts/run.sh 3"; fi

echo "Task 4: Secret available to the application"
if k get secret webapp-secret >/dev/null 2>&1; then
  want=$(k get secret webapp-secret -o jsonpath='{.data.DB_PASSWORD}' 2>/dev/null | base64 -d 2>/dev/null)
  got=$(k exec deploy/webapp -- printenv DB_PASSWORD 2>/dev/null)
  [ -n "$want" ] && [ "$got" = "$want" ] && okc "the Secret reached the Pod as an environment variable (DB_PASSWORD has ${#got} characters; value not shown)" || bad "DB_PASSWORD is missing in the Pod" "kubectl -n $NS describe pod -l app=webapp | grep -A6 Environment ; ./kubernetes/assessment/scripts/run.sh 4"
  k exec deploy/webapp -- test -s /etc/secrets/DB_PASSWORD 2>/dev/null && okc "the Secret is also mounted as a file: /etc/secrets/DB_PASSWORD" || bad "the Secret file is not mounted" "kubectl -n $NS exec deploy/webapp -- ls -lL /etc/secrets"
else bad "no Secret named webapp-secret" "./kubernetes/assessment/scripts/run.sh 4"; fi

echo "Task 5: Job completed"
if k get job one-time-task >/dev/null 2>&1; then
  s=$(k get job one-time-task -o jsonpath='{.status.succeeded}' 2>/dev/null)
  [ "${s:-0}" = 1 ] && okc "Job one-time-task: 1/1 completions" || bad "Job one-time-task has not succeeded yet" "kubectl -n $NS get job,pods ; kubectl -n $NS logs job/one-time-task"
  k logs job/one-time-task 2>/dev/null | grep -q "Task finished" && okc "its log says: $(k logs job/one-time-task 2>/dev/null | tail -1)" || bad "the Job's log has no 'Task finished' line" "kubectl -n $NS logs job/one-time-task"
else bad "no Job named one-time-task" "./kubernetes/assessment/scripts/run.sh 5"; fi

echo "Task 6: CronJob runs on a schedule"
if k get cronjob every-minute-report >/dev/null 2>&1; then
  okc "CronJob every-minute-report, schedule '$(k get cronjob every-minute-report -o jsonpath='{.spec.schedule}')'"
  t=0; done_runs=0
  while :; do
    done_runs=$(k get jobs -o jsonpath='{range .items[*]}{.metadata.name}={.status.succeeded}{"\n"}{end}' 2>/dev/null | grep -c '^every-minute-report-.*=1$' || true)
    [ "${done_runs:-0}" -ge 1 ] || [ "$t" -ge "$WAIT" ] && break
    [ "$t" = 0 ] && note "waiting up to ${WAIT}s for the first scheduled run (it fires at the next full minute)"
    sleep 5; t=$((t+5))
  done
  [ "${done_runs:-0}" -ge 1 ] && okc "it has already run successfully ${done_runs} time(s)" || bad "it has not run yet (try again in a minute, or: ./kubernetes/assessment/scripts/verify.sh --wait 90)" "kubectl -n $NS get cronjob,jobs"
else bad "no CronJob named every-minute-report" "./kubernetes/assessment/scripts/run.sh 6"; fi

echo "Task 7: troubleshooting: the application is healthy (restored, if you broke it)"
img=$(k get deploy webapp -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)
[ "$img" = "$EXPECT_IMAGE" ] && okc "the Deployment uses the right image ($img)" || bad "the Deployment uses '$img' (expected $EXPECT_IMAGE): a typo in the image name?" "kubectl -n $NS get pods ; kubectl -n $NS describe pod -l app=webapp | tail -15"
stuck=$(k get pods -l app=webapp --no-headers 2>/dev/null | grep -cE 'ImagePullBackOff|ErrImagePull|CrashLoopBackOff|Pending' || true)
[ "${stuck:-0}" = 0 ] && okc "no Pod is stuck" || bad "$stuck Pod(s) are stuck" "kubectl -n $NS get pods ; kubectl -n $NS describe pod <the-stuck-pod>"
[ -n "$(k get endpoints webapp -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null)" ] && okc "the Service has Pods behind it" || bad "the Service has no Pods behind it" "kubectl -n $NS get endpoints webapp"

echo "Task 8: demonstrate and explain"
note "this one is yours: show the app, name the resources and say why. The README has the words; ./kubernetes/assessment/scripts/evidence.sh saves your outputs."
echo
if [ "$FAILS" -eq 0 ]; then printf '\033[1;32m✔ Tasks 1 to 7 all check out.\033[0m\n'; else printf '\033[1;31m✖ %s check(s) need attention (read the → lines).\033[0m\n' "$FAILS"; fi
exit $([ "$FAILS" -eq 0 ] && echo 0 || echo 1)
