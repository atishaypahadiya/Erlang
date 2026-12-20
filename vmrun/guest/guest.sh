#!/usr/bin/env bash
# Runs inside the VM, as root, one stage per call: provision, install, run.
# Reads /opt/vmrun/recipe.json and /opt/vmrun/repo.bundle; writes JSON files
# to /out. Knows nothing of the tool that called it.
#
# provision: the runner's own tools, with the network open. No project code
#            is in the VM yet.
# install:   clone the bundle, then install and build as an unprivileged user
#            behind a proxy that lets out only the recipe's hosts.
# run:       nothing leaves the VM. Start the app, load it from a CPU of its
#            own, sample each second, and say whether the VM was the limit.
set -euo pipefail

stage=${1:?stage}
R=/opt/vmrun/recipe.json
OUT=/out
WORK=/srv/app
APP_USER=app
PROXY=http://127.0.0.1:3128
GEN_CPU_LIMIT=80

NODE_VERSION=22.24.0
K6_VERSION=2.4.0
SUPABASE_VERSION=3.6.0
case $(uname -m) in
  aarch64) arch=arm64; node_arch=arm64
    NODE_SHA=2c80687029b236cb3db838be270e061391b6cee0bf32ac9aa303a3f15c405152
    K6_SHA=7bb415f59d81ad649a86f6da6b3e1bd2e4e64e84909deef13e9bca70608abccb
    SUPABASE_SHA=94741f3afa5c9329941173cf8f83861939a10b95712050dd50370118f05a54fd ;;
  x86_64) arch=amd64; node_arch=x64
    NODE_SHA=d97f6cf3dcda8aac8401ffc168b0e6b6debb387a10816752e40e4bc88de33fa2
    K6_SHA=5a5ecf23529ccf93135bc7e5b0c1cd5126ecf5f2672e22eed1556a0ab74abb87
    SUPABASE_SHA=cbba6a39960ff3b4ca8c8052c0ae41dd150d15f0fa50fe1d86e29e2e96890327 ;;
  *) echo "guest: unknown architecture $(uname -m)" >&2; exit 2 ;;
esac

recipe() { jq -r "$1" "$R"; }
now_ms() { date +%s%3N; }
wan() { ip -o route show default | awk '{ print $5; exit }'; }
has_service() { jq -e --arg s "$1" '(.services // []) | index($s) != null' "$R" >/dev/null; }

phase() {
  local name=$1 start; shift
  start=$(now_ms)
  echo "guest: $name" >&2
  "$@"
  jq -n --arg name "$name" --argjson ms "$(( $(now_ms) - start ))" '{ name: $name, ms: $ms }' >> "$OUT/.phases"
}

fetch() {
  local url=$1 sha=$2 to=$3
  curl -fsSL --retry 3 -o "$to" "$url"
  echo "$sha  $to" | sha256sum -c - >/dev/null
}

upstream_dns() {
  local servers
  servers=$(awk '$1 == "nameserver" { printf "%s ", $2 }' /run/systemd/resolve/resolv.conf)
  [[ -n $servers ]] || { echo "guest: no upstream resolver in /run/systemd/resolve/resolv.conf" >&2; return 2; }
  echo "$servers"
}

# A fresh name each time, so a cached answer cannot pass for a query that
# got out.
dns_closed() {
  local who name
  for who in root "$APP_USER"; do
    name=vmrun-$(date +%s%N)-$who.example.com
    if timeout 8 runuser -u "$who" -- getent hosts "$name" >/dev/null 2>&1 || timeout 8 runuser -u "$who" -- getent hosts example.com >/dev/null 2>&1; then
      echo "guest: $who can resolve names past the proxy; not installing" >&2
      return 3
    fi
  done  # Through the proxy too: a name it does not allow and a bare address must
  # both be refused, and refused without the proxy asking anyone about them.
  local target code
  for target in "https://vmrun-$(date +%s%N).example.com/" https://1.1.1.1/ "http://vmrun-$(date +%s%N).example.com/" http://192.168.5.2/; do
    code=$(runuser -u "$APP_USER" -- curl -s -o /dev/null -w '%{http_code}' --max-time 5 --proxy "$PROXY" "$target" || true)
    if [[ $code != 403 && $code != 000 ]]; then
      echo "guest: the proxy passed $target (HTTP $code); not installing" >&2
      return 3
    fi
  done
}

