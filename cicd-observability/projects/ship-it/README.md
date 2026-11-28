# 🏁 Ship It: a CI/CD Factory on Kubernetes

> **The goal:** *Create CI/CD pipelines using Jenkins and GitHub Actions or GitLab CI with automated build and deployment stages.*
>
> ⏱ 2–3 hours · 🟡→🔴 · Needs: your course cluster (kind / Docker Desktop / minikube / Killercoda), `kubectl`, `helm`, about 3 GB of free memory, and [K05](../../../kubernetes/05-services/README.md) to [K16](../../../kubernetes/16-pod-security/README.md) under your belt. No cluster? Use the [Docker Compose edition](../../compose-edition/README.md).
>
> **After every phase run `./cicd-observability/projects/ship-it/scripts/verify.sh N`**: it asks the cluster and prints ✔ or ✖ with a hint.

> 🧭 **Before you begin (30 seconds, same for every project)**
> 1. Open a terminal **in the course folder** (the one that contains `cicd-observability/` and `cloud-native-ops/`). Check with `ls`. Every command below is written to run from there, so you never need `cd`.
> 2. `kubectl get nodes` must show every node **Ready**. If it errors, fix your cluster first (kind, minikube, Docker Desktop, Killercoda or iximuz all work).
> 3. Run **one project at a time**. Finished? Run its `cleanup.sh` before starting another.
> 4. Every step ends with a ✔ or ✖ line. If you see a ✖, read the `→` hint under it. Still stuck? Copy that line and what is printed after it, and ask.
> 5. In a browser lab (Killercoda, iximuz) pages like Grafana open through the lab's **port / Traffic** panel, not `localhost`; each step says which port.
> 6. 📝 **This is a demo, not production.** On a small lab (under about 2.6 GB free) the scripts print a *DEMO MODE* / *SMALL LAB* notice and switch to **smaller demo sizes** by themselves (for example Jenkins with a 512 MB Java heap, Prometheus keeping 2 hours of data); force the normal sizes with `SMALL_LAB=0`. A real cluster would give each of these tools more room (for example Jenkins about 2 GB, Prometheus several GB) and would run them on separate nodes. If a Pod stays Pending or keeps restarting, memory is the reason: free some or use a bigger cluster.
> 7. 💻 **Best way to learn: your own computer.** [Run every project on a local kind cluster](../../local-cluster/README.md) that stays up until you stop it (`local-cluster.sh check` tells you if your machine is ready).

## 🎯 The mission
The Chai Stall is deployed by an engineer typing `kubectl apply`. It broke production twice last month. **Build the factory that ships it, inside your cluster**: a commit is tested, scanned, built into an image, published, deployed to staging, approved by a human, and released to production with a strategy that **rolls itself back**. Then prove that every gate stops a different kind of bad change.

```mermaid
flowchart LR
  DEV[👩‍💻 git push] --> GT[(Gitea<br/>namespace cicd)]
  GT -->|webhook| JK
  subgraph JK [Jenkins · namespace cicd · one build Pod per run]
    T[🧪 test] --> C[⚡ secret scan ‖ chart + API-server check] --> B[📦 Kaniko build] --> S[🔍 Trivy] --> PU
  end
  PU[(registry<br/>:5000 / NodePort 30500)] --> ST[🧱 stall-staging<br/>helm release chai-stall]
  ST --> AP{🙋 approval}
  AP --> RT{{🚦 Gateway + HTTPRoute<br/>weights}}
  RT -->|"100/0 · 0/100 · 80/20"| BL[chai-blue]
  RT --> GR[chai-green]
  GR -.canary check fails.-> RB[↩ weights back, build red]
```

