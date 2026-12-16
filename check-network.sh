#!/usr/bin/env bash
set -euo pipefail

profile=${1:-normal}
case "$profile" in
  normal|dns|ports|restricted) ;;
  *) echo "Usage: $0 [normal|dns|ports|restricted]" >&2; exit 1 ;;
esac

source "$HOME/localcoda/backend/cfg/conf"
if [[ "$EXT_DOMAIN_NAME" != *.nip.io ]]; then
  echo "This check needs the default nip.io domain" >&2
  exit 1
fi

host="probe${EXT_DOMAIN_NAME}"
address=$(getent ahostsv4 "$host" | awk 'NR == 1 {print $1}')
test_address=127.0.0.2
image=python:3.12-slim
container=$(docker run --rm -d --dns-option=ndots:5 \
  -p "$address:$LOCAL_RANDOMPORT_MIN-$LOCAL_RANDOMPORT_MAX:8000" \
  "$image" python -m http.server 8000)
trap 'docker rm -f "$container" >/dev/null' EXIT
port=$(docker port "$container" 8000/tcp | cut -d: -f2)

if ! curl --silent --fail --retry 5 --retry-connrefused --retry-delay 1 \
  --max-time 5 --output /dev/null "http://$host:$port/"; then
  echo "VM could not reach $host:$port" >&2
  exit 1
fi
echo "VM reached $host:$port"

docker exec -i "$container" python - "$profile" "$host" "$address" "$port" "$test_address" <<'PY'
import socket
import sys

profile, host, address, port, test_address = sys.argv[1:]
for name in ("xpkg.upbound.io", host):
    resolved = socket.gethostbyname(name)
    print(name, "with inherited search domains:", resolved)
    if (resolved == test_address) != (profile in ("dns", "restricted")):
        sys.exit(f"Unexpected DNS result for {name}")

try:
    with socket.create_connection((address, int(port)), timeout=3):
        reachable = True
except TimeoutError:
    reachable = False
print("Container reached the VM's published port:", reachable)
if reachable != (profile in ("normal", "dns")):
    sys.exit("Unexpected port reachability")
PY

docker run --rm --dns-search=. --dns-option=ndots:5 "$image" python -c '
import socket
import sys

test_address, host, address = sys.argv[1:]
if socket.gethostbyname("xpkg.upbound.io") == test_address:
    sys.exit("Registry still resolves to the test address")
if socket.gethostbyname(host) != address:
    sys.exit("Tutorial name does not resolve to the VM")
print("Both names resolved correctly with --dns-search=.")
' "$test_address" "$host" "$address"