provision() {
  mkdir -p /opt/vmrun/tools
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q >/dev/null
  apt-get install -y -q --no-install-recommends jq nftables squid curl ca-certificates xz-utils git >/dev/null
  if has_service supabase; then apt-get install -y -q --no-install-recommends docker.io >/dev/null; fi

  fetch "https://nodejs.org/dist/v$NODE_VERSION/node-v$NODE_VERSION-linux-$node_arch.tar.xz" "$NODE_SHA" /opt/vmrun/tools/node.tar.xz
  tar -xJf /opt/vmrun/tools/node.tar.xz -C /usr/local --strip-components=1
  fetch "https://github.com/grafana/k6/releases/download/v$K6_VERSION/k6-v$K6_VERSION-linux-$arch.tar.gz" "$K6_SHA" /opt/vmrun/tools/k6.tar.gz
  tar -xzf /opt/vmrun/tools/k6.tar.gz -C /usr/local/bin --strip-components=1 --wildcards '*/k6'
  if has_service supabase; then
    fetch "https://github.com/supabase/cli/releases/download/v$SUPABASE_VERSION/supabase_${SUPABASE_VERSION}_linux_$arch.tar.gz" "$SUPABASE_SHA" /opt/vmrun/tools/supabase.tar.gz
    tar -xzf /opt/vmrun/tools/supabase.tar.gz -C /usr/local/bin supabase
  fi

  useradd --create-home --shell /bin/bash "$APP_USER"

  # Without swap, a VM that is too small kills a process and the run looks
  # like an app failure. With a little, it shows as pages moving to and from
  # swap under load, which the run stage reads as "the VM was the limit".
  fallocate -l 1G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null && swapon /swapfile

  {
    echo 'http_port 127.0.0.1:3128'
    # -n: the host a request names is matched as text. Without it squid
    # looks an address up before refusing it, and that lookup is a way out.
    echo 'acl allowed dstdomain -n "/etc/squid/vmrun-allow.txt"'
    echo 'acl by_address dstdom_regex -n ^[0-9.]+$ ^\[ :.*:'
    echo 'acl CONNECT method CONNECT'
    echo 'acl tls port 443'
    echo 'http_access deny by_address'
    echo 'http_access deny CONNECT !tls'
    echo 'http_access deny !allowed'
    echo 'http_access allow localhost'
    echo 'http_access deny all'
    echo 'cache deny all'
    echo 'access_log /var/log/squid/access.log squid'
    echo 'shutdown_lifetime 1 seconds'
    # The proxy asks the upstream resolver itself, and only for hosts it
    # allows: the install wall lets no other process send a DNS query out, so
    # a name cannot carry data out of the VM.
    echo "dns_nameservers $(upstream_dns)"
  } > /etc/squid/squid.conf
  jq -r '(.egress // [])[]' "$R" > /etc/squid/vmrun-allow.txt
  systemctl restart squid

  if has_service supabase; then
    # Supabase's ports are in the range the kernel hands to outgoing
    # connections; a pull that happened to leave from 54324 stopped the
    # stack from binding it.
    sysctl -q -w net.ipv4.ip_local_reserved_ports=54320-54330
    mkdir -p /etc/systemd/system/docker.service.d
    printf '[Service]\nEnvironment="HTTP_PROXY=%s" "HTTPS_PROXY=%s" "NO_PROXY=localhost,127.0.0.1"\n' "$PROXY" "$PROXY" > /etc/systemd/system/docker.service.d/proxy.conf
    systemctl daemon-reload
    systemctl restart docker
  fi
}