## 🧩 Every piece is something you already know
| In this project | You met it in | Where it shows |
|---|---|---|
| a build agent that is a **Pod**, deleted afterwards | K02, K20 | `kubectl -n cicd get pods -w` while a build runs |
| the pipeline may deploy to two namespaces and **nowhere else** | K14 RBAC | `kubectl auth can-i … --as=system:serviceaccount:cicd:jenkins-agent` |
| registry and Git server with **volumes** | K10 PVCs | `kubectl -n cicd get pvc` |
| the app's **probes, limits, PDB, securityContext** | K08, K09, K17, K16 | [`chart/chai-stall`](../../k8s/chart/chai-stall/templates/deployment.yaml) |
| namespaces **enforce `restricted`** | K16 Pod Security | a root Pod is refused by the API server |
| **rolling update**, **Recreate** | K06 | `strategy:` in the chart |
| **blue/green** and **canary** by traffic **weights** | K05, K12 | `kubectl -n stall-prod get httproute chai -o yaml` |
| a release that fails **prints why, then rolls back** (`helm rollback`, weights) | K06 `rollout undo` | `helm history` |
| secrets as env from a **Secret** | K07 | `jenkins-lab-secrets` |
| a failing pipeline step ≈ a scenario you solved | S1–S6 | the [scenario map](#-when-the-pipeline-fails-it-is-a-scenario-you-have-solved) at the end |

## 📋 The phases

| # | Phase | You prove | Time |
|---|---|---|---|
| 0 | Pre-flight | the cluster and tools are ready | 5 m |
| 1 | **Install the platform** | registry, Git server, Jenkins, Gateway run in your cluster | 15 m |
| 2 | **Your repo → Git server → Jenkins** | a push reaches Jenkins; jobs are generated from Git | 10 m |
| 3 | **The first green pipeline** | test → build → scan → push → staging → production | 25 m |
| 4 | **Ship a feature, test-first** | a `git push` reaches production by itself | 25 m |
| 5 | **Release four ways and watch** | recreate, rolling, blue/green, canary, and the same bug through three of them | 45 m |
| 6 | **Break it on purpose** | seven gates, seven different failures | 30 m |
| 7 | Extend the factory | your own check, button, stage | 20 m |
| 8 | The same pipeline on GitHub Actions / GitLab CI | a second CI runs it | 30 m |
| 9 | Clean up | | 5 m |

---

## Phase 0: Pre-flight (5 min)
**First time on this machine?** Get the course (if the folder already exists, git says so and you can ignore that) and go into it. Do NOT use `--depth`: Jenkins needs the full history.
```bash
git clone https://github.com/vellankikoti/docker-k8s-zero-to-hero.git
cd docker-k8s-zero-to-hero
git pull
```
Then check your machine:
```bash
./cicd-observability/scripts/doctor.sh --k8s
kubectl config current-context        # must be your THROWAWAY course cluster (kind-… / docker-desktop / minikube)
kubectl get nodes                     # all Ready
```
Fix every ✖. A classic: the context points at a cluster that is not yours. (No default StorageClass is only a note: `k8s-up.sh` then falls back to plain Pod storage for the registry and Git server, see the troubleshooting table.)

> 💡 Cluster too small? The platform needs about 3 GB. Docker Desktop: Settings → Resources → 6 GB+. No Gateway controller yet? Phase 1 installs one (the K12 one).

## Phase 1: Install the platform (15 min)
```bash
./cicd-observability/scripts/k8s-up.sh
./cicd-observability/projects/ship-it/scripts/verify.sh 1
```
It takes 5 to 10 minutes (images, Jenkins plugins). While you wait, read what it installs: [`k8s/platform/`](../../k8s/platform/):

| File | What it creates | Lab |
|---|---|---|
| `00-namespaces.yaml` | `cicd`, `stall-staging`, `stall-prod`; the last two **enforce Pod Security `restricted`** | K16 |
| `rbac.yaml` | ServiceAccount `jenkins-agent` and a Role in each stall namespace | K14 |
| `registry.yaml` | the image registry (PVC + two Services: cluster DNS and NodePort 30500) | K05, K10 |
| `gitea.yaml` | a Git server for *your* app repo | K04 |
| `jenkins-values.yaml` | Jenkins by Helm: **configured as code**, secrets from a Secret | K19, K20 |
| `prod-gateway.yaml` | production's `Gateway` + `HTTPRoute` | K12 |

### Look around (10 min): the cluster tells you everything
```bash
kubectl get pods -A | grep -vE 'kube-system|Running|Completed'     # nothing listed = all healthy
kubectl -n cicd get pods,svc,pvc
kubectl get ns --show-labels | grep -E 'cicd|stall'                # see the pod-security labels
```
Now two things you already know, in a new setting:
```bash
# 1. least privilege (K14): what may the PIPELINE'S ServiceAccount do?
kubectl auth can-i create deployments -n stall-prod  --as=system:serviceaccount:cicd:jenkins-agent    # yes
kubectl auth can-i create deployments -n kube-system --as=system:serviceaccount:cicd:jenkins-agent    # no

# 2. Pod Security (K16): the production namespace refuses a normal Pod
kubectl run rootpod --image=nginx -n stall-prod --dry-run=server
```
Read the refusal: *violates PodSecurity "restricted:latest"*. **Every image the pipeline ships must satisfy this**, or production will refuse it. That rule is your first, free, always-on security gate.

> 🔤 **One registry, two names.** Build Pods push to `registry.cicd.svc.cluster.local:5000` (cluster DNS). The node's kubelet cannot resolve cluster DNS, so it pulls from `localhost:30500` (the NodePort). Same bytes, same digest, two addresses. When an image "can't be pulled", ask first *who is pulling, and from where?* (Scenario S1.2.)

## Phase 2: Your repo → Git server → Jenkins (10 min)
Open the doors into the cluster, then create **your own** copy of the app:
```bash
./cicd-observability/scripts/forward.sh start
./cicd-observability/scripts/new-app-repo.sh
./cicd-observability/projects/ship-it/scripts/verify.sh 2
```
| Door | URL | Login |
|---|---|---|
| Jenkins | http://localhost:8081 | `admin` / `z2h-jenkins` |
| Git server | http://localhost:3001 | `z2h` / `z2h-gitea-pass` |
| Inbox | http://localhost:8025 | none |
| Staging | http://localhost:8082 | none |
| Production | http://localhost:8090 | none |

### 🧭 Who owns what (so nothing ever needs copying)
| | **The platform** (installed by `k8s-up.sh`) | **Your repo** (`~/chai-stall`) |
|---|---|---|
| What | the **logic of every pipeline stage** ([`k8s/pipeline/`](../../k8s/pipeline/): `stage.sh`, `k8s-deploy.sh`, `diagnose.sh`, …), the Jenkins and cluster setup | your **code** (`app/`), your **chart** (`chart/`), and the **shape** of your pipeline (`Jenkinsfile`: which stages, in which container, when) |
| Where it lives | a ConfigMap `z2h-pipeline`, mounted at `/opt/z2h` in every build Pod | your Git repository |
| Who changes it | the course, for everyone | you |
| To get a fix | `git pull` in the course repo, then **`./cicd-observability/scripts/k8s-up.sh`** (the one command you already know) | nothing: it is yours |

So a bug fix in how a stage works reaches everyone with one command and **no file is ever copied into your repo**. The same split exists in companies: a platform team owns the shared pipeline logic, product teams own their code and a small pipeline definition.

### 🌐 Using Killercoda or iximuz Labs (a browser lab)?
In a browser lab the cluster and your terminal live in a remote VM, so `http://localhost:8081` in *your* browser is **not** that VM. Two things make it work:

1. **`forward.sh start` detects the lab** (user `laborant`, a machine called `controlplane`, or Killercoda/iximuz markers) and listens on **all interfaces** instead of only `127.0.0.1`, because the lab's "open a port" feature reaches the VM from outside and cannot see a loopback-only listener. (Force it with `forward.sh start --lab`; force local-only with `--local`.)
2. **Expose each port with your lab's port feature** and open the link it gives you:

| Door | Port to expose | Killercoda |
|---|---|---|
| Jenkins | `8081` | menu → **Traffic / Ports** → enter `8081` |
| Git server | `3001` | same, `3001` |
| Inbox | `8025` | same, `8025` |
| Staging | `8082` | same, `8082` (after the first pipeline run) |
| Production | `8090` | same, `8090` |

In **iximuz Labs** use the lab's own port-exposing panel with the same port numbers. Inside the lab terminal nothing changes: `curl`, `git push` and `kubectl` keep using `http://localhost:PORT`.

> Jenkins and Gitea were tested behind a proxy that changes the client address (current Jenkins no longer ties its CSRF token to the client address, so *Build Now* works behind a lab proxy without any special setting). A yellow "reverse proxy set up is broken" notice in Jenkins' bell menu can appear in a lab; it is cosmetic and can be dismissed. If a page loads but a button fails, tell us which one.

> 📌 **Your app repo is not the course repo.** `new-app-repo.sh` made `~/chai-stall` and pushed it to the Git server *inside your cluster*. You commit and push **there**. No GitHub account, no tokens, and **nothing you do can touch the shared course repository.** (This also removes the old "which branch is Jenkins building?" confusion: Jenkins always builds `main` of `chai-stall`.)

```bash
cd ~/chai-stall && git log --oneline && git remote -v        # an ordinary Git repository with one commit
ls                                                           # app/  chart/  ci/  jenkins/  Jenkinsfile  Jenkinsfile.dynamic  pipeline-config.json
```
In **Gitea** (http://localhost:3001/z2h/chai-stall) look at *Settings → Webhooks*: one webhook points at Jenkins. In **Jenkins** open the **chai-stall** folder: `ci-cd`, `dynamic-checks`, `secrets-demo` and the `ops-*` buttons. Nobody clicked "New Item": the seed job read [`jenkins/jobs/*.groovy`](app-repo/jenkins/jobs/pipelines.groovy) from your repo and created them (Lab C03).

## Phase 3: The first green pipeline (25 min)
In a second terminal, watch the cluster work:
```bash
kubectl -n cicd get pods -w
```
In Jenkins open **chai-stall → ci-cd → Build Now**. (The first build only teaches Jenkins the pipeline's parameters; from the next one the button says **Build with Parameters**.)

**Watch the Pod appear.** A Pod named after the build starts with **five containers** (`jnlp` plus the four from [`ci/pod.yaml`](app-repo/ci/pod.yaml): `python`, `tools`, `kaniko`, `trivy`) and disappears when the build ends. Open one while it runs:
```bash
kubectl -n cicd describe pod -l jenkins=slave | grep -E 'Image:|Service Account|Containers:' 
```
The pipeline's stages, in [`Jenkinsfile`](app-repo/Jenkinsfile) (each stage's logic is in the platform's [`stage.sh`](../../k8s/pipeline/stage.sh): open it, it is short):

`Checkout → Test → [Secret scan ‖ Chart: lint + ask the API server] → Build image (Kaniko) → Scan image (Trivy) → Record the artifact → Deploy to staging → Approval → Release to production`

Things to notice:
- **Chart: lint + ask the API server** renders the Helm chart and sends it to the real API server with `--dry-run=server`: *the cluster itself* validates it (including Pod Security) **before** anything is built.
- **Kaniko** builds the image *without* a Docker daemon or the Docker socket, then pushes it to the registry. (The Compose edition mounted the Docker socket, which is root on the host; here, no.)
- **Deploy to staging** is `helm upgrade --install --wait`, then `helm test`. If the release is not healthy within 3 minutes, the build log first prints **the evidence** (Helm's message, the Deployment and Pods, the events, why each Pod is unhappy, what the containers printed: [`diagnose.sh`](../../k8s/pipeline/diagnose.sh)) and **only then rolls back**. (A plain `--atomic` rolls back first and deletes the very Pods you would need to look at.)
- At **Approval** the pipeline stops and waits for you. Press **Ship it**.

> ℹ️ **The scan stage and the network.** The scanner downloads its vulnerability database (from `mirror.gcr.io`, then `public.ecr.aws`, then `ghcr.io`: each is tried, twice) once per build. The default is `SCAN_MODE=report`: findings are shown and **nothing blocks**, even if no mirror is reachable (the log then says plainly that the image was *not* scanned). That is what lets the pipeline run on any cluster.
>
> To see the gate bite, run **Build with Parameters** with `SCAN_MODE=enforce`: a CRITICAL finding fails the build, and so does a scanner that cannot get its database (a gate that cannot check must not wave things through). If that fails with "no vulnerability database is reachable", your cluster has no route to those mirrors: use `report`. `skip` does not scan at all (labs only, never real life).

When it is green:
```bash
./cicd-observability/projects/ship-it/scripts/verify.sh 3
./cicd-observability/projects/ship-it/scripts/verify.sh 4
curl -s localhost:8082/api/info          # staging
curl -s localhost:8090/api/info          # production, through the Gateway
kubectl get deploy,pods,svc -n stall-staging
kubectl get deploy,pods,svc,httproute -n stall-prod
helm list -A
```
Open the build page: **Build Artifacts → `build-info.json`** holds the version, the image, its **digest** and the commit. That one file answers "what exactly runs in production, and where did it come from?" (Lab C04). Run it again with **Build with Parameters** and `REQUIRE_APPROVAL` unticked: no stop at all. That is continuous *deployment*; the first run was continuous *delivery*.

## Phase 4: Ship a feature, test-first (25 min)
The festival is coming: add **vada** (₹8). In **your** repo, the way a real team does: failing test first, then the code.

> 📍 **Where the files are:** in **your** repo, `~/chai-stall` (made by `new-app-repo.sh` in Phase 2), **not** in the course folder. The app is `~/chai-stall/app/app.py` and its tests are in `~/chai-stall/app/tests/`. Every block below starts with `cd ~/chai-stall`, so you can paste it from any folder. Check: `ls ~/chai-stall/app/app.py` (if it says *No such file*, run `./cicd-observability/scripts/new-app-repo.sh` from the course folder first).

**4a. 🔴 Red: push only the test.**
```bash
cd ~/chai-stall
cat > app/tests/test_menu.py <<'EOF'
"""The menu has vada (a new item for the festival season)."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import app  # noqa: E402


class MenuTests(unittest.TestCase):
    def test_vada_is_on_the_menu_for_8_rupees(self):
        self.assertEqual(app.MENU.get("vada"), 8)


if __name__ == "__main__":
    unittest.main()
EOF
git add -A && git commit -m "test: vada should be on the menu" && git push
```
Nothing else to press: the **webhook** starts a build within seconds. Watch `kubectl -n cicd get pods -w`: a build Pod appears, runs the tests, and the build goes **red at *Test***. Nothing was built, pushed or deployed: the stages after it were skipped. A broken change was stopped by a machine.

**4b. 🟢 Green: make it pass.**
```bash
cd ~/chai-stall
sed -i.bak 's/"biscuit": 5}/"biscuit": 5, "vada": 8}/' app/app.py && rm app/app.py.bak
grep -n '^MENU' app/app.py                                      # must now end with  "biscuit": 5, "vada": 8}
python3 -m unittest discover -s app/tests 2>&1 | tail -3        # passes on your laptop first (skip if python3 is not installed)
git commit -am "feat: add vada to the menu" && git push
```
*(On macOS the `sed -i.bak ... && rm ...app.py.bak` form above works as written. If `grep` shows no `vada`, the edit did not apply: open `~/chai-stall/app/app.py` in any editor and add `, "vada": 8` inside the `MENU = {...}` line near the top.)*
The build goes through to **Approval**. Press **Ship it**, then:
```bash
curl -s -X POST 'localhost:8090/order?item=vada'               # {"ok": true, "item": "vada", "price_inr": 8, ...}
kubectl -n stall-prod get pods -o wide                         # the Pods that serve it
helm history chai-blue -n stall-prod                           # which revision is that? (or chai-green)
```
✔ Your `git push` reached production, and you never typed a deploy command.

<details><summary>🧯 No build started after the push?</summary>

1. Gitea → your repo → **Settings → Webhooks → the hook → Recent Deliveries**: a red delivery shows the reason.
2. Jenkins also **polls every ~2 minutes** as a safety net. Wait, or press **Build Now**.
3. `git remote -v` must show `localhost:3001`; `./cicd-observability/scripts/forward.sh status` must show the Git server door open.
</details>

## Phase 5: Release four ways and watch what happens (45 min)

### 📖 The story
It is the night before Diwali. The chai stall has a new menu card and 2,000 customers arrive at 7 a.m. The owner must change the menu **while the stall is open**. There are four ways to do it, and each one is a different promise to the customer. You will release the same change four ways from Jenkins and **watch with `kubectl`** what each one does.

### 🧠 The idea: a strategy is only "which Pods run, and which weights"
Production has **two stalls**, `chai-blue` and `chai-green` (two Helm releases, **3 Pods each**). One signboard, the **HTTPRoute `chai`**, says what share of customers goes where: `blue=100 green=0`, or `60/40`, or `0/100`. Every strategy only changes what runs and the weights.

> **Why 3 Pods per stall, not 1 or 2?** With one Pod a release is invisible: the number just jumps from "old" to "new". With three you can *see* it: rolling moves one Pod at a time (3 → 4 → 3 …), a blue/green flip moves all three customers' worth at once, and a canary really splits. (Production chart value: `replicaCount: 3` in `k8s/chart/chai-stall/values-prod.yaml`. Real production sizes this from load.) Your current production may still show 2 Pods: the **next release** makes it 3.

| Way | In chai-stall words | Customers feel | Undo |
|---|---|---|---|
| **Blue/green** | build a second stall, taste its chai, then turn the signboard | nothing | turn it back: instant |
| **Rolling** | replace the cooks one at a time | old and new menu answer together for a while | `helm rollback` |
| **Recreate** | close the stall, change everything, reopen | **the stall is closed** for some seconds | redeploy |
| **Canary** | send 40 of 100 customers to the new stall, watch their faces | a few, only if the new menu is bad | weights back: instant |

### 🪟 What to open (once)
1. **Jenkins** http://localhost:8081 → **chai-stall → ci-cd → Build with Parameters**. Untick `REQUIRE_APPROVAL` so builds do not wait. You start every experiment here.
2. **Terminal A: the Pods** (leave it running):
```bash
kubectl -n stall-prod get pods -w
```
3. **Terminal B: the customers** (leave it running). One customer every half second asks the shop who served them. A failed answer prints `✖ FAILED`:
```bash
while true; do curl -sf -m 2 localhost:8090/api/info | sed -E 's/.*"version": "([^"]*)", "hostname": "(chai-[a-z]+)-.*/\2 v\1/' | grep . || echo "✖ FAILED"; sleep 0.5; done
```
You should see lines like `chai-blue v1.0.2`. (Nothing prints? The doors are closed: `./cicd-observability/scripts/forward.sh start`.)
4. **Any time, who gets the customers?** (the signboard):
```bash
kubectl -n stall-prod get httproute chai -o jsonpath='{range .spec.rules[0].backendRefs[*]}{.name}={.weight} {end}'; echo
```
```
chai-blue=100 chai-green=0
```
(It may say `chai-blue=0 chai-green=100`: whichever served last. Below, "live" is the colour with 100, "idle" is the other.)

> 💡 **Small laptop?** Blue/green and canary run **6** Pods at once (they are tiny, but a 2 GB lab may struggle). After an experiment, in Jenkins open **Operations → ops-retire → Build**: it scales the idle stall to 0 and gives the memory back.

**Every experiment is the same four steps:** ① pick the parameters in Jenkins and press **Build** · ② watch **Terminal A** (Pods) and **Terminal B** (customers) · ③ run the `kubectl` check shown · ④ undo.

---
### 🧪 5.1 Blue/green: the signboard flip
**① Jenkins:** `STRATEGY=bluegreen` → **Build**.
🔮 **Predict:** at the flip, does any customer fail? Do you see both versions at the same second?
**② Watch:**
- *Terminal A:* three new Pods `chai-green-…` go `0/1` → `1/1`, and a `chai-green-smoke` Pod ends `Completed` (that is `helm test`: the owner tasting the new stall's chai). The old `chai-blue-…` Pods **never move**.
- *Terminal B:* lines `chai-blue v1.0.N`, then, in one step, `chai-green v1.0.N+1`. No `✖ FAILED`.

**③ Check:** run the signboard command: `chai-blue=0 chai-green=100`. Then `helm list -n stall-prod`: **both** releases are there, the old stall is still warm.
**④ Undo in one second:** Jenkins → **Operations → ops-rollback → Build**. Run the signboard command again: it is back to `chai-blue=100`. Terminal B shows the customers moving back with no `✖ FAILED`.
🧠 **Takeaway:** the new version was proven **before** any customer saw it, and undo is instant. The price is **double the Pods** while both exist.

---
### 🧪 5.2 Rolling: replace the cooks one at a time
**① Jenkins:** `STRATEGY=rolling` → **Build**.
🔮 **Predict:** do old and new versions answer together? Does anyone fail?
**② Watch:**
- *Terminal A:* a **fourth** Pod appears (`maxSurge 1`: one extra at a time), becomes `1/1`, and only then an old Pod goes `Terminating` (`maxUnavailable 0`: a Ready Pod is never removed before its replacement is Ready). Then the next one the same way.
- *Terminal B:* for a few lines you see **both** `chai-blue v1.0.N` and `chai-blue v1.0.N+1` mixed. No `✖ FAILED`.

**③ Check:**
```bash
kubectl -n stall-prod rollout history deploy/chai-blue       # one numbered revision per release
helm history chai-blue -n stall-prod                         # Helm's diary: superseded ... deployed
```
**④ Undo:** `helm rollback chai-blue -n stall-prod` (another rolling update back, so it takes the same minute; watch Terminal A).
🧠 **Takeaway:** no extra Pods and no downtime, but for a while **two versions are live** (your app and database must cope), and a bad version reaches **real customers** while it rolls out.

---
### 🧪 5.3 Recreate: close the stall
**① Jenkins:** `STRATEGY=recreate` → **Build**.
🔮 **Predict:** how many seconds will customers fail?
**② Watch:**
- *Terminal A:* all three old Pods go `Terminating` **first**; only then do new Pods appear (`ContainerCreating` → `Running`).
- *Terminal B:* a run of `✖ FAILED` lines (this is the outage), then normal again on the new version.

**③ Check:** count the `✖ FAILED` lines in Terminal B and multiply by half a second. **That is your outage.** Write it in the table at the end.
🧠 **Takeaway:** the simplest and cheapest way, and the only one here with a **guaranteed outage**. It is right when two versions *cannot* run together (a one-time data migration, a dev environment), and wrong for a stall that is open.

---
### 🧪 5.4 Canary: ask 40 customers first
**① Jenkins:** `STRATEGY=canary`, `CANARY_PERCENT=40` → **Build**.
🔮 **Predict:** what share of customers get the new version, and what happens after the check?
**② Watch:**
- *Jenkins console:* `canary: deploying 1.0.N to chai-green and sending 40% of traffic to it`, then `...: 0 failed of 100 requests = 0% (limit 5%)`, then `promoted: 100% of traffic to chai-green`.
- *Terminal B:* for roughly 20 to 40 seconds about **4 in 10** lines say the new colour, the rest the old; then all new.

**③ Check:** the signboard command: the new colour has 100. The pipeline judged the canary by sending 100 orders **straight to the new stall**, so even a small canary is judged on its own answers.
**④ Undo:** **Operations → ops-rollback**.
🧠 **Takeaway:** the change went to a *slice* of customers first and a **machine** decided, not a person watching a graph.

---
### 🧪 5.5 A bad release, three ways (the experiment that matters)
In Jenkins tick **`INJECT_BUG`** ("30% of orders fail") and release the **same bug** three ways, one after the other. Keep Terminal B open and count `✖ FAILED` (it only shows failed *info* calls, so also watch the Jenkins console for the verdict).

| Run | Jenkins parameters | What the Jenkins console says | What customers see |
|---|---|---|---|
| **A** | `STRATEGY=canary`, `CANARY_PERCENT=40`, `INJECT_BUG` | `...: 31 failed of 100 requests = 31% (limit 5%)` → `canary removed: 100% of traffic back to chai-blue` → **red**: `The canary failed its health check: rolled back automatically.` | a **few** failed orders for under a minute, then all old |
| **B** | `STRATEGY=bluegreen`, `INJECT_BUG` | `chai-green fails its health check: NOT flipping traffic (production is unchanged)` → **red** | **nothing**: the signboard never turned |
| **C** | `STRATEGY=rolling`, `INJECT_BUG` | **red**: the build rolls the release back | the bug reached **real customers** while it rolled out |

(The numbers in your console differ; about 30 failures of 100 is the point.)
**Check after each run:**
```bash
kubectl -n stall-prod get httproute chai -o jsonpath='{range .spec.rules[0].backendRefs[*]}{.name}={.weight} {end}'; echo
helm list -n stall-prod                    # in A and B the bad release is still there with no customers
helm history chai-blue -n stall-prod       # a failed release shows "failed", then "rolled back" or "superseded"
```
**Clean up the bad stall:** Jenkins **Operations → ops-retire**.
🧠 **Takeaway:** the earlier the check, the fewer customers are hurt. Blue/green checks *before* customers; canary checks on a *few*; rolling checks while *everyone* is already on it.

---
### 📊 Fill in what you saw
| Way | Customers who failed | Extra Pods while releasing | Undo |
|---|---|---|---|
| Blue/green | | +3 | instant (`ops-rollback`) |
| Rolling | | +1 (3 → 4 → 3 ...) | a minute (`helm rollback`) |
| Recreate | | 0 | a minute |
| Canary | | +3 | instant, or automatic if it fails the check |

### 🧠 Which would you choose? (answer first, then open)
1. A tiny internal tool, 3 users, nobody cares for 30 seconds.
2. A payment page on festival day. Memory is no problem.
3. A big change where you are not sure it is good, and you have many customers.
4. A database migration that old code cannot read.
<details><summary>Answers</summary>

1. **Recreate**: simplest and cheapest. 2. **Blue/green**: the flip is invisible and undo is instant. 3. **Canary**: let a few customers and a machine find the problem first. 4. **Recreate** (or a planned maintenance window): two versions must never run together.
</details>

### 🔧 The manual buttons
Jenkins → chai-stall → **Operations** has `ops-status`, `ops-state`, `ops-promote`, `ops-rollback`, `ops-retire`. They run [`k8s-deploy.sh`](../../k8s/pipeline/k8s-deploy.sh) as the pipeline's own ServiceAccount. **Read that script once** (about 190 lines of `helm` and `kubectl`): you now know what each branch does. There is no magic in a deployment strategy: it is **which weights, when**.

### ✅ Check yourself, then clean up
```bash
./cicd-observability/projects/ship-it/scripts/verify.sh 5
```
It wants at least two image versions built and at least one **failed** build (you made several on purpose). Clean up: Jenkins **Operations → ops-retire → Build**, then `Ctrl+C` in Terminals A and B.

## Phase 6: Break it on purpose (30 min)
### 📖 The story
A pipeline you have never seen **fail** is a pipeline you do not trust. The chai-stall owner has seven guards at seven doors. Today you try to sneak a mistake past each one, and you watch the **right guard** stop you. The earlier a guard stops a mistake, the cheaper it is.

### 🪟 How every break works (the same four steps)
1. **Break:** run the commands shown, **in `~/chai-stall`** (your own repo). Each one ends with `git commit` and `git push`.
2. **Watch:** a build starts by itself within seconds (the webhook). Open Jenkins → **chai-stall → ci-cd** and look at the stage view, and keep `kubectl -n cicd get pods -w` in a terminal.
3. **Check:** the `kubectl` / `helm` commands shown.
4. **Undo:** `cd ~/chai-stall && git revert --no-edit HEAD && git push` (this starts a green build).

### 🧪 6.1 A failing test → the *Test* guard
You already did this in **Phase 4a**: the build went red at **Test** and nothing was built.

### 🧪 6.2 A leaked secret → the *Secret scan* guard
```bash
cd ~/chai-stall
printf '\nAPI_KEY = "AKIAABCDEFGHIJKLMNOP"\n' >> app/app.py && git commit -am "oops" && git push
```
🔮 **Predict:** which stage goes red? Does anything reach staging?
👀 **Watch:** the build goes **red at *Secret scan***. Its log prints the matching line (`app/app.py:...: API_KEY = "AKIA..."`) and then `✖ possible secret(s) found above.` The stages after it are skipped.
✅ **Check:** nothing changed in the cluster: `helm list -n stall-staging` shows the same release and revision as before.
🔙 **Undo:** `git revert --no-edit HEAD && git push`.
🧠 A key in Git is already stolen the moment it is pushed. The guard's job is to stop it **before an image is built** with it inside. *(The Kubernetes scenario it echoes: S4.2.)*

### 🧪 6.3 A manifest the cluster would refuse → the *Chart: lint + ask the API server* guard
```bash
cd ~/chai-stall
sed -i.bak '/^      securityContext:/,/seccompProfile/d' chart/chai-stall/templates/deployment.yaml && rm chart/chai-stall/templates/deployment.yaml.bak
git commit -am "remove the pod securityContext" && git push
```
(That deletes the three Pod-level `securityContext` lines. Check: `git diff HEAD~1 --stat` shows 3 lines removed.)
🔮 **Predict:** will an image even be built?
👀 **Watch:** **red at *Chart: lint + ask the API server***, with `violates PodSecurity "restricted"` in the log: the cluster itself said no, before anything was built.
✅ **Check:** `kubectl get ns stall-staging stall-prod --show-labels | grep pod-security` shows the namespaces **enforce** `restricted`: that is who refused.
🔙 **Undo:** `git revert --no-edit HEAD && git push`. *(Echoes S4.5 / Lab K16.)*

### 🧪 6.4 An image that runs as root → caught in staging
```bash
cd ~/chai-stall
sed -i.bak '/^USER 10001/d' app/Dockerfile && rm app/Dockerfile.bak
git commit -am "drop the non-root user" && git push
```
🔮 **Predict:** this time the build gets further. How far?
👀 **Watch:** the image **builds and is pushed**, then **red at *Deploy to staging***. In another terminal:
```bash
kubectl -n stall-staging get pods                     # the new Pod: CreateContainerConfigError
kubectl -n stall-staging describe pod -l app.kubernetes.io/name=chai-stall | tail -12
```
You should see `container has runAsNonRoot and image will run as root`. The pipeline prints this **evidence first**, then rolls the release back.
✅ **Check:** `helm history chai-stall -n stall-staging` (Helm's diary: `failed`, then `rolled back` or `superseded`) and `kubectl -n stall-staging get pods` (the good Pod is serving again).
🔙 **Undo:** `git revert --no-edit HEAD && git push`. *(This is exactly Scenario S4.5.)*

### 🧪 6.5 A typo in the image name → caught in staging
```bash
cd ~/chai-stall
sed -i.bak "s|localhost:30500/chai-stall'|localhost:30500/chai-stal'|" Jenkinsfile && rm Jenkinsfile.bak
git commit -am "typo in the image name" && git push
```
🔮 **Predict:** does the image get built? Which Pod state will you see?
👀 **Watch:** the image builds fine (the build uses another variable), then **red at *Deploy to staging***: `kubectl -n stall-staging get pods` shows `ErrImagePull` then `ImagePullBackOff`; `describe pod` shows `Failed to pull image ... chai-stal`. Evidence is printed, then the release rolls back.
🔙 **Undo:** `git revert --no-edit HEAD && git push`. *(Echoes S1.2.)*

### 🧪 6.6 A buggy release → the *canary* guard
This is **Phase 5.5**: release with `INJECT_BUG` ticked and watch the automatic rollback.

### 🧪 6.7 A robot asking for too much → the API server's *RBAC* guard
No commit needed:
```bash
kubectl -n kube-system get pods --as=system:serviceaccount:cicd:jenkins-agent
```
🔮 **Predict:** can the pipeline's own account look at other namespaces?
👀 **You should see:** `Error from server (Forbidden): pods is forbidden: User "system:serviceaccount:cicd:jenkins-agent" cannot list resource "pods" ... in the namespace "kube-system"`.
✅ **Check the other side:** `kubectl auth can-i create deployments -n stall-prod --as=system:serviceaccount:cicd:jenkins-agent` prints `yes`. Least privilege: it may do its job in `stall-prod` and nothing else. *(Echoes S4.4 / Lab K14.)*

### 📊 Rank the guards
Which guard caught each break, and **when**? Fill in:
| Break | Caught at | What it cost |
|---|---|---|
| 6.3 manifest | chart check | seconds |
| 6.2 secret | secret scan | seconds |
| 6.4 root, 6.5 typo | deploy to staging | a few minutes, **no customer** |
| 6.6 bug | canary in production | a few percent of customers, for under a minute |

The earlier the guard, the cheaper the mistake.

## Phase 7: Extend the factory (20 min)
Do **at least two**. Each one: **do → see → undo**, in `~/chai-stall`.

### 🧩 7.1 A new check that you wrote (no Jenkinsfile change)
```bash
cd ~/chai-stall
python3 - <<'PY'
import json
f = "pipeline-config.json"; d = json.load(open(f))
d["checks"].append({"name": "no TODOs", "container": "tools", "cmd": "! grep -rn TODO app/app.py"})
json.dump(d, open(f, "w"), indent=2)
PY
git commit -am "check: no TODOs" && git push
```
👀 **See:** Jenkins → chai-stall → **dynamic-checks → Build Now**: a new parallel stage **no TODOs** appears and goes green. Add `# TODO` to `app/app.py`, push, run again: **that stage goes red**. 🔙 `git revert --no-edit HEAD && git push`. ([C03](../../C03-job-dsl-dynamic/README.md))

### 🧩 7.2 A new button
```bash
cd ~/chai-stall
sed -i.bak "s/'retire'\]/'retire', 'analyse']/" jenkins/jobs/ops.groovy && rm jenkins/jobs/ops.groovy.bak
git commit -am "button: analyse" && git push
```
👀 **See:** Jenkins → **00-seed → Build Now**; then **chai-stall → Operations** has a new **ops-analyse**. Build it: the console says `no canary is running` (that is what `k8s-deploy.sh analyse` answers when no canary exists). (A brand-new *action* means changing platform logic in the course repo's `k8s/pipeline/k8s-deploy.sh`, then `k8s-up.sh`.)

### 🧩 7.3 Autoscaling (Lab K13)
```bash
./scripts/install-metrics-server.sh                       # from the course folder: the autoscaler needs numbers
cd ~/chai-stall
printf 'autoscaling:\n  enabled: true\n  minReplicas: 3\n  maxReplicas: 6\n' >> chart/chai-stall/values-prod.yaml
git commit -am "autoscaling on" && git push
```
Release with Jenkins (`STRATEGY=rolling`), then:
```bash
kubectl -n stall-prod get hpa -w
```
👀 **See:** a line like `chai-blue   Deployment/chai-blue   cpu: 2%/70%   3   6   3`: the HPA keeps 3 to 6 Pods by CPU. 🔙 `git revert --no-edit HEAD && git push` and release again.

### 🧩 7.4 A drain that cannot hurt (Lab K17)
Production has a PodDisruptionBudget (`minAvailable: 1`). In one terminal run the customer loop from Phase 5 (Terminal B). In another:
```bash
kubectl get nodes
kubectl drain <a-node-name> --ignore-daemonsets --delete-emptydir-data
```
👀 **See:** the drain moves Pods one by one (it **waits** rather than take the last Pod) and the customer loop shows **no `✖ FAILED`**. On a one-node `kind` cluster draining also removes your Jenkins, so **skip this one there**. 🔙 `kubectl uncordon <a-node-name>`.

### 🧩 7.5 A network rule (Lab K15)
Production already has a NetworkPolicy. Try to reach it from outside:
```bash
kubectl run t --rm -it --image=curlimages/curl -n default --restart=Never -- curl -m 3 chai-blue.stall-prod
```
👀 **See:** it **times out** (refused by the policy). Now from the allowed side:
```bash
kubectl run t --rm -it --image=curlimages/curl -n cicd --restart=Never -- curl -m 3 chai-blue.stall-prod
```
It answers. 🧠 *Why is `cicd` allowed and `default` not?* (Read `chart/chai-stall/templates/networkpolicy.yaml`.)

### 🧩 7.6 A new stage that guards image size
Add a stage after *Record the artifact* in `~/chai-stall/Jenkinsfile` that runs `test $(stat -c %s out/image.tar) -lt 157286400` (fail if the image is over 150 MB). Push; the stage is green. Lower the number until it goes red, then put it back.

## Phase 8: The same pipeline on GitHub Actions or GitLab CI (30 min)
Jenkins is one CI. Most teams today run **Git-hosted CI**. Follow [**C01**](../../C01-git-based-ci/README.md) Steps 2 to 4 with your fork: [`.github/workflows/chai-stall-ci.yml`](../../../.github/workflows/chai-stall-ci.yml) runs tests on three Python versions, unit-tests the alert rules, builds and scans the image and publishes it to GHCR, with deploy jobs behind **environments** and approvals. For GitLab, copy [`ci-examples/gitlab-ci.yml`](../../ci-examples/gitlab-ci.yml). Where the Jenkins pipeline ends with `helm upgrade` into *your* cluster, a hosted runner needs credentials to reach a cluster: that is the one real step you would add in a company (a short-lived token or OIDC, never a kubeconfig in a variable).

**Deliverable:** a green and a red run, and this table filled in:

| Concept | Jenkins (this project) | GitHub Actions | GitLab CI |
|---|---|---|---|
| pipeline file | `Jenkinsfile` | | |
| a parallel step | `parallel { }` | | |
| a manual approval | `input` | | |
| a secret | credential bound to env | | |
| a build artifact | `archiveArtifacts` | | |
| the build environment | a Pod from `ci/pod.yaml` | | |

<details><summary>Check the table</summary>

| Concept | Jenkins | GitHub Actions | GitLab CI |
|---|---|---|---|
| pipeline file | `Jenkinsfile` | `.github/workflows/*.yml` | `.gitlab-ci.yml` |
| a parallel step | `parallel { }` | jobs without `needs`, `strategy.matrix` | same stage, `parallel:matrix` |
| a manual approval | `input` | `environment` with required reviewers | `when: manual` |
| a secret | `withCredentials` / env from a Secret | `secrets.NAME` | masked CI/CD variable |
| a build artifact | `archiveArtifacts` | `actions/upload-artifact` | `artifacts: paths:` |
| the build environment | a Pod from `ci/pod.yaml` | `runs-on:` (a fresh VM) | `image:` + a runner |
</details>

## Phase 9: Clean up (5 min)
Want to **watch your releases on a dashboard and be paged when they fail**? Do [See Everything](../see-everything/README.md) *before* cleaning up.
```bash
./cicd-observability/scripts/forward.sh stop
./cicd-observability/scripts/k8s-down.sh
rm -rf ~/chai-stall                  # your repo copy (optional)
```

---

## 🔥 When the pipeline fails, it is a scenario you have solved
| The pipeline says… | Look with… | It is… |
|---|---|---|
| build Pod stays `Pending` | `kubectl -n cicd describe pod` ("Insufficient cpu/memory") | **S1.1** requests too big for the cluster |
| `ImagePullBackOff` for `localhost:30500/...` | `kubectl describe pod`; is the registry up? right tag? who pulls from where? | **S1.2** |
| release `CrashLoopBackOff` | `kubectl logs --previous` | **S1.3** |
| `helm test` can't reach the Service | `kubectl get endpoints` | **S3.1** no endpoints (selector ≠ labels) |
| `CreateContainerConfigError … runAsNonRoot` | `kubectl describe pod` | **S4.5** |
| `Forbidden … serviceaccount jenkins-agent` | `kubectl auth can-i … --as=…` | **S4.4** RBAC |
| registry/Gitea Pod `Pending` with a PVC | `kubectl get pvc,sc` | **S4.3** no StorageClass |
| rollout never finishes | `kubectl rollout status` / `helm history` | **S5.4** bad rollout |
| Pod `OOMKilled` | `kubectl describe pod` (`Last State`) | **S5.5** |
| `exceeded quota` | `kubectl describe quota` | **S6.2** |
| `kubectl apply` "worked" but nothing changed | wrong namespace / context | **S6.1** |

## ✅ Definition of done (self-assessment)
- [ ] The platform runs in **my cluster**; I can say what every Pod in `cicd` is for
- [ ] A `git push` to **my** repo reached production without me typing a deploy command
- [ ] I watched a build **Pod appear and disappear**, and I know which container did which stage
- [ ] I can explain the two registry names, and why the node uses `localhost:30500`
- [ ] I used `helm history`, `helm rollback` or the weights to go back, and checked with `kubectl`
- [ ] I saw the pipeline fail for a test, a secret, a rejected manifest, a root image, a bad image name and a bad canary, and matched each to a scenario
- [ ] I measured an outage (recreate) against none (rolling, blue/green)
- [ ] The same code ran through a Git-hosted CI
- [ ] `verify.sh` prints all ✔

## 🧯 Troubleshooting
| Symptom | Cause and fix |
|---|---|
| `k8s-up.sh` says "no default StorageClass" | normal on kubeadm / Killercoda-style clusters. It switches the registry and Git server to `emptyDir` (no volume needed). They then lose their data if their Pod restarts: re-run the pipeline / `new-app-repo.sh`. For real volumes, install a StorageClass (Lab K10) and run `k8s-up.sh` again |
| `k8s-up.sh` hangs on the registry / `kubectl -n cicd get pvc` shows `Pending` | you ran an older `k8s-up.sh` without a StorageClass: press Ctrl+C, `git pull`, run `k8s-up.sh` again (Scenario S4.3) |
| `k8s-up.sh` is slow | the first run pulls ~2 GB of images and Jenkins plugins: wait; `kubectl -n cicd get pods` shows progress |
| `k8s-up.sh`: Jenkins "did not finish installing" | `kubectl -n cicd logs jenkins-0 -c jenkins \| tail -30` (plugins download needs internet); run the script again |
| build Pod `ImagePullBackOff` for `gcr.io/kaniko-project/...` | the node cannot reach gcr.io: check the node's internet / proxy (on kind, `./scripts/load-image.sh` can preload images) |
| `forward.sh start` shows `○ jenkins stopped` (or production) | it now prints kubectl's own reason and a hint under each stopped door. Usual causes: the Pod is not Ready yet (`kubectl -n cicd get pods`: `jenkins-0` must be `2/2 Running`), or that local port is taken. Fix it, then run `forward.sh start` again. Logs: `/tmp/z2h-forward-<name>.log` |
| In a Killercoda / iximuz lab the URLs do not open | the lab's browser cannot see `127.0.0.1` inside the VM. `forward.sh start --lab` (automatic for user `laborant`) listens on `0.0.0.0`; then expose the port with the lab's port feature (see the box in Phase 2) |
| Jenkins answers **403 No valid crumb** to *Build Now* behind a proxy / lab | an old Jenkins version: this course pins Jenkins 2.580, which does not do this. Run `./cicd-observability/scripts/k8s-up.sh` again, then `kubectl -n cicd delete pod jenkins-0` |
| a fix was merged into the course repo but your pipeline still behaves the old way | stage logic is platform-owned: `git pull` in the course repo, then `./cicd-observability/scripts/k8s-up.sh` (it republishes the ConfigMap `z2h-pipeline`; the next build uses it). Only a change to the *shape* of the pipeline (the `Jenkinsfile` itself) needs a new repo: `new-app-repo.sh ~/chai-stall2` |
| `Deploy to staging` is red | the log now prints **the evidence before rolling back**: scroll to the `──── ` sections (Helm's message, Deployment and Pods, events, ReplicaSet conditions, container logs). `ReplicaSet conditions: FailedCreate … violates PodSecurity` = the namespace refused the Pod (S4.5); `Failed to pull image` = S1.2; `0/1 nodes are available` = S1.1 |
| `forward.sh` says staging was skipped | normal before the first pipeline run: nothing is deployed in `stall-staging` yet |
| `new-app-repo.sh`: cannot reach `localhost:3001` | `./cicd-observability/scripts/forward.sh start`; is port 3001 used by something else? |
| `git push`: `rejected (fetch first)` or `no upstream branch` | an earlier run of `new-app-repo.sh` left a *different* history on the Git server (it's disposable: your lab Git server only). Replace it with yours: `cd ~/chai-stall && git push -u --force origin main`. (`new-app-repo.sh` now does this itself and says so.) Jenkins builds whatever is on the server, so until this push succeeds it keeps building the OLD copy |
| `git push` asks for a password | the remote has the lab login in the URL (`git remote -v`); if you cloned another way use `z2h` / `z2h-gitea-pass` |
| Jenkins build: `No Kubernetes cloud was found` | Jenkins was installed without the chart's defaults: re-run `k8s-up.sh` |
| `Scan image (Trivy)` is red | open the stage's log: usually the scanner cannot download its database from `mirror.gcr.io` / `ghcr.io` (a lab with restricted egress). Re-run with `SCAN_MODE=report` (never blocks) or `skip`. A *finding* (a CRITICAL CVE) is different: fix it by building on a newer base image |
| `helm upgrade` times out in staging | the Pod is not Ready: `kubectl -n stall-staging describe pod`; the build log already shows the evidence (the `──── ` sections) and the release was rolled back; see the scenario table above |
| production `curl` returns nothing | is the door open (`forward.sh status`)? is the Gateway proxy up (`kubectl -n envoy-gateway-system get pods`)? is any release in `stall-prod`? |
| Canary check says `000` for every request | the build Pod cannot reach `chai-<colour>.stall-prod.svc.cluster.local`: the NetworkPolicy must allow namespace `cicd` (it does by default); did you edit it? |
| Start over | `./cicd-observability/scripts/k8s-down.sh -y && ./cicd-observability/scripts/k8s-up.sh` |
| Test the whole thing automatically | `./cicd-observability/scripts/k8s-selftest.sh` (about 15 minutes) |

## 💼 For your CV / portfolio
> *Built a Kubernetes-native CI/CD platform: Jenkins (Configuration as Code, Job DSL, declarative pipelines with per-build Pods), Gitea webhooks, daemonless image builds with Kaniko, an in-cluster registry, Helm releases with atomic rollback, Pod Security `restricted` and least-privilege RBAC as deployment gates, and blue/green, rolling, recreate and canary releases driven by Gateway API traffic weights with automated canary analysis and rollback.*

➡️ Next: [🏁 See Everything](../see-everything/README.md)
