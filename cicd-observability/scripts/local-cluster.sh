#!/usr/bin/env bash
# local-cluster.sh: run ALL course projects on your own computer, in a kind cluster (Kubernetes inside Docker).
#
#   ./cicd-observability/scripts/local-cluster.sh check     can this computer run it? (memory, CPUs, disk, free ports, Docker)
#   ./cicd-observability/scripts/local-cluster.sh up        install kind/kubectl/helm if missing (no sudo), create the cluster "z2h"
#   ./cicd-observability/scripts/local-cluster.sh tools     only install kind, kubectl and helm (if missing)
#   ./cicd-observability/scripts/local-cluster.sh status    is it running? which context? which doors are open?
#   ./cicd-observability/scripts/local-cluster.sh pause     stop it, keep everything (frees memory; resume later)
#   ./cicd-observability/scripts/local-cluster.sh resume    start it again where you left off
#   ./cicd-observability/scripts/local-cluster.sh down [-y] delete the cluster and everything in it
#
# Needs: Docker (Docker Desktop on macOS/Windows, Docker Engine on Linux), bash, curl. Windows: use a WSL2 (Ubuntu) terminal.
set -euo pipefail
CLUSTER=z2h
CTX="kind-$CLUSTER"
KIND_VERSION=0.24.0          # its default node image is Kubernetes 1.31 (the admission policies need 1.30+)
KUBECTL_VERSION=1.31.2
HELM_VERSION=3.16.2
HERE="$(cd "$(dirname "$0")" && pwd)"
CONFIG="$HERE/../k8s/kind/kind-config.yaml"
BIN="${HOME:-/tmp}/.local/bin"
case ":$PATH:" in *":$BIN:"*) ;; *) PATH="$BIN:$PATH" ;; esac; export PATH

say()  { printf '\033[1;36m▶ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[1;32m✔\033[0m %s\n' "$*"; }
bad()  { printf '  \033[1;31m✖\033[0m %s\n' "$*"; FAILS=$((FAILS+1)); }
note() { printf '  \033[1;33m•\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m✖ %s\033[0m\n' "$*" >&2; exit 1; }
FAILS=0

# What each project needs from the cluster, in MiB (demo sizes; the cluster itself and Docker's own overhead come on top).
NEED_INFRA=800; NEED_SEE=1500; NEED_PROD=1500; NEED_SHIP=2000
OVERHEAD=900                 # kind node, kubelet, CoreDNS, metrics and the Docker VM itself
DOORS="8081 3001 8025 8082 8090 3000 9090 9093 16686 8083"

# ---- the numbers about THIS computer (LC_* variables exist so the tests can fake them) -------------------------------------
docker_ok() { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }
mem_mb()  { [ -n "${LC_MEM_MB:-}" ] && { echo "$LC_MEM_MB"; return; }; docker info --format '{{.MemTotal}}' 2>/dev/null | awk '{printf "%d", $1/1048576}'; }
cpus()    { [ -n "${LC_CPUS:-}" ] && { echo "$LC_CPUS"; return; }; docker info --format '{{.NCPU}}' 2>/dev/null; }
disk_mb() { [ -n "${LC_DISK_MB:-}" ] && { echo "$LC_DISK_MB"; return; }; df -Pk "${HOME:-/}" 2>/dev/null | awk 'NR==2{printf "%d", $4/1024}'; }
host_mb() {
  if [ -r /proc/meminfo ]; then awk '/MemTotal/{printf "%d", $2/1024}' /proc/meminfo
  elif command -v sysctl >/dev/null 2>&1; then sysctl -n hw.memsize 2>/dev/null | awk '{printf "%d", $1/1048576}'; fi
}
port_busy() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

verdict() {   # verdict NAME NEED_MIB AVAIL_MIB
  local need=$2 avail=$3
  if [ "$avail" -lt "$need" ]; then bad "$1 needs about $need MiB free in the cluster: you have about $avail MiB"
  elif [ "$avail" -lt $((need * 13 / 10)) ]; then note "$1: fits, but tight (needs ~$need MiB, you have ~$avail MiB). Works; may be slow"
  else ok "$1 fits (needs ~$need MiB, you have ~$avail MiB)"; fi
}