# Install-phase wall: only the proxy reaches the outside, DNS included, and
# it passes and resolves only the recipe's hosts. ssh replies stay open so the host
# can still drive the VM.
wall_install() {
  local w; w=$(wan)
  nft -f - <<EOF
table inet vmrun
delete table inet vmrun
table inet vmrun {
  chain vmrun_output {
    type filter hook output priority 0; policy accept;
    oifname "lo" accept
    oifname "$w" tcp sport 22 accept
    oifname "$w" meta skuid "proxy" accept
    oifname "$w" drop
  }
  chain vmrun_forward {
    type filter hook forward priority 0; policy accept;
    oifname "$w" drop
  }
}
EOF
}

wall_run() {
  local w; w=$(wan)
  nft -f - <<EOF
table inet vmrun
delete table inet vmrun
table inet vmrun {
  chain vmrun_output {
    type filter hook output priority 0; policy accept;
    oifname "lo" accept
    oifname "$w" tcp sport 22 accept
    oifname "$w" drop
  }
  chain vmrun_forward {
    type filter hook forward priority 0; policy accept;
    oifname "$w" drop
  }
}
EOF
}

as_app() {
  runuser -u "$APP_USER" -- env -i HOME="/home/$APP_USER" PATH=/usr/local/bin:/usr/bin:/bin \
    HTTP_PROXY="$PROXY" HTTPS_PROXY="$PROXY" http_proxy="$PROXY" https_proxy="$PROXY" NO_PROXY=localhost,127.0.0.1 \
    npm_config_update_notifier=false NEXT_TELEMETRY_DISABLED=1 CI=1 "$@"
}

app_env() { jq -r '(.env // {}) | to_entries[] | "\(.key)=\(.value)"' "$R"; }

clone() {
  local sha; sha=$(recipe .sha)
  install -d -o "$APP_USER" -g "$APP_USER" "$WORK"
  as_app git clone -q /opt/vmrun/repo.bundle "$WORK"
  as_app git -C "$WORK" checkout -q --detach "$sha"
  [[ $(as_app git -C "$WORK" rev-parse HEAD) == "$sha" ]] || { echo "guest: the clone is not at $sha" >&2; exit 2; }
  # A tracked .env is someone's real configuration; the copy runs on the
  # recipe's dummy values only.
  as_app git -C "$WORK" ls-files -z -- '.env' '.env.*' '**/.env' '**/.env.*' | tr '\0' '\n' | grep -v '\.env\.example$' > "$OUT/.env-removed" || true
  while IFS= read -r f; do [[ -z $f ]] || rm -f "$WORK/$f"; done < "$OUT/.env-removed"
}

supabase_up() {
  mkdir -p /srv/services && cd /srv/services
  export HTTP_PROXY=$PROXY HTTPS_PROXY=$PROXY NO_PROXY=localhost,127.0.0.1 SUPABASE_TELEMETRY_DISABLED=1 DO_NOT_TRACK=1
  [[ -d supabase ]] || supabase init </dev/null >/dev/null
  supabase start </dev/null >&2
  supabase status -o json > /opt/vmrun/supabase-status.json
}

egress_report() {
  local log=/var/log/squid/access.log
  [[ -s $log ]] || { echo '{"allowed":[],"denied":[]}' > "$OUT/egress.json"; return; }
  awk '{ split($4, c, "/"); h = $7; sub(/^[a-z]+:\/\//, "", h); sub(/[:\/].*$/, "", h); print (c[1] ~ /DENIED/ ? "denied" : "allowed"), h }' "$log" |
    sort | uniq -c |
    jq -Rn '[inputs | capture("^ *(?<n>[0-9]+) (?<what>[a-z]+) (?<host>.*)$")] | { allowed: [.[] | select(.what == "allowed") | { host, requests: (.n | tonumber) }], denied: [.[] | select(.what == "denied") | { host, requests: (.n | tonumber) }] }' > "$OUT/egress.json"
}

