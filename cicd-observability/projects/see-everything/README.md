# 🏁 See Everything: metrics, logs, traces and alerts, inside your cluster

> ⏱ about 2 hours (the ⭐ steps are a 40-minute live path) · 🟡→🔴 · Needs: any cluster you already used for the Kubernetes labs (kind, minikube, Docker Desktop, Killercoda, iximuz), 2.5 GB free memory, `kubectl`, `helm`, `python3`
> **The goal:** watch a real app with Prometheus, Alertmanager and Grafana; add logs (Loki) and traces (Jaeger); then **break it five ways and get the email before a customer complains.**

> ⚠️ **Memory:** see-everything (~2.5 GB) and production-ready (~3 GB) are **not meant to run at the same time on a small lab** (two nodes of ~2 GB each cannot hold both). Run one, `cleanup.sh` it, then the other. If the cluster's `kube-controller-manager` or `kube-scheduler` starts crash-looping, the cluster ran out of memory: every `up.sh` checks for that and tells you what to do.

> 🧭 **Before you begin (30 seconds, same for every project)**
> 1. Open a terminal **in the course folder** (the one that contains `cicd-observability/` and `cloud-native-ops/`). Check with `ls`. Every command below is written to run from there, so you never need `cd`.
> 2. `kubectl get nodes` must show every node **Ready**. If it errors, fix your cluster first (kind, minikube, Docker Desktop, Killercoda or iximuz all work).
> 3. Run **one project at a time**. Finished? Run its `cleanup.sh` before starting another.
> 4. Every step ends with a ✔ or ✖ line. If you see a ✖, read the `→` hint under it. Still stuck? Copy that line and what is printed after it, and ask.
> 5. In a browser lab (Killercoda, iximuz) pages like Grafana open through the lab's **port / Traffic** panel, not `localhost`; each step says which port.
> 6. 📝 **This is a demo, not production.** On a small lab (under about 2.6 GB free) the scripts print a *DEMO MODE* / *SMALL LAB* notice and switch to **smaller demo sizes** by themselves (for example Jenkins with a 512 MB Java heap, Prometheus keeping 2 hours of data); force the normal sizes with `SMALL_LAB=0`. A real cluster would give each of these tools more room (for example Jenkins about 2 GB, Prometheus several GB) and would run them on separate nodes. If a Pod stays Pending or keeps restarting, memory is the reason: free some or use a bigger cluster.
> 7. 💻 **Best way to learn: your own computer.** [Run every project on a local kind cluster](../../local-cluster/README.md) that stays up until you stop it (`local-cluster.sh check` tells you if your machine is ready).

## 🧠 The idea, in one chai stall
A chai stall owner who can't see his stall is guessing. Give him five things:

| What the owner has | In our cluster | It answers |
|---|---|---|
| 📒 **the ledger**: orders today, how long each took | **Prometheus** (metrics) | *how much? how fast? how many failed?* |
| 📓 **the diary**: "10:42 sugar finished, customer angry" | **Loki** (logs) | *what exactly happened?* |
| 🎫 **the token's journey**: counter → kitchen → handover | **Jaeger** (traces) | *where did THIS order get stuck?* |
| 📢 **the whistle**: the neighbour shouts when the stall is empty | **Alertmanager** + the **inbox** | *tell me before the customer does* |
| 🪧 **the notice board**: everything on one wall | **Grafana** | *the whole picture, at a glance* |

You already met these as *kubectl* tricks in the 60 scenarios (`get pods`, `logs`, `describe`, `events`). Here the cluster **keeps** that evidence, draws it, and **calls you**.

```
 customer ──▶ Chai Stall (2 Pods) ──/metrics──▶ Prometheus ──rules──▶ Alertmanager ──▶ 📬 inbox (Mailpit)
                    │  │                              │
                    │  └─ traces (OTLP) ─▶ Jaeger     └──▶ Grafana ◀── Loki ◀── Alloy ◀── Pod logs
                    └──── logs (stdout) ───────────────────────────────────────────────┘
```
Everything runs from files in this folder: the rules, the dashboard and the datasources are **code**, applied with `kubectl`, reviewed in git.