cmd_check() {
  FAILS=0
  say "Can this computer run the course projects? (checks only: changes nothing)"
  echo "Docker"
  if ! command -v docker >/dev/null 2>&1; then
    bad "Docker is not installed. macOS/Windows: https://www.docker.com/products/docker-desktop  ·  Linux: https://docs.docker.com/engine/install/"
    echo "  (Windows: install Docker Desktop with the WSL2 backend, then run these scripts from a WSL2 Ubuntu terminal)"
    return 1
  fi
  if ! docker_ok; then bad "Docker is installed but not running. Start Docker Desktop (wait for 'Engine running'), or on Linux: sudo systemctl start docker"; return 1; fi
  ok "Docker is running ($(docker version --format '{{.Server.Version}}' 2>/dev/null || echo '?'))"
  local mem cpu disk avail
  mem=$(mem_mb); cpu=$(cpus); disk=$(disk_mb); avail=$((mem - OVERHEAD)); [ "$avail" -gt 0 ] || avail=0
  echo "Resources Docker can give the cluster"
  if [ "$mem" -ge 6000 ]; then ok "memory: $mem MiB"
  elif [ "$mem" -ge 4000 ]; then note "memory: $mem MiB. Enough for one project at a time; 6 GB+ is comfortable. Docker Desktop: Settings → Resources → Memory"
  else bad "memory: $mem MiB is too little. Docker Desktop: Settings → Resources → Memory → 6 GB (8 GB if you can)"; fi
  [ "$cpu" -ge 4 ] && ok "CPUs: $cpu" || note "CPUs: $cpu (4 is comfortable; fewer means slower builds). Docker Desktop: Settings → Resources → CPUs"
  [ "$disk" -ge 20000 ] && ok "free disk: $((disk / 1024)) GB" || { [ "$disk" -ge 10000 ] && note "free disk: $((disk / 1024)) GB (20 GB is comfortable: images add up)" || bad "free disk: $((disk / 1024)) GB is too little (need 10 GB, 20 GB comfortable)"; }
  local hm; hm=$(host_mb || true)
  [ -z "${hm:-}" ] || [ "$hm" -ge $((mem + 1500)) ] || note "your computer has $hm MiB in total; Docker is allowed $mem MiB. Leave a little for your own apps"
  echo "Which projects fit (run ONE at a time; clean up before the next)"
  verdict "Infra Factory   (Terraform)    " $NEED_INFRA "$avail"
  verdict "See Everything  (observability)" $NEED_SEE "$avail"
  verdict "Production Ready (operations)   " $NEED_PROD "$avail"
  verdict "Ship It         (CI/CD, Jenkins)" $NEED_SHIP "$avail"
  echo "Ports the doors will use on this computer"
  local busy=""
  for p in $DOORS; do port_busy "$p" && busy="$busy $p"; done
  if [ -z "$busy" ]; then ok "all free: $DOORS"
  elif kubectl config current-context 2>/dev/null | grep -q "^$CTX$" && pgrep -f "kubectl.*port-forward" >/dev/null 2>&1; then note "in use:$busy (your own port-forwards from forward.sh, probably). Stop them: ./cicd-observability/scripts/forward.sh stop"
  else bad "already used by another program:$busy. Close it, or the matching door will not open"; fi
  echo
  if [ "$FAILS" -eq 0 ]; then printf '\033[1;32m✔ This computer can run the projects.\033[0m Next:  %s up\n' "$0"; else printf '\033[1;31m✖ %s thing(s) to fix first (above).\033[0m\n' "$FAILS"; return 1; fi
}