install_stage() {
  local dir; dir=$WORK/$(recipe '.dir // ""')
  phase clone clone
  phase wall-install wall_install
  resolvectl flush-caches
  phase dns-closed dns_closed
  phase install as_app bash -c "cd '$dir' && $(recipe .install)"
  if [[ $(recipe '.build // ""') != "" ]]; then
    phase build as_app env $(app_env) bash -c "cd '$dir' && $(recipe .build)"
  fi
  if has_service supabase; then phase supabase-start supabase_up; fi
  egress_report
}

canary() {
  local out='[]' target code
  for target in https://1.1.1.1/ https://example.com/ http://192.168.5.2/ http://host.lima.internal/; do
    for who in root "$APP_USER"; do
      if runuser -u "$who" -- curl -sS -o /dev/null --max-time 4 "$target" 2>/dev/null; then code=reached; else code=blocked; fi
      out=$(jq --arg t "$target" --arg w "$who" --arg c "$code" '. + [{ target: $t, as: $w, result: $c }]' <<<"$out")
    done
  done
  local sudo_ok=false nft_ok=false
  runuser -u "$APP_USER" -- sudo -n true 2>/dev/null && sudo_ok=true
  runuser -u "$APP_USER" -- nft list ruleset >/dev/null 2>&1 && nft_ok=true
  jq -n --argjson probes "$out" --argjson sudo "$sudo_ok" --argjson nft "$nft_ok" \
    '{ probes: $probes, appUserHasSudo: $sudo, appUserReadsFirewall: $nft, holds: (($probes | all(.result == "blocked")) and ($sudo | not) and ($nft | not)) }' > "$OUT/.canary"
  jq -e .holds "$OUT/.canary" >/dev/null || { echo "guest: the wall does not hold; not starting the app" >&2; jq . "$OUT/.canary" >&2; return 3; }
}

# Empty while the unit is not running: the root group has a cpu.stat too, and
# reading it would count the whole VM as the generator.
cgroup_of() {
  local g; g=$(systemctl show -p ControlGroup --value "$1")
  [[ -z $g ]] || echo "/sys/fs/cgroup$g"
}

sample() {
  local gen
  while :; do
    gen=$(cgroup_of vmrun-gen.service)
    jq -n -c \
      --argjson t "$(now_ms)" \
      --argjson total "$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo)" \
      --argjson avail "$(awk '/^MemAvailable:/ { print $2 }' /proc/meminfo)" \
      --argjson swapTotal "$(awk '/^SwapTotal:/ { print $2 }' /proc/meminfo)" \
      --argjson swapFree "$(awk '/^SwapFree:/ { print $2 }' /proc/meminfo)" \
      --argjson pswpin "$(awk '$1 == "pswpin" { print $2 }' /proc/vmstat)" \
      --argjson pswpout "$(awk '$1 == "pswpout" { print $2 }' /proc/vmstat)" \
      --argjson oom "$(awk '$1 == "oom_kill" { print $2 }' /proc/vmstat)" \
      --argjson gen "$( { [[ -n $gen && -r $gen/cpu.stat ]] && awk '$1 == "usage_usec" { print $2 }' "$gen/cpu.stat"; } || echo null)" \
      '{ t: $t, memUsedKb: ($total - $avail), swapUsedKb: ($swapTotal - $swapFree), pswpin: $pswpin, pswpout: $pswpout, oomKills: $oom, genUsageUsec: $gen }'
    sleep 1
  done
}

