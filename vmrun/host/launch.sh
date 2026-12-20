#!/usr/bin/env bash
# One run: a git bundle and a recipe in, a directory of JSON out, in a fresh
# Lima VM that is deleted afterwards. Takes no URL: the only target is the
# process the guest starts on its own loopback.
#
# Usage: launch.sh --bundle <file> --recipe <file> --out <dir> [--cpus <n>] [--memory <GiB>] [--keep]
#
# 4 CPUs and 8 GiB unless told otherwise. At 2 CPUs the app and its services
# share the one CPU the generator does not hold, and the spike's p99 was 3.7
# times worse for it; memory peaked near 2.5 GB at both sizes. 4 CPUs is also
# what GitHub's public runners have. That load was too light to reach the 80%
# generator rule, so a heavier target may need more.
#
# Exit codes: 0 the run finished (run.json says whether it is valid); 75 the
# machine was not free; 2 bad usage; anything else is a stage that failed.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
bundle='' recipe='' out='' cpus=4 memory=8 keep=false
while (( $# )); do
  case $1 in
    --bundle) bundle=$2; shift 2 ;;
    --recipe) recipe=$2; shift 2 ;;
    --out) out=$2; shift 2 ;;
    --cpus) cpus=$2; shift 2 ;;
    --memory) memory=$2; shift 2 ;;
    --keep) keep=true; shift ;;
    *) echo "launch: unknown argument $1" >&2; exit 2 ;;
  esac
done
[[ -f $bundle && -f $recipe && -n $out && $cpus =~ ^[0-9]+$ && $memory =~ ^[0-9]+$ ]] || { sed -n '2,15p' "$0" >&2; exit 2; }
git bundle verify -q "$bundle" 2>/dev/null || { echo "launch: $bundle is not a git bundle" >&2; exit 2; }

mkdir -p "$out"
out=$(cd "$out" && pwd)
name=vmrun-$(date -u +%Y%m%dt%H%M%Sz)
log=$out/launch.log
MAX_JSON_BYTES=$(( 5 * 1024 * 1024 ))

say() { echo "launch: $*" | tee -a "$log" >&2; }
guest() { limactl shell --workdir / "$name" sudo "$@"; }

"$here/shared-machine.sh" "$name"

cleanup() {
  local code=$?
  if [[ $keep == true ]]; then
    say "kept $name (limactl delete -f $name when done)"
  elif limactl list -q 2>/dev/null | grep -qx "$name"; then
    limactl delete -f "$name" >>"$log" 2>&1 || say "could not delete $name"
  fi
  exit "$code"
}
trap cleanup EXIT

sed -e "s/^cpus: CPUS$/cpus: $cpus/" -e "s/MEMORYGiB/${memory}GiB/" "$here/lima.yaml" > "$out/lima.yaml"
started=$(date +%s)
say "creating $name ($cpus CPUs, $memory GiB)"
limactl start --tty=false --name "$name" "$out/lima.yaml" >>"$log" 2>&1
boot_s=$(( $(date +%s) - started ))

mounts=$(limactl shell --workdir / "$name" findmnt -rn -t virtiofs,9p,fuse.sshfs -o TARGET || true)
[[ -z $mounts ]] || { say "the VM has host mounts: $mounts"; exit 3; }

limactl shell --workdir / "$name" sudo install -d -m 0755 /opt/vmrun
limactl shell --workdir / "$name" sudo install -d -m 0777 /opt/vmrun/in
limactl copy "$here/../guest/guest.sh" "$name:/opt/vmrun/in/guest.sh" >>"$log" 2>&1
limactl copy "$recipe" "$name:/opt/vmrun/in/recipe.json" >>"$log" 2>&1
guest install -m 0755 /opt/vmrun/in/guest.sh /opt/vmrun/guest.sh
guest install -m 0644 /opt/vmrun/in/recipe.json /opt/vmrun/recipe.json

say "provision"
guest /opt/vmrun/guest.sh provision >>"$log" 2>&1

limactl copy "$bundle" "$name:/opt/vmrun/in/repo.bundle" >>"$log" 2>&1
guest install -m 0644 /opt/vmrun/in/repo.bundle /opt/vmrun/repo.bundle
guest rm -rf /opt/vmrun/in

say "install"
guest /opt/vmrun/guest.sh install >>"$log" 2>&1

# The machine may have become busy while the VM was installing; the load is
# what must not run alongside.
VMRUN_OWN=$name VMRUN_MIN_FREE_GIB=0 "$here/shared-machine.sh" "$name load" || { say "the machine was not free for the load"; exit 75; }

say "run"
guest /opt/vmrun/guest.sh run >>"$log" 2>&1

# What comes back is data from a machine that ran someone's code: fixed
# names, a size cap, and it must parse. Nothing from it is executed.
for f in run.json samples.json load.json egress.json; do
  size=$(guest stat -c %s "/out/$f" 2>/dev/null || echo missing)
  [[ $size =~ ^[0-9]+$ ]] || { say "the guest wrote no $f"; exit 5; }
  (( size <= MAX_JSON_BYTES )) || { say "$f is $size bytes, over the cap"; exit 5; }
  limactl copy "$name:/out/$f" "$out/$f.part" >>"$log" 2>&1
  node -e 'JSON.parse(require("node:fs").readFileSync(process.argv[1], "utf8"))' "$out/$f.part" || { rm -f "$out/$f.part"; say "$f does not parse"; exit 5; }
  mv "$out/$f.part" "$out/$f"
done

disk_kb=$(du -sk "${LIMA_HOME:-$HOME/.lima}/$name" | cut -f1)
node -e '
const fs = require("node:fs");
const [file, launcher, name, boot, total, cpus, memory, digest, diskKb] = process.argv.slice(1);
fs.writeFileSync(file, JSON.stringify({ format: "vmrun-host/1", launcher, instance: name, cpus: Number(cpus), memoryGiB: Number(memory), image: digest, bootSeconds: Number(boot), totalSeconds: Number(total), instanceDiskKb: Number(diskKb), mounts: [] }, null, 2) + "\n");
' "$out/host.json" "lima $(limactl --version | awk '{ print $3 }')" "$name" "$boot_s" "$(( $(date +%s) - started ))" "$cpus" "$memory" \
  "$(awk -v a="$(uname -m | sed 's/arm64/aarch64/')" '$1 == "arch:" { arch = $2 } $1 == "digest:" && arch == a { gsub(/"/, "", $2); print $2 }' "$here/lima.yaml" | head -1)" "$disk_kb"
say "done: $out"