# ---- tools (user-level install, checksum-verified, no sudo) ----------------------------------------------------------------
os_arch() {
  case "$(uname -s)" in Linux) OS=linux ;; Darwin) OS=darwin ;; *) die "This script runs on Linux, macOS or WSL2. On Windows open a WSL2 (Ubuntu) terminal." ;; esac
  case "$(uname -m)" in x86_64|amd64) ARCH=amd64 ;; arm64|aarch64) ARCH=arm64 ;; *) die "unsupported CPU: $(uname -m)" ;; esac
}
sha_of() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
fetch_verified() {   # fetch_verified URL SUMURL OUTFILE   (SUMURL's first field is the hash)
  local t; t=$(mktemp -d); curl -fsSL -m 300 -o "$t/f" "$1" || die "download failed: $1 (is the internet reachable?)"
  local want; want=$(curl -fsSL -m 60 "$2" | awk '{print $1}')
  [ -n "$want" ] && [ "$(sha_of "$t/f")" = "$want" ] || die "checksum mismatch for $1 (refusing to install it)"
  mv "$t/f" "$3"; rm -rf "$t"
}
ensure_tools() {
  os_arch; mkdir -p "$BIN"
  if ! command -v kind >/dev/null 2>&1; then say "Installing kind $KIND_VERSION into $BIN"
    fetch_verified "https://kind.sigs.k8s.io/dl/v$KIND_VERSION/kind-$OS-$ARCH" "https://kind.sigs.k8s.io/dl/v$KIND_VERSION/kind-$OS-$ARCH.sha256sum" "$BIN/kind"; chmod +x "$BIN/kind"; fi
  if ! command -v kubectl >/dev/null 2>&1; then say "Installing kubectl $KUBECTL_VERSION into $BIN"
    fetch_verified "https://dl.k8s.io/release/v$KUBECTL_VERSION/bin/$OS/$ARCH/kubectl" "https://dl.k8s.io/release/v$KUBECTL_VERSION/bin/$OS/$ARCH/kubectl.sha256" "$BIN/kubectl"; chmod +x "$BIN/kubectl"; fi
  if ! command -v helm >/dev/null 2>&1; then say "Installing helm $HELM_VERSION into $BIN"
    local t; t=$(mktemp -d)
    fetch_verified "https://get.helm.sh/helm-v$HELM_VERSION-$OS-$ARCH.tar.gz" "https://get.helm.sh/helm-v$HELM_VERSION-$OS-$ARCH.tar.gz.sha256sum" "$t/h.tgz"
    tar -xzf "$t/h.tgz" -C "$t" && mv "$t/$OS-$ARCH/helm" "$BIN/helm" && chmod +x "$BIN/helm"; rm -rf "$t"; fi
  command -v python3 >/dev/null 2>&1 || die "python3 is needed by the course scripts (macOS: xcode-select --install; Ubuntu: sudo apt install python3)"
  case ":$ORIG_PATH:" in *":$BIN:"*) ;; *) note "added $BIN for this run. For new terminals add to your shell profile:  export PATH=\"$BIN:\$PATH\"" ;; esac
}
ORIG_PATH="${PATH#"$BIN:"}"

cluster_exists() { kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; }