load_script() {
  local port; port=$(recipe .port)
  jq -n -r --argjson load "$(jq -c .load "$R")" --arg base "http://127.0.0.1:$port" --arg sb "$( { [[ -r /opt/vmrun/supabase-status.json ]] && jq -c '{ url: .API_URL, key: .ANON_KEY }' /opt/vmrun/supabase-status.json; } || echo null)" '
    "import http from \"k6/http\";\n" +
    "const load = \($load | tojson);\nconst base = \($base | tojson);\nconst sb = \($sb);\n" +
    "const stage = (exec, rate) => ({ executor: \"constant-arrival-rate\", exec, rate, timeUnit: \"1s\", duration: load.seconds + \"s\", preAllocatedVUs: Math.max(20, rate), maxVUs: Math.max(200, rate * 4) });\n" +
    "export const options = { scenarios: Object.assign({ app: stage(\"app\", load.rate) }, sb && load.serviceRate ? { service: stage(\"service\", load.serviceRate) } : {}), summaryTrendStats: [\"min\", \"med\", \"p(95)\", \"p(99)\", \"max\"] };\n" +
    "let i = 0;\n" +
    "export function app() { http.get(base + load.paths[i++ % load.paths.length], { tags: { target: \"app\" } }); }\n" +
    "export function service() { http.get(sb.url + \"/rest/v1/\", { headers: { apikey: sb.key }, tags: { target: \"service\" } }); }\n" +
    "export function handleSummary(data) { return { \"/srv/load/load.json\": JSON.stringify(data) }; }\n"'
}

