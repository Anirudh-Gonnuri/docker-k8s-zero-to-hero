# 📝 Kubernetes Practical Assessment: Deploy and Manage a Web Application

> **A reference submission.** Every task of the assessment is solved here, step by step, with the manifests, the `kubectl` commands, the output to expect, a screenshot to take and the explanation to write. Use it to understand the answer, then **do your own** with your own names, your own screenshots and your own words. Reviewers compare submissions against this one.

⏱ about 60 minutes · Needs: any Kubernetes cluster (kind, minikube, Docker Desktop, Killercoda, iximuz) and `kubectl`.

## 🎯 What is asked, and where it is answered
| # | Task | Marks | Solved in |
|---|---|---|---|
| 1 | Run the web application (Pod or Deployment) | 4 | [Task 1](#task-1-run-the-application-4-marks) · `manifests/01-deployment.yaml` |
| 2 | Expose it with a Service and verify access | 3 | [Task 2](#task-2-expose-it-with-a-service-3-marks) · `manifests/02-service.yaml` |
| 3 | ConfigMap, injected into the application | 3 | [Task 3](#task-3-configmap-3-marks) · `03-configmap.yaml`, `03b-…` |
| 4 | Secret, available to the application | 3 | [Task 4](#task-4-secret-3-marks) · `04-secret.yaml`, `04b-…` |
| 5 | Job: a one-time task, verified complete | 3 | [Task 5](#task-5-job-3-marks) · `05-job.yaml` |
| 6 | CronJob: a task on a schedule | 3 | [Task 6](#task-6-cronjob-3-marks) · `06-cronjob.yaml` |
| 7 | Troubleshoot a deliberate fault and restore | 4 | [Task 7](#task-7-troubleshoot-4-marks) · `scripts/break.sh`, `fix.sh` |
| 8 | Demonstrate and explain the resources | 2 | [Task 8](#task-8-demonstrate-and-explain-2-marks) |

**What you hand in:** the YAML files · screenshots of successful runs · the `kubectl` outputs · a short explanation. A fill-in sheet is in [`SUBMISSION-TEMPLATE.md`](SUBMISSION-TEMPLATE.md).

## 🧰 Before you start
```bash
git clone https://github.com/vellankikoti/docker-k8s-zero-to-hero.git     # skip if you already have it
cd docker-k8s-zero-to-hero
git pull
kubectl get nodes                      # every node must say Ready
```
No cluster yet? On your own computer: `./cicd-observability/scripts/local-cluster.sh check`, then `... local-cluster.sh up` ([guide](../../cicd-observability/local-cluster/README.md)). Every command below runs from the course folder.

> 🖼️ **"The provided container image."** The assessment says to use the image you were given. This reference uses the public web server **`nginx:1.27-alpine`** so that anyone can run it. **Use your own image:** change the `image:` line in `01-deployment.yaml` (and in the `03b` and `04b` files), and if your app listens on a port other than 80, change `containerPort`, the probe port and the Service's `targetPort`. Everything else stays the same. (Task 3's page-from-ConfigMap trick is nginx-specific: with your image, show the ConfigMap with `kubectl exec ... printenv` instead.)

### ⚡ The fast path (to see the whole thing work in 3 minutes)
```bash
./kubernetes/assessment/scripts/run.sh          # builds Tasks 1 to 6, then checks everything
./kubernetes/assessment/scripts/verify.sh       # one ✔ or ✖ per task, any time
./kubernetes/assessment/scripts/cleanup.sh -y   # removes it all
```
For your **submission**, do the tasks one by one below: you need each command and its output as evidence.

## 🗺️ How the pieces connect
```
   you ──kubectl──▶ API server                        namespace "assessment"
                                      ┌───────────────────────────────────────────────┐
   browser ─▶ port-forward ─▶ Service ─┼─▶ Pod ◀─┐   Deployment "webapp" keeps 2 Pods alive
                         "webapp"     │  Pod ◀─┘   ConfigMap  → settings + a config file
                                      │            Secret     → username + password (env + files)
                                      │  Job "one-time-task"            runs once, then stops
                                      │  CronJob "every-minute-report"  starts a Job every minute
                                      └───────────────────────────────────────────────┘
```
Think of a chai stall: the **Deployment** is the staff roster (always 2 people on duty), the **Service** is the one phone number customers call, the **ConfigMap** is the notice board with today's menu, the **Secret** is the locked drawer, the **Job** is a one-time errand, the **CronJob** is the daily 7 a.m. opening routine.

---
## Task 1: Run the application (4 marks)
🧠 **Idea.** A **Pod** is one running copy of the app. A **Deployment** keeps the number of copies you asked for: if a Pod dies, it makes a new one; when you change the image it replaces Pods one at a time. You almost never create bare Pods, so use a Deployment.

📄 **Manifest:** [`manifests/01-deployment.yaml`](manifests/01-deployment.yaml). The lines that matter: `replicas: 2` (how many copies), `selector.matchLabels` and `template.metadata.labels` (the label `app: webapp` that ties the Deployment to its Pods), `image` (what to run), `readinessProbe` (a Pod gets customers only when this check passes), `resources` (a polite size for each Pod).

▶ **Do it**
```bash
kubectl apply -f kubernetes/assessment/manifests/00-namespace.yaml     # a separate room for the whole assessment
kubectl apply -f kubernetes/assessment/manifests/01-deployment.yaml
kubectl -n assessment rollout status deploy/webapp                     # waits until it is ready
kubectl -n assessment get deployment,pods -o wide
```
👀 **You should see** (names and ages differ):
```
deployment "webapp" successfully rolled out

NAME                     READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/webapp   2/2     2            2           40s

NAME                          READY   STATUS    RESTARTS   AGE
pod/webapp-6d8f7c9b5d-4kx2p   1/1     Running   0          40s
pod/webapp-6d8f7c9b5d-q7m9z   1/1     Running   0          40s
```
Prove the self-healing (optional but impressive): `kubectl -n assessment delete pod <one-pod-name>` then `kubectl -n assessment get pods`: a new Pod appears by itself.
📸 **Screenshot:** the `get deployment,pods` output showing `2/2` and `Running`.
📝 **Explain:** "I used a Deployment (not a bare Pod) so Kubernetes keeps 2 replicas running and replaces any Pod that fails. The `app: webapp` label connects the Deployment to its Pods and later to the Service. The readiness probe stops traffic going to a Pod that is not ready."

---
## Task 2: Expose it with a Service (3 marks)
🧠 **Idea.** Pods come and go and their addresses change. A **Service** gives them one stable name and address, and spreads customers across the Pods that match its **selector** and are ready.

📄 **Manifest:** [`manifests/02-service.yaml`](manifests/02-service.yaml): `type: ClusterIP` (reachable inside the cluster), `selector: app: webapp` (**must equal the Pods' label**), `port: 80` (the Service's port) → `targetPort: 80` (the container's port).

▶ **Do it**
```bash
kubectl apply -f kubernetes/assessment/manifests/02-service.yaml
kubectl -n assessment get svc,endpoints webapp
```
👀 **You should see** (the IPs differ; **two** addresses = two Pods behind the Service):
```
NAME             TYPE        CLUSTER-IP     EXTERNAL-IP   PORT(S)   AGE
service/webapp   ClusterIP   10.96.120.45   <none>        80/TCP    5s

NAME               ENDPOINTS                     AGE
endpoints/webapp   10.244.0.5:80,10.244.0.6:80   5s
```
**Verify access** (pick one):
```bash
kubectl -n assessment port-forward svc/webapp 8080:80        # leave it running, open another terminal
curl -s localhost:8080 | head -5                             # or open http://localhost:8080 in your browser
```
```
<!DOCTYPE html>
<html>
<head>
<title>Welcome to nginx!</title>
```
Browser lab (Killercoda, iximuz)? Add `--address 0.0.0.0` and open the lab's port panel for **8080**. No port-forward? Test from *inside* the cluster: `kubectl -n assessment run test --rm -it --image=busybox:1.36 --restart=Never -- wget -qO- webapp` (the Service name works as a web address inside the namespace).
📸 **Screenshot:** `get svc,endpoints` **and** the browser page (or the `curl` output).
📝 **Explain:** "A ClusterIP Service gives the Pods one stable address and load-balances across them. Its selector `app: webapp` matches the Pods' label, which is why the endpoints list shows both Pod IPs. If the selector were wrong, the endpoints would be empty (see Task 7)."

---
## Task 3: ConfigMap (3 marks)
🧠 **Idea.** Settings should live **outside the image**, so you can change them without rebuilding. A **ConfigMap** holds them; Kubernetes hands them to the Pod as **environment variables** or as **files**. We use both.

📄 **Manifests:** [`03-configmap.yaml`](manifests/03-configmap.yaml) holds three settings plus one config file. [`03b-deployment-uses-configmap.yaml`](manifests/03b-deployment-uses-configmap.yaml) is the **same Deployment** with the new lines marked `# <-- TASK 3`: `env: ... configMapKeyRef` (settings → environment variables) and a `volume` + `volumeMounts` (the file → `/etc/nginx/templates`). The nginx image fills `${APP_NAME}` etc. into that file when it starts, so **the web page now shows your configuration**.

▶ **Do it**
```bash
kubectl apply -f kubernetes/assessment/manifests/03-configmap.yaml
kubectl apply -f kubernetes/assessment/manifests/03b-deployment-uses-configmap.yaml
kubectl -n assessment rollout status deploy/webapp
kubectl -n assessment get configmap webapp-config
kubectl -n assessment exec deploy/webapp -- printenv APP_NAME APP_ENV WELCOME_MESSAGE
curl -s localhost:8080            # port-forward from Task 2 must be running again (it stops when the Pods are replaced)
```
👀 **You should see:**
```
Chai Stall Web
assessment
Welcome to the Chai Stall

Chai Stall Web: Welcome to the Chai Stall (env=assessment)
```
(The page changed from the nginx welcome page to **your** message: that proves the ConfigMap reached the application.)
**Bonus: change the config without touching the image** (examiners like this):
```bash
kubectl -n assessment patch configmap webapp-config --type merge -p '{"data":{"WELCOME_MESSAGE":"Diwali special: free biscuit with every chai"}}'
kubectl -n assessment rollout restart deploy/webapp && kubectl -n assessment rollout status deploy/webapp
```
Restart the port-forward and `curl`: the page shows the new message. (Environment variables are read **when a Pod starts**, so Pods must be restarted to pick up a change.) Put it back: `./kubernetes/assessment/scripts/run.sh 3`.
📸 **Screenshot:** `printenv` output + the page showing the message.
📝 **Explain:** "A ConfigMap stores non-sensitive configuration outside the image. I injected three keys as environment variables with `configMapKeyRef` and one key as a file mounted at `/etc/nginx/templates`. Changing the ConfigMap and restarting the Pods changes the behaviour without rebuilding the image."

---
## Task 4: Secret (3 marks)
🧠 **Idea.** A **Secret** is like a ConfigMap for sensitive values (passwords, keys). Kubernetes keeps it separate, can restrict who reads it, and does not print it in `describe`. **Important and honest:** the stored value is only **base64-encoded, not encrypted**: anyone who may read the Secret can decode it. Use RBAC to limit access, and never commit real secrets to Git (the values here are lab-only dummies).

📄 **Manifests:** [`04-secret.yaml`](manifests/04-secret.yaml) (`stringData` lets us write plain text; Kubernetes stores it encoded). [`04b-deployment-uses-secret.yaml`](manifests/04b-deployment-uses-secret.yaml) is the final Deployment, new lines marked `# <-- TASK 4`: `secretKeyRef` (value → environment variable) and a `secret` volume (one **file** per key, mode `0400` = only the owner can read).

▶ **Do it**
```bash
kubectl apply -f kubernetes/assessment/manifests/04-secret.yaml
kubectl apply -f kubernetes/assessment/manifests/04b-deployment-uses-secret.yaml
kubectl -n assessment rollout status deploy/webapp
kubectl -n assessment get secret webapp-secret
kubectl -n assessment describe secret webapp-secret
kubectl -n assessment get secret webapp-secret -o jsonpath='{.data.DB_USERNAME}'; echo
kubectl -n assessment get secret webapp-secret -o jsonpath='{.data.DB_USERNAME}' | base64 -d; echo
kubectl -n assessment exec deploy/webapp -- printenv DB_USERNAME
kubectl -n assessment exec deploy/webapp -- ls -lL /etc/secrets
```
👀 **You should see:**
```
NAME            TYPE     DATA   AGE
webapp-secret   Opaque   2      5s

Data
====
DB_PASSWORD:  16 bytes          ← describe shows sizes, never values
DB_USERNAME:  10 bytes

Y2hhaV9hZG1pbg==                ← what is stored (base64)
chai_admin                      ← decoded: encoding is not encryption

chai_admin                      ← the application sees it as an environment variable
-r-------- ... DB_PASSWORD      ← and as files, readable only by the owner
-r-------- ... DB_USERNAME
```
📸 **Screenshot:** `get secret`, the base64 value and its decoded form, and the `/etc/secrets` listing. **Do not** screenshot a real password.
📝 **Explain:** "A Secret keeps sensitive values out of the image and out of the Deployment file. I made it available to the application in two ways: as environment variables (`secretKeyRef`) and as read-only files (a `secret` volume, mode 0400). The data is base64-encoded, not encrypted, so access to Secrets must be restricted with RBAC."

---
## Task 5: Job (3 marks)
🧠 **Idea.** A **Deployment** runs forever. A **Job** runs a Pod **until it succeeds once**, then stops: perfect for a one-time task (a data migration, a cleanup). If the Pod fails, the Job retries up to `backoffLimit` times.

📄 **Manifest:** [`manifests/05-job.yaml`](manifests/05-job.yaml): `completions: 1` (one success needed), `backoffLimit: 2` (retries), `restartPolicy: Never` (a Job's Pod must be `Never` or `OnFailure`), a small `busybox` script that prints and sleeps 5 seconds.

▶ **Do it**
```bash
kubectl apply -f kubernetes/assessment/manifests/05-job.yaml
kubectl -n assessment wait --for=condition=complete job/one-time-task --timeout=120s
kubectl -n assessment get job one-time-task
kubectl -n assessment get pods -l job-name=one-time-task
kubectl -n assessment logs job/one-time-task
```
👀 **You should see:**
```
job.batch/one-time-task condition met

NAME            STATUS     COMPLETIONS   DURATION   AGE
one-time-task   Complete   1/1           8s         10s

NAME                  READY   STATUS      RESTARTS   AGE
one-time-task-x7k2p   0/1     Completed   0          10s

Task started on one-time-task-x7k2p
Sat Nov 28 10:00:00 UTC 2026
Cleaning the chai counter...
Task finished: DONE
```
`Complete`, `1/1` and a Pod in `Completed` are the proof that it succeeded. (To run it again: `kubectl -n assessment delete job one-time-task` first: a finished Job cannot be re-run.)
📸 **Screenshot:** `get job` (`1/1`) and the log with `Task finished: DONE`.
📝 **Explain:** "A Job runs a task to completion and then stops. `completions: 1` means one successful run is required, `backoffLimit: 2` allows two retries, and `restartPolicy: Never` stops the same Pod restarting forever. I verified success with `COMPLETIONS 1/1`, the `Completed` Pod and its log."

---
## Task 6: CronJob (3 marks)
🧠 **Idea.** A **CronJob** is a Job on a timetable: every time the schedule fires it creates a new Job. The schedule is five fields: **minute hour day-of-month month day-of-week**. `*/1 * * * *` = every minute; `0 7 * * *` = every day at 7:00.

📄 **Manifest:** [`manifests/06-cronjob.yaml`](manifests/06-cronjob.yaml): `schedule`, `concurrencyPolicy: Forbid` (never two runs at once), `successfulJobsHistoryLimit: 3` / `failedJobsHistoryLimit: 1` (how many old runs to keep), and the `jobTemplate` (what each run does).

▶ **Do it**
```bash
kubectl apply -f kubernetes/assessment/manifests/06-cronjob.yaml
kubectl -n assessment get cronjob every-minute-report
# wait about 1 to 2 minutes, then:
kubectl -n assessment get jobs
kubectl -n assessment get pods
kubectl -n assessment logs job/<one-of-the-job-names-above>
```
👀 **You should see** (one new Job per minute; names end in a number that differs):
```
NAME                  SCHEDULE      TIMEZONE   SUSPEND   ACTIVE   LAST SCHEDULE   AGE
every-minute-report   */1 * * * *   <none>     False     0        20s             1m

NAME                             STATUS     COMPLETIONS   DURATION   AGE
every-minute-report-29012345     Complete   1/1           3s         50s
every-minute-report-29012346     Complete   1/1           3s         5s

Sat Nov 28 10:01:00 UTC 2026
Chai stall report: all counters open
```
**Control it** (shows you understand it):
```bash
kubectl -n assessment patch cronjob every-minute-report -p '{"spec":{"suspend":true}}'    # pause it
kubectl -n assessment patch cronjob every-minute-report -p '{"spec":{"suspend":false}}'   # resume
kubectl -n assessment create job manual-run --from=cronjob/every-minute-report           # run it NOW, once
```
📸 **Screenshot:** `get cronjob` and `get jobs` showing at least two runs, and one run's log.
📝 **Explain:** "A CronJob creates a Job on a schedule written in cron format. `*/1 * * * *` fires every minute. `concurrencyPolicy: Forbid` prevents overlapping runs, and the history limits keep only the last few runs so old Jobs do not pile up."

---
## Task 7: Troubleshoot (4 marks)
🧠 **Idea.** Real troubleshooting is always the same three questions: **What is the state?** (`get`) → **Why?** (`describe`, `events`, `logs`) → **Fix it and prove it.** We break the app on purpose, find the cause with `kubectl`, and restore it.

▶ **Break it** (a typo in the image name, as in real life):
```bash
./kubernetes/assessment/scripts/break.sh
```
▶ **Step 1: what is the state?**
```bash
kubectl -n assessment get pods
```
```
NAME                      READY   STATUS             RESTARTS   AGE
webapp-5d4c8b7f9d-abcde   1/1     Running            0          9m      ← the old Pods still serve customers
webapp-5d4c8b7f9d-fghij   1/1     Running            0          9m
webapp-7c9b6d8f5c-klmno   0/1     ErrImagePull       0          20s     ← the NEW Pod cannot start
```
(It turns into `ImagePullBackOff` after a few seconds: Kubernetes keeps retrying, waiting longer each time.) The app did **not** go down: a Deployment replaces Pods one at a time and keeps the old ones until a new one is ready. Check: `kubectl -n assessment rollout status deploy/webapp --timeout=20s` says it is **waiting** and then times out.

▶ **Step 2: why?**
```bash
kubectl -n assessment describe pod webapp-7c9b6d8f5c-klmno | tail -8          # use the NEW Pod's name from step 1
kubectl -n assessment get events --sort-by=.lastTimestamp | tail -5
```
```
Warning  Failed   ...  Failed to pull image "nginx:1.27-alpne": ... manifest unknown / not found
Warning  Failed   ...  Error: ErrImagePull
Normal   BackOff  ...  Back-off pulling image "nginx:1.27-alpne"
```
**Root cause:** the image tag `1.27-alpne` has a typo (`alpine`), so the image does not exist.
▶ **Step 3: fix it, either way:**
```bash
# A) Fastest: go back to the previous good version of the Deployment
kubectl -n assessment rollout undo deploy/webapp
# B) Declarative (what a team would do): apply the file that holds the truth
kubectl apply -f kubernetes/assessment/manifests/04b-deployment-uses-secret.yaml
```
▶ **Step 4: prove it is restored**
```bash
kubectl -n assessment rollout status deploy/webapp
kubectl -n assessment get pods
./kubernetes/assessment/scripts/verify.sh
```
```
deployment "webapp" successfully rolled out
... 2 Pods Running 1/1 ...
✔ Tasks 1 to 7 all check out.
```
**A second fault (try it too):** `./kubernetes/assessment/scripts/break.sh selector` makes the Service point at **no Pod**: all Pods look `Running`, but customers cannot get in. Clue: `kubectl -n assessment get endpoints webapp` shows `<none>`. Compare the Service's selector (`kubectl -n assessment get svc webapp -o yaml | grep -A2 selector`) with the Pods' labels (`kubectl -n assessment get pods --show-labels`): `webap` is not `webapp`. Fix: `kubectl apply -f kubernetes/assessment/manifests/02-service.yaml`.
📸 **Screenshots:** the broken `get pods`, the `describe`/events showing the cause, and the healthy `get pods` after the fix.
📝 **Explain:** "I introduced a typo in the image tag. `get pods` showed a new Pod in `ErrImagePull` while the old Pods kept serving, because a Deployment rolls out gradually. `describe pod` and the events showed `Failed to pull image ... alpne`, so the root cause was a wrong image name. I fixed it with `kubectl rollout undo` (or by re-applying the correct manifest) and confirmed with `rollout status` and `get pods`. To prevent it: review image names in code review and let CI deploy a tested tag."

---
## Task 8: Demonstrate and explain (2 marks)
**The 3-minute demonstration, in this order** (use two terminals and one browser tab):
1. `kubectl -n assessment get all,configmap,secret`: "everything I built, in one namespace."
2. Open `http://localhost:8080` (port-forward on): "the application is running and shows the configuration from my ConfigMap."
3. `kubectl -n assessment delete pod <one>`, then `get pods`: "Kubernetes replaces it by itself: that is the Deployment."
4. `kubectl -n assessment exec deploy/webapp -- printenv DB_USERNAME`: "the Secret reached the application."
5. `kubectl -n assessment get job,cronjob,jobs`: "the Job finished once; the CronJob keeps running every minute."

**The resources and why** (say this in your own words):
| Resource | What it is | Why I used it | File |
|---|---|---|---|
| Namespace | a separate room in the cluster | keeps the assessment apart and easy to delete | `00-namespace.yaml` |
| Deployment | keeps N copies of the app running | self-healing, rolling updates | `01-…`, `03b-…`, `04b-…` |
| Pod | one running copy of the container | the unit Kubernetes runs | created by the Deployment |
| Service | a stable address + load balancing | Pods change, the address must not | `02-service.yaml` |
| ConfigMap | settings outside the image | change config without rebuilding | `03-configmap.yaml` |
| Secret | sensitive values, kept separate | no passwords in images or Git | `04-secret.yaml` |
| Job | runs to completion, once | a one-time task | `05-job.yaml` |
| CronJob | a Job on a schedule | a repeating task | `06-cronjob.yaml` |

---
## 📸 Screenshot checklist (one per task, at least)
| Task | Command to show (the screenshot must include the command **and** its output) |
|---|---|
| 1 | `kubectl -n assessment get deployment,pods -o wide` |
| 2 | `kubectl -n assessment get svc,endpoints webapp` + the page in the browser |
| 3 | `kubectl -n assessment exec deploy/webapp -- printenv APP_NAME APP_ENV WELCOME_MESSAGE` + the page |
| 4 | `kubectl -n assessment get secret webapp-secret` + the decoded value + `ls -lL /etc/secrets` |
| 5 | `kubectl -n assessment get job one-time-task` + `logs job/one-time-task` |
| 6 | `kubectl -n assessment get cronjob,jobs` (two or more runs) |
| 7 | broken `get pods` → `describe`/events → healthy `get pods` |
| 8 | `kubectl -n assessment get all,configmap,secret` |

**Save every output in one file:** `./kubernetes/assessment/scripts/evidence.sh` writes them to `kubernetes/assessment/evidence/outputs.txt` (paste from it into your submission).

## ✅ Before you submit
- [ ] Your manifests are in one folder, and every file applies cleanly (`kubectl apply -f <file>`).
- [ ] You changed the image to **the one you were given** (and the port, if it differs).
- [ ] Every task has a screenshot **with the command visible**, and an output block.
- [ ] Every explanation is in **your own words** (two or three sentences per task is enough).
- [ ] No real password, token or key anywhere (the dummy values here are fine for the lab).
- [ ] `./kubernetes/assessment/scripts/verify.sh` shows ✔ for Tasks 1 to 7 on **your** cluster.

## 🧯 When something is not right
| You see | What it means |
|---|---|
| `kubectl: command not found` / no cluster | install `kubectl` and start a cluster: `./cicd-observability/scripts/local-cluster.sh up` |
| Pod `ImagePullBackOff` right at the start | the image name is wrong, or the cluster cannot reach the internet (Task 7 shows how to read it) |
| `curl localhost:8080` says connection refused | the `port-forward` is not running (it stops when its Pod is replaced: start it again) |
| the page still shows "Welcome to nginx!" | Task 3's Deployment has not been applied/rolled out yet: `kubectl -n assessment rollout status deploy/webapp` |
| `no matches for kind` or `namespaces "assessment" not found` | apply `00-namespace.yaml` first |
| the Job cannot be re-applied | a finished Job is read-only: `kubectl -n assessment delete job one-time-task`, then apply again |
| the CronJob has not run | wait for the next full minute (up to 60 s); `kubectl -n assessment get cronjob` shows `LAST SCHEDULE` |

## 🧹 Clean up
```bash
./kubernetes/assessment/scripts/cleanup.sh -y       # deletes the namespace and waits until it is gone
```

## 🧪 How this reference is tested
`./kubernetes/assessment/scripts/verify.sh` checks Tasks 1 to 7. CI creates a real `kind` cluster, runs `run.sh`, breaks and fixes the app (both faults) and cleans up, on every change to this folder.
