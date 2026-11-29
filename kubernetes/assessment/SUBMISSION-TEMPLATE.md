# Kubernetes Practical Assessment: my submission

**Name:** ____________  **Roll no.:** ____________  **Cluster used (kind / minikube / Docker Desktop / lab):** ____________
**Container image used:** ____________  **Namespace:** ____________

> Fill every box in **your own words**. Put each screenshot in a `screenshots/` folder and write its file name below. Keep the manifests in a `manifests/` folder.

## Task 1: Deployment (4)
- Manifest: `manifests/______.yaml`
- Command and output: *(paste `kubectl get deployment,pods -o wide`)*
- Screenshot: `screenshots/______.png`
- Explanation (what a Deployment is, why not a bare Pod, what the label does): ______

## Task 2: Service (3)
- Manifest: ______  ·  Service type and why: ______
- Output of `kubectl get svc,endpoints`: ______
- How I verified access (port-forward / curl / browser): ______  ·  Screenshot: ______
- Explanation (selector, port, targetPort): ______

## Task 3: ConfigMap (3)
- Manifest: ______  ·  Keys stored: ______
- How I injected it (environment variables / file): ______
- Proof it reached the application: ______  ·  Screenshot: ______
- Explanation: ______

## Task 4: Secret (3)
- Manifest: ______  ·  How I made it available (environment / file): ______
- Proof (do **not** show a real password): ______  ·  Screenshot: ______
- Explanation (why a Secret, and why base64 is not encryption): ______

## Task 5: Job (3)
- Manifest: ______  ·  What the task does: ______
- Output of `kubectl get job` and `logs`: ______  ·  Screenshot: ______
- Explanation (completions, backoffLimit, restartPolicy): ______

## Task 6: CronJob (3)
- Manifest: ______  ·  Schedule and what it means: ______
- Output showing at least two runs: ______  ·  Screenshot: ______
- Explanation (concurrencyPolicy, history limits): ______

## Task 7: Troubleshooting (4)
- The fault I found: ______
- Commands I used to find it and what each told me: ______
- Root cause: ______
- The fix, and how I proved it worked: ______  ·  Screenshots (broken / cause / fixed): ______
- How to prevent it next time: ______

## Task 8: Demonstration (2)
- The resources I used and why (one line each): ______
- Anything I would improve for production (for example more replicas, resource limits, a real secret store): ______