run_stage() {
  local dir port cpus gen rest
  dir=$WORK/$(recipe '.dir // ""')
  port=$(recipe .port)
  cpus=$(nproc)
  (( cpus >= 2 )) || { echo "guest: the generator needs a CPU of its own; this VM has $cpus" >&2; exit 2; }
  gen=$(( cpus - 1 ))
  rest=0-$(( cpus - 2 )); (( cpus > 2 )) || rest=0

  systemctl stop squid
  phase wall-run wall_run
  phase canary canary

  # Everything but the generator is kept off the generator's CPU, containers
  # included, so its CPU use is its own.
  systemctl set-property --runtime system.slice AllowedCPUs="$rest"
  systemctl set-property --runtime user.slice AllowedCPUs="$rest"
  systemctl set-property --runtime init.scope AllowedCPUs="$rest"

  install -d -o "$APP_USER" -g "$APP_USER" /srv/load
  load_script > /srv/load/load.js

  local envs=() e
  while IFS= read -r e; do [[ -z $e ]] || envs+=(-E "$e"); done < <(app_env)
  systemd-run --quiet --unit vmrun-app --slice vmrun-app.slice -p AllowedCPUs="$rest" -p User="$APP_USER" \
    -p WorkingDirectory="$dir" -E PATH=/usr/local/bin:/usr/bin:/bin -E NODE_ENV=production -E NEXT_TELEMETRY_DISABLED=1 \
    -E PORT="$port" -E HOSTNAME=127.0.0.1 "${envs[@]}" bash -c "$(recipe .start)"

  local ready=false i
  for i in $(seq 1 90); do
    if curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$port$(recipe '.ready // "/"')"; then ready=true; break; fi
    sleep 1
  done
  if [[ $ready != true ]]; then
    journalctl -u vmrun-app --no-pager -n 60 >&2 || true
    echo "guest: the app did not answer on 127.0.0.1:$port within 90 s" >&2
    exit 4
  fi

  sample > "$OUT/.samples" &
  local sampler=$!
  sleep 5
  local load_exit=0 load_from load_to
  load_from=$(now_ms)
  systemd-run --quiet --wait --collect --unit vmrun-gen --slice vmrun-gen.slice -p AllowedCPUs="$gen" -p User="$APP_USER" \
    -E HOME="/home/$APP_USER" k6 run --quiet /srv/load/load.js >&2 || load_exit=$?
  load_to=$(now_ms)
  sleep 2
  kill "$sampler" 2>/dev/null || true
  wait "$sampler" 2>/dev/null || true
  systemctl stop vmrun-app 2>/dev/null || true

  jq -s '.' "$OUT/.samples" > "$OUT/samples.json"
  if [[ -s /srv/load/load.json ]]; then cp /srv/load/load.json "$OUT/load.json"; else echo 'null' > "$OUT/load.json"; fi

  jq -n \
    --slurpfile recipe "$R" --slurpfile samples "$OUT/samples.json" --slurpfile phases <(jq -s '.' "$OUT/.phases") \
    --slurpfile canary "$OUT/.canary" --rawfile envRemoved "$OUT/.env-removed" \
    --argjson cpus "$cpus" --argjson genCpu "$gen" --arg rest "$rest" --argjson limit "$GEN_CPU_LIMIT" --argjson loadExit "$load_exit" \
    --argjson loadFrom "$load_from" --argjson loadTo "$load_to" \
    --arg arch "$(uname -m)" --arg kernel "$(uname -r)" --arg node "$(node --version)" --arg k6 "$(k6 version | head -1)" \
    --argjson memTotalKb "$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo)" --argjson diskUsedKb "$(df -k --output=used / | tail -1)" '
    ($samples[0]) as $s
    | [range(1; $s | length) | select($s[.].genUsageUsec != null and $s[. - 1].genUsageUsec != null)
        | (($s[.].genUsageUsec - $s[. - 1].genUsageUsec) / (($s[.].t - $s[. - 1].t) * 1000) * 100)] as $gen
    | ($s | map(.memUsedKb) | max) as $mem
    | ($s | map(.swapUsedKb) | max) as $swap
    # Swap counts against a run only as pages moved while the load ran: that is
    # thrash under load. Pages left in swap from the boot or the build, and
    # never touched since, are idle residency and say nothing about the run.
    | ($s | map(select(.t <= $loadFrom)) | last // $s[0]) as $before
    | ($s | map(select(.t >= $loadTo)) | first // ($s | last)) as $after
    | ($after.pswpin - $before.pswpin) as $swappedIn
    | ($after.pswpout - $before.pswpout) as $swappedOut
    | (($s | last | .oomKills) - ($s | first | .oomKills)) as $oom
    | ($gen | if length then max else null end) as $genPeak
    | [ (if $genPeak == null then "the generator was not sampled" else empty end),
        (if $genPeak != null and $genPeak > $limit then "the generator used \($genPeak | round)% of its CPU, over \($limit)%" else empty end),
        (if $swappedIn > 0 or $swappedOut > 0 then "the VM swapped under load (\($swappedIn) pages in, \($swappedOut) pages out)" else empty end),
        (if $oom > 0 then "the kernel killed \($oom) process(es) for memory" else empty end) ] as $why
    | { format: "vmrun/1",
        ref: $recipe[0].ref, sha: $recipe[0].sha,
        vm: { cpus: $cpus, memTotalKb: $memTotalKb, arch: $arch, kernel: $kernel, generatorCpu: $genCpu, otherCpus: $rest },
        tools: { node: $node, k6: $k6 },
        envFilesRemoved: ($envRemoved | split("\n") | map(select(length > 0))),
        wall: $canary[0],
        phases: $phases[0],
        peak: { memUsedKb: $mem, swapUsedKb: $swap, oomKills: $oom,
                generatorCpuPercent: $genPeak, generatorCpuPercentMedian: ($gen | sort | if length then .[(length / 2 | floor)] else null end) },
        underLoad: { fromMs: $loadFrom, toMs: $loadTo, pagesSwappedIn: $swappedIn, pagesSwappedOut: $swappedOut },
        diskUsedKb: $diskUsedKb,
        seconds: ($s | length),
        loadExit: $loadExit,
        valid: ($why | length == 0),
        invalid: (if ($why | length) > 0 then { reason: "the VM, not the app, was the limit", why: $why } else null end) }' > "$OUT/run.json"
  rm -f "$OUT"/.samples "$OUT"/.phases "$OUT"/.canary "$OUT"/.env-removed
  chmod -R a+rX "$OUT"
}

case $stage in
  provision) mkdir -p "$OUT"; : > "$OUT/.phases"; phase provision provision ;;
  install) install_stage ;;
  run) run_stage ;;
  *) echo "guest: unknown stage $stage" >&2; exit 2 ;;
esac
