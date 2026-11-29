# Helpers shared by the assessment scripts. Source it:  . "$(dirname "$0")/lib.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
M="$HERE/manifests"
NS=assessment
FAILS=0
say()  { printf '\033[1;36m▶ %s\033[0m\n' "$*"; }
okc()  { printf '  \033[1;32m✔\033[0m %s\n' "$*"; }
bad()  { printf '  \033[1;31m✖\033[0m %s\n' "$*"; [ -z "${2:-}" ] || printf '      \033[2m→ look: %s\033[0m\n' "$2"; FAILS=$((FAILS+1)); }
note() { printf '  \033[1;33m•\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m✖ %s\033[0m\n' "$*" >&2; exit 1; }
command -v kubectl >/dev/null 2>&1 || die "kubectl is not installed. See kubernetes/00-setup, or run: ./cicd-observability/scripts/local-cluster.sh up"
kubectl get --raw /readyz >/dev/null 2>&1 || die "no cluster answers. Check: kubectl config current-context ; kubectl get nodes"
k() { kubectl -n "$NS" "$@"; }
# The web page, fetched THROUGH the API server (no port-forward needed): page → the text the app answers
page() { kubectl get --raw "/api/v1/namespaces/$NS/services/webapp:80/proxy/" 2>/dev/null; }
# apply_file FILE...: apply and show one tidy line per object
apply_file() { for f in "$@"; do kubectl apply -f "$M/$f" | sed 's/^/    /'; done; }
rollout() { k rollout status deploy/webapp --timeout="${1:-180s}" >/dev/null 2>&1; }
