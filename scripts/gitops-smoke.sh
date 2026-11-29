#!/usr/bin/env bash
set -euo pipefail
image="$1"
base="/aurora-admin-angular/"
container="aurora-ci-${GITHUB_RUN_ID:-local}-$$"
tmp=$(mktemp -d)
trap 'docker rm -f "$container" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT
docker run --name "$container" --detach --read-only --cap-drop ALL \
  --security-opt no-new-privileges --user 101:101 \
  --tmpfs /tmp:rw,noexec,nosuid,size=16m -p 127.0.0.1::8080 "$image" >/dev/null
endpoint="http://$(docker port "$container" 8080/tcp)"
ok=0
for i in $(seq 1 30); do
  if [[ "$(curl --silent --max-time 2 "$endpoint/")" == ok ]]; then ok=1; break; fi
  sleep 1
done
test "$ok" = 1 || { docker logs "$container"; exit 1; }
test "$(docker image inspect --format '{{.Config.User}}' "$image")" = '101:101'
curl -fsS "$endpoint$base" -o "$tmp/index"
curl -fsS "$endpoint${base}app/exemplo-isolado/preview" -o "$tmp/deep"
cmp "$tmp/index" "$tmp/deep"
curl -sS -D "$tmp/redirect" -o /dev/null "$endpoint${base%/}?probe=1"
grep -iq '^HTTP/.* 308 ' "$tmp/redirect"
grep -iq "^Location: ${base}?probe=1" "$tmp/redirect"
test "$(curl -s -o /dev/null -w '%{http_code}' "$endpoint${base}missing-ci-asset.js")" = 404
test "$(curl -s -o /dev/null -w '%{http_code}' "$endpoint/not-this-app")" = 404
python3 - "$endpoint" "$base" "$tmp/index" <<'PY'
import re, sys, urllib.request
endpoint, base, index = sys.argv[1:]
html=open(index, encoding='utf-8').read()
urls=set(re.findall(r'(?:href|src)=["\']([^"\']+?\.(?:js|mjs|css)(?:\?[^"\']*)?)["\']', html))
urls={url for url in urls if not url.startswith(('http://','https://','//','data:'))}
assert urls, 'No app scripts/styles in built HTML'
for url in urls:
    if url.startswith('/'):
        assert url.startswith(base), f'unscoped asset URL: {url}'
        path=url
    else:
        path=base+url.removeprefix('./')
    with urllib.request.urlopen(endpoint+path, timeout=5) as response:
        assert response.status == 200 and response.headers.get_content_type() != 'text/html' and response.read(16), path
PY