## 🧰 Step 0: start it ⭐ (8 minutes, then it checks itself)
**First time on this machine?** Get the course (if the folder already exists, git says so and you can ignore that) and go into it. Do NOT use `--depth`: Jenkins needs the full history.
```bash
git clone https://github.com/vellankikoti/docker-k8s-zero-to-hero.git
cd docker-k8s-zero-to-hero
git pull
```
Then start it:
```bash
./cicd-observability/projects/see-everything/scripts/up.sh
```
It installs a light registry + inbox, builds the Chai Stall image **inside your cluster**, installs Prometheus, Alertmanager and Grafana (the same chart as lab K19), adds Loki, Alloy and Jaeger, publishes the rules and the dashboard, releases the app with Helm, starts a tiny customer, and **ends by running `verify.sh`**. You want to see this at the end:

```
✔ Everything works: you can see metrics, logs, traces, alerts and the inbox.
```
If a line shows ✖, it prints the exact `kubectl` command to look with. Run `./cicd-observability/projects/see-everything/scripts/verify.sh --wait 300` to retry. Not sure what a step does? Every script is short and commented: read it.

**Only after `up.sh` has finished and printed the ✔ line above**, open the doors (they stay open in the background). If you run this too early it tells you so and stops; nothing is broken, just run `up.sh` first:
```bash
./cicd-observability/scripts/forward.sh start observability
```
The last lines show a table: every door, its port, and ✔ when it answers. On your own computer open `http://localhost:PORT`.
**In Killercoda / iximuz** the script detects the lab and listens on every interface; then open the lab's port panel (Killercoda: menu → **Traffic / Ports**), type the port and open the link:

| Door | Port |
|---|---|
| Grafana (the notice board) | `3000` |
| Prometheus | `9090` |
| Alertmanager | `9093` |
| Jaeger (traces) | `16686` |
| Inbox (Mailpit) | `8025` |
| The Chai Stall app | `8083` |

A **502 Bad Gateway** from the lab link means the door is closed or listening on `127.0.0.1` only: run `./cicd-observability/scripts/forward.sh stop` then `./cicd-observability/scripts/forward.sh start observability --lab`.

## 🔭 Step 1: the notice board ⭐ (5 minutes)
Open **Grafana** http://localhost:3000 (in a lab: port 3000; login admin / `z2h-grafana`) → **Dashboards → Chai Stall: Service Overview**. Set refresh **5s**, range **15 minutes**.
Read it top to bottom: *Is it up?* → *Traffic, errors, latency* → *The SLO* → *Logs*. Those are the **four golden signals** (traffic, errors, latency, saturation). One look should tell you "fine" or "not fine".
👀 **You should see (healthy):** *Is it up?* shows 2 Pods up; *Traffic* a steady line of orders; *Errors* at 0; *p95 latency* well under 0.5 s; the SLO panel green. If the lines are flat at 0, give the tiny customer a minute: `kubectl -n stall-demo get pods` must show `loadgen` Running.
🔮 **Predict:** if one of the 2 app Pods died, which panel would show it first? (Try it in Step 2 with `scale`.)

## 📒 Step 2: ask Prometheus yourself (10 minutes)
http://localhost:9090 → *Graph*. Try these, one at a time, and say what each means in chai-stall words:
```promql
up{job="chai-stall"}                                            # 1 per Pod that answers
sum(rate(http_requests_total{job="chai-stall"}[1m]))            # orders per second
sum by (item) (rate(orders_total[1m]))                          # the BUSINESS metric: which item sells?
histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{path="/order"}[5m])))   # p95: 19 of 20 customers wait less than this
kube_deployment_status_replicas_available{namespace="stall-demo"}   # the cluster's own numbers (kube-state-metrics)
```
*How does Prometheus know the Pods exist?* → `kubectl -n stall-demo get servicemonitor chai-stall -o yaml`. A **ServiceMonitor** says "scrape every Service with these labels". Scale the app (`kubectl -n stall-demo scale deploy chai-stall --replicas=3`) and watch `up` grow from 2 series to 3 **without touching Prometheus**. Put it back with `--replicas=2`.
👀 **You should see:** `up{job="chai-stall"}` returns one row per Pod, each with value `1`; the orders-per-second query returns a number above 0; `kube_deployment_status_replicas_available{namespace="stall-demo"}` returns `2`. An empty result usually means the doors or the tiny customer are not running: `kubectl -n stall-demo get pods`.

