# Shared settings for the workstation scripts.
set -euo pipefail
NAME=${NAME:-uu-restart-lab}
REGION=${REGION:-ams3}
SIZE=${SIZE:-s-1vcpu-512mb-10gb}
IMAGE=ubuntu-24-04-x64
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESULTS="$ROOT/results"
host() { cat "$ROOT/.host"; }
ssh_to() { ssh -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$ROOT/.known_hosts" -o ConnectTimeout=10 "root@$(host)" "$@"; }
# Replace public IPv4 addresses with a placeholder before a log goes into results/.
# Keeps 0.0.0.0 and 127.0.0.1 so listener addresses stay readable.
redact() { sed -E 's/\b0\.0\.0\.0\b/ANYADDR/g; s/\b127\.0\.0\.1\b/LOOPBACK/g; s/\b([0-9]{1,3}\.){3}[0-9]{1,3}\b/<ip>/g; s/ANYADDR/0.0.0.0/g; s/LOOPBACK/127.0.0.1/g'; }