cmd_up() {
  cmd_check || { [ "${LC_FORCE:-0}" = 1 ] || die "fix the ✖ above first (or LC_FORCE=1 to try anyway)"; }
  ensure_tools
  if cluster_exists; then say "The cluster '$CLUSTER' already exists: reusing it"
    docker ps -a --format '{{.Names}} {{.State}}' | grep -q "^$CLUSTER-control-plane exited" && { say "It was paused: starting it"; docker start "$CLUSTER-control-plane" >/dev/null; }
  else
    say "Creating the kind cluster '$CLUSTER' (first time: 2 to 4 minutes, it downloads the node image)"
    kind create cluster --config "$CONFIG" --wait 240s || die "kind could not create the cluster. Common causes: Docker has too little memory, or an old cluster is half-created: ./cicd-observability/scripts/local-cluster.sh down -y   then   up"
  fi
  kubectl config use-context "$CTX" >/dev/null
  say "Waiting for the node to be Ready"
  kubectl wait --for=condition=Ready node --all --timeout=180s >/dev/null || die "the node is not Ready: kubectl get nodes ; kubectl -n kube-system get pods"
  kubectl get --raw /readyz >/dev/null 2>&1 || die "the API server does not answer yet; wait a minute: kubectl get nodes"
  echo; ok "kubectl now points at $CTX (Kubernetes $(kubectl version -o json 2>/dev/null | python3 -c 'import sys,json;print(json.load(sys.stdin)["serverVersion"]["gitVersion"])' 2>/dev/null || echo '?'))"
  cat <<MSG

  Your cluster is ready. Run ONE project (its README has every step); clean it up before the next:
     Infra Factory      ./cloud-native-ops/projects/infra-factory/scripts/up.sh
     See Everything     ./cicd-observability/projects/see-everything/scripts/up.sh
     Production Ready   ./cloud-native-ops/projects/production-ready/scripts/up.sh
     Ship It            ./cicd-observability/scripts/k8s-up.sh

  Open the doors in your browser (http://localhost:PORT) after a project's up.sh has finished:
     ./cicd-observability/scripts/forward.sh start observability     # Grafana 3000 · Prometheus 9090 · Alertmanager 9093 · Jaeger 16686 · Inbox 8025 · App 8083
     ./cicd-observability/scripts/forward.sh start                   # Jenkins 8081 · Git server 3001 · Inbox 8025 · Staging 8082 · Production 8090

  Take a break:   $0 pause     (and later: $0 resume)       Start over:   $0 down -y
MSG
}

cmd_status() {
  command -v docker >/dev/null 2>&1 && docker_ok || die "Docker is not running"
  command -v kind >/dev/null 2>&1 || die "kind is not installed yet: $0 up"
  if cluster_exists; then ok "cluster '$CLUSTER' exists ($(docker ps -a --format '{{.Names}} {{.State}}' | grep "^$CLUSTER-control-plane" | cut -d' ' -f2))"; else die "no cluster '$CLUSTER': $0 up"; fi
  [ "$(kubectl config current-context 2>/dev/null)" = "$CTX" ] && ok "kubectl points at $CTX" || note "kubectl points at '$(kubectl config current-context 2>/dev/null)': switch with  kubectl config use-context $CTX"
  kubectl get nodes 2>/dev/null || note "the cluster does not answer: paused?  $0 resume"
  "$HERE/forward.sh" status 2>/dev/null || true
}
cmd_pause()  { docker stop "$CLUSTER-control-plane" >/dev/null && ok "paused: everything is kept, nothing is using memory. Continue later with: $0 resume"; }
cmd_resume() { docker start "$CLUSTER-control-plane" >/dev/null && say "waiting for the API server" && until kubectl get --raw /readyz >/dev/null 2>&1; do sleep 3; done && kubectl wait --for=condition=Ready node --all --timeout=180s >/dev/null && ok "back where you left off. Doors from before are closed: ./cicd-observability/scripts/forward.sh start"; }
cmd_down() {
  if [ "${1:-}" != "-y" ]; then printf "Delete the cluster '%s' and everything in it? [y/N] " "$CLUSTER"; read -r a; [ "$a" = y ] || [ "$a" = Y ] || exit 0; fi
  "$HERE/forward.sh" stop >/dev/null 2>&1 || true
  if command -v kind >/dev/null 2>&1 && cluster_exists; then kind delete cluster --name "$CLUSTER" && ok "cluster deleted"; else ok "no cluster '$CLUSTER' (nothing to delete)"; fi
}

case "${1:-}" in
  check)  cmd_check ;;
  up)     cmd_up ;;
  tools)  ensure_tools; ok "kind $(kind version | cut -d' ' -f2), kubectl $(kubectl version --client -o json | python3 -c 'import sys,json;print(json.load(sys.stdin)["clientVersion"]["gitVersion"])'), helm $(helm version --short)" ;;
  status) cmd_status ;;
  pause)  cmd_pause ;;
  resume) cmd_resume ;;
  down)   shift; cmd_down "${1:-}" ;;
  *) sed -n '2,13p' "$0"; exit 1 ;;
esac