## 📢 Step 3: alerts as code ⭐ (10 minutes)
Open [`manifests/20-rules.yaml`](manifests/20-rules.yaml): one `PrometheusRule` object. The Prometheus Operator loads it by itself; **no file to mount, no restart**. Read the four groups: `sli` (recording rules), `symptoms`, `slo` (burn rates), `capacity` (the cluster's view).

**Test the rules without a cluster**, the way a team does in CI:
```bash
./cicd-observability/projects/see-everything/tests/run.sh      # needs Docker; unit-tests every alert with fake data
```
**Change one rule and watch it arrive.** The alert `ChaiStallHighLatency` fires when orders are slower than **500 ms**. We will change that to **200 ms** by editing the file, not the cluster.

1. **See what the cluster has now** (look for `> 0.5`):
```bash
kubectl -n observability get prometheusrule chai-stall -o yaml | grep "order_latency_p95:5m >"
```
2. **Edit the file, then apply it:**
```bash
F=cicd-observability/projects/see-everything/manifests/20-rules.yaml
sed -i.bak 's/job:order_latency_p95:5m > 0.5/job:order_latency_p95:5m > 0.2/' $F
kubectl apply -f $F
```
3. **Check it arrived** (wait ~30 seconds, then run step 1 again; it must now say `> 0.2`). Prometheus picks the file up on its own, which you can see in the browser too:
   - open Prometheus (http://localhost:9090, or your lab's port 9090 link),
   - top menu **Alerts**, find `ChaiStallHighLatency`, click it to open: the *expression* now shows `> 0.2`.
   (Older Prometheus versions: **Status → Rules** instead.)
4. **Undo:**
```bash
mv $F.bak $F && kubectl apply -f $F
```
That is the whole GitOps idea: **the file is the truth**; change the file, apply, and the cluster follows. Nothing was restarted.

> Seeing nothing in Prometheus? First check the door is open: `./cicd-observability/scripts/forward.sh status`. Then check the rule exists: `kubectl -n observability get prometheusrule`.

## 📓 Step 4: logs and traces ⭐ (10 minutes)
1. Grafana → **Explore** → pick **Loki** → `{service="chai-stall"} | json`. Every line the Pods printed, kept for 48 h, even after a Pod dies.
2. Narrow to trouble: `{service="chai-stall"} | json | level="error"` (quiet now; the game day fills it).
3. Open Jaeger http://localhost:16686 → service `chai-stall` → *Find Traces*. One bar per order: where did the time go?
4. The bridge: in a log line that has a `trace_id`, click it. Grafana jumps to **that exact request in Jaeger**. That is how you go from "something failed" to "*this* is where".

## 🔥 Step 5: the game day ⭐ (25 minutes)
### 📖 The story
It is 7 p.m. on the busiest evening. You are on call. Something is about to go wrong, and your job is to **see it before a customer calls**, find the cause, and fix it. Five different things can go wrong. Each one is one Helm change, so putting it back is always one honest command.

### 🪟 What to open (once)
1. Grafana → **Chai Stall: Service Overview** (refresh **5s**, range **15 minutes**).
2. The inbox: http://localhost:8025.
3. A terminal with the Pods: `kubectl -n stall-demo get pods -w`.
4. A second terminal for the commands below.
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh list         # the five incidents
```
**Every incident is the same four steps:** ① cause it · ② watch the dashboard, the Pods and the inbox · ③ investigate with `kubectl` and the logs · ④ recover. Run **one at a time**, and finish ④ before the next.


---
### 🧪 5.1 `errors`: a bad release, 30% of orders fail
**① Cause** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh start errors
```
🔮 **Predict first:** will the Pods look broken? Which panel moves first?
**② Watch:**
- *Pods:* **nothing looks wrong**: `Running 1/1`, no restarts. The app is up, it just answers badly. That is why you need metrics.
- *Dashboard:* the **Error ratio** panel climbs to about 30%; **Burn rate** and **Error budget** move.
- *Inbox:* after about **4 minutes** an email whose subject starts `[FIRING:1] OrderSLOFastBurn`. To wait for it with progress every 30 s, run this in terminal 2:
  ```bash
  ./cicd-observability/projects/see-everything/scripts/gameday.sh watch OrderSLOFastBurn
  ```

**③ Investigate like on call:**
```bash
helm history chai-stall -n stall-demo        # revision 2 "deployed", revision 1 "superseded": a release caused this
```
Grafana → Explore → Loki: `{service="chai-stall"} | json | level="error"`: the error lines, each with a `trace_id`; click one to jump into Jaeger.
**④ Recover** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh recover
```
Within a minute or two the error ratio falls and a `[RESOLVED]` email follows.
🧠 **Echoes S5.4.** *Metrics told you; `kubectl` alone would not have.*

### 🧪 5.2 `slow`: every order takes 800 ms
**① Cause** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh start slow
```
🔮 **Predict:** errors? or something else?
**② Watch:** *Pods:* all fine. *Dashboard:* the **latency p95** line jumps to about 0.8 s; the error ratio stays at 0. *Inbox:* `[FIRING:1] ChaiStallHighLatency` (it fires once the p95 stays above 0.5 s for 30 s; p95 is measured over 5 minutes, so allow a few minutes).
**③ Investigate:** Jaeger http://localhost:16686 → service `chai-stall` → **Find Traces**: every order is a long bar. Open one: the time is spent inside the order itself, not in the network.
**④ Recover** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh recover
```
🧠 **Echoes S5.2.** *Slow is not down: no error rate would ever have caught it.*

### 🧪 5.3 `crashloop`: a typo in the config
**① Cause** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh start crashloop
```
🔮 **Predict:** do customers notice? (Think about `maxUnavailable: 0` from the rolling update.)
**② Watch:** *Pods:* the two old Pods stay `Running` (the rolling update never removes a Ready Pod before its replacement is Ready) and **one new Pod** shows `CrashLoopBackOff` with the RESTARTS count climbing. *Dashboard:* customers are fine. *Inbox:* `[FIRING:1] ChaiStallPodRestarting`.
**③ Investigate:**
```bash
kubectl -n stall-demo get pods
```
✔ One new Pod shows `CrashLoopBackOff`; the two old ones stay `Running 1/1`.
```bash
kubectl -n stall-demo logs -l app.kubernetes.io/name=chai-stall --previous --tail=3 --prefix --ignore-errors
```
✔ You see `ValueError: could not convert string to float: 'thirty-percent'` for the crashing Pod. The `error: previous terminated container ... not found` lines belong to the two healthy Pods (they never crashed): ignore them. ✖ Nothing about `ValueError`? → wait 30 s (the Pod must have crashed once) and run it again.
The log names the bad value (`thirty-percent` is not a number).
**④ Recover** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh recover
```
*Echoes S1.3.*

### 🧪 5.4 `bad-image`: a typo in the image tag
**① Cause** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh start bad-image
```
🔮 **Predict:** do customers notice?
**② Watch:** *Pods:* the new Pod is `ErrImagePull` then `ImagePullBackOff`; the old Pods keep serving. *Dashboard:* **nothing changes for customers**. *Inbox:* `[FIRING:1] ChaiStallReplicasUnavailable` (it waits 1 minute).
**③ Investigate:**
```bash
kubectl -n stall-demo get events --field-selector reason=Failed --sort-by=.lastTimestamp
```
✔ `Failed to pull image "localhost:30500/chai-stall:1.0.0-typo" ... NotFound`, then `Error: ErrImagePull`, then `Error: ImagePullBackOff`.
**④ Recover** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh recover
```
*Echoes S1.2.*
🧠 *Customers felt nothing, and the alert still fired.* That is why you alert on the **cluster's** view too, not only on customer pain.

### 🧪 5.5 `outage`: replicas set to 0
**① Cause** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh start outage
```
🔮 **Predict:** how fast does the alert come, and why is it the only **critical** one?
**② Watch:** `kubectl -n stall-demo get pods` says `No resources found`. Dashboard **Is it up?** goes to 0 and traffic to 0. Inbox: `[FIRING:1] ChaiStallDown` (30 seconds, severity critical).
**③ Investigate:** `kubectl -n stall-demo get deploy chai-stall` shows `0/0`; `helm history chai-stall -n stall-demo` shows who scaled it.
**④ Recover** (terminal 2):
```bash
./cicd-observability/projects/see-everything/scripts/gameday.sh recover
```

---
### 📊 Fill in what you saw
| Incident | Did customers notice? | First signal | How you found the cause |
|---|---|---|---|
| errors | | error ratio | `helm history` + logs |
| slow | | latency p95 | Jaeger |
| crashloop | | restarts | `logs --previous` |
| bad-image | | unavailable replicas | `describe pod` |
| outage | | up = 0 | `get pods` |

The runbook the emails link to: [`docs/runbook.md`](docs/runbook.md). After one incident write a postmortem from [`docs/postmortem-template.md`](docs/postmortem-template.md).

## 🎯 Step 6: the error budget (10 minutes)
The SLO says **99% of orders succeed**, so you may fail 1%. Start `errors` and read three panels: *Burn rate* (how many times faster than allowed), *Error budget remaining*, *Error ratio vs the SLO line*. At 30% failure the burn rate is ~30: the budget of a whole month is gone in about a day. That is why the fast-burn alert **pages**, and the slow-burn one only **emails**. Recover, then ask: *would you ship a risky release when the budget is nearly spent?*

## 🧑‍🍳 Step 7: make it yours
Pick one, do it with files in this folder, run `tests/run.sh` and `verify.sh`:
- A new alert: `ChaiStallNoOrders`, firing when `rate(orders_total[5m]) == 0` for 5 minutes (a stall can be *up* and still sell nothing).
- A new dashboard panel: orders per item as a bar gauge. Edit `dashboards/chai-stall.json`, run `up.sh` again (it re-publishes the dashboard).
- Point the same stack at **your own app** from the Canteen Rush project: give its Service a `/metrics` and a ServiceMonitor.

## 🧯 When something is not right
| You see | Look here |
|---|---|
| `up.sh` stops at the registry | `kubectl -n cicd get pods,pvc`: a `Pending` PVC means no StorageClass (Scenario S4.3); `k8s-up.sh` falls back to plain Pod storage and tells you |
| image build fails | `kubectl -n cicd logs job/build-chai-image`: a pull error means this cluster cannot reach Docker Hub |
| Grafana has no dashboard | `kubectl -n monitoring get cm chai-stall-dashboard`; `kubectl -n monitoring logs deploy/kube-prometheus-stack-grafana -c grafana-sc-dashboard` |
| `Prometheus scrapes both Pods` is ✖ | `kubectl -n stall-demo get servicemonitor`; Prometheus → *Status → Targets* |
| no logs in Loki | `kubectl -n observability logs deploy/alloy | tail`: usually a permissions or Loki-not-ready message |
| no email | Alertmanager http://localhost:9093 → *Status*: is the `email` receiver there? `kubectl -n mail get pods` |
| cluster feels slow | this stack wants ~2.5 GB. Close other projects: `./cicd-observability/projects/see-everything/scripts/cleanup.sh` |

## 🧹 Clean up
```bash
./cicd-observability/projects/see-everything/scripts/cleanup.sh              # removes everything this project added, AND Prometheus/Grafana
./cicd-observability/projects/see-everything/scripts/cleanup.sh --keep-monitoring   # keeps Prometheus/Grafana for the Kubernetes monitoring lab
```
It asks `Continue? [y/N]`: type `y` and press Enter (add `-y` to skip the question). It waits until the namespaces are really gone and tells you if anything is still terminating. The registry and the inbox stay (other projects use them); `./cicd-observability/scripts/k8s-down.sh` removes those.

## ✅ What you can now say in an interview
*"I run Prometheus, Alertmanager, Grafana, Loki and Jaeger on Kubernetes with the Prometheus Operator. Rules, dashboards and datasources are code in git, unit-tested with promtool. I define SLOs with burn-rate alerts, and I practise incidents on purpose with a game day."*
