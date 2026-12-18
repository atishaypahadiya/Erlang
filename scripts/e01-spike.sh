#!/usr/bin/env bash
# The E01 spike: L20's planted twin, built and started in a fresh VM beside a
# local Supabase stack, under load, at each VM size given. One directory of
# JSON per size under dist/e01-spike/.
#
# The twin is copied into a throwaway repository first, because the runner
# takes a git bundle. The copy gains the fixture's
# stub beside it, which answers the pages' fetches on the loopback.
#
# Usage: scripts/e01-spike.sh [prepare | <cpus>x<GiB> ...]   (default: 2x4 4x8)
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

root=dist/e01-spike
repo=$root/repo
twin=fixtures/L20-dynamic-page/planted

prepare() {
  rm -rf "$repo" && mkdir -p "$repo"
  cp -R "$twin"/. "$repo"/
  cp "$twin/../stub.cjs" "$repo/spike-stub.cjs"
  printf 'node_modules\n.next\n' > "$repo/.gitignore"
  git -C "$repo" init -q -b spike
  git -C "$repo" add -A
  git -C "$repo" -c user.name=spike -c user.email=spike@invalid commit -q -m "L20 planted twin, for the E01 spike"
  local sha; sha=$(git -C "$repo" rev-parse HEAD)
  git -C "$repo" bundle create -q "$PWD/$root/repo.bundle" spike
  node -e '
    const [file, sha] = process.argv.slice(1);
    const stub = "http://127.0.0.1:4010";
    require("node:fs").writeFileSync(file, JSON.stringify({
      ref: "spike", sha,
      install: "npm ci --no-audit --no-fund",
      build: "(node spike-stub.cjs & echo $! > /tmp/stub.pid; npx next build; code=$?; kill $(cat /tmp/stub.pid); exit $code)",
      start: "node spike-stub.cjs & exec npx next start -H 127.0.0.1 -p 3000",
      port: 3000, ready: "/pricing",
      env: { API_URL: stub, CMS_URL: stub, RATES_URL: stub, MONITOR_URL: stub, AUTH_SECRET: "spike-not-a-secret", AUTH_GITHUB_ID: "spike", AUTH_GITHUB_SECRET: "spike-not-a-secret" },
      services: ["supabase"],
      egress: ["registry.npmjs.org", "public.ecr.aws", ".cloudfront.net", "registry-1.docker.io", "auth.docker.io", "production.cloudflare.docker.com"],
      load: { paths: ["/", "/pricing", "/about", "/dashboard", "/blog", "/search?q=a", "/status", "/changelog", "/team", "/api/rates"], rate: 100, serviceRate: 20, seconds: 60 },
    }, null, 2) + "\n");
  ' "$root/recipe.json" "$sha"
  echo "e01-spike: bundle of $sha at $root/repo.bundle"
}

if [[ ${1:-} == prepare ]]; then prepare; exit 0; fi
[[ -f $root/repo.bundle && -f $root/recipe.json ]] || prepare

sizes=("$@"); (( ${#sizes[@]} )) || sizes=(2x4 4x8)
for size in "${sizes[@]}"; do
  [[ $size =~ ^([0-9]+)x([0-9]+)$ ]] || { echo "e01-spike: a size is <cpus>x<GiB>, not $size" >&2; exit 64; }
  vmrun/host/launch.sh --bundle "$root/repo.bundle" --recipe "$root/recipe.json" --out "$root/$size" \
    --cpus "${BASH_REMATCH[1]}" --memory "${BASH_REMATCH[2]}"
done
