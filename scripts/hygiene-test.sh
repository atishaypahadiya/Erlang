#!/usr/bin/env bash
# Tests scripts/hygiene.sh's per-repository allowlist (.private-terms-allow) in
# every mode: staged, message, all and history, and its "private" lines in the
# modes that read paths, and its second match of each line with regex
# metacharacters removed. Each case builds a scratch git repository under
# dist/hygiene-test/ with a terms file of made-up terms, so no real term
# appears here:
#   subject zorblax         a bare name, which a repository may allow
#   made by zorbot          an authorship pattern, which none may
#   private secrets/        a path no commit may hold
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
HYG="$ROOT/scripts/hygiene.sh"
OUT="$ROOT/dist/hygiene-test"
rm -rf "$OUT"
mkdir -p "$OUT"

SUBJECT='zorblax'
AUTHORSHIP='made by zorbot'
failed=0
git_() { git -c core.hooksPath=/dev/null -c user.name=test -c user.email=test@example.invalid "$@"; }

# A repository with the terms file (untracked, as in a real clone), and, when
# $2 is given, a committed .private-terms-allow holding it.
repo() {
  local dir="$OUT/$1"
  mkdir -p "$dir"
  git_ -C "$dir" init -q -b main
  printf '# made-up terms\nsubject %s\n%s\nprivate secrets/\n' "$SUBJECT" "$AUTHORSHIP" > "$dir/.erlang-private-terms"
  printf 'a test repository\n' > "$dir/README.md"
  git_ -C "$dir" add README.md
  if [[ -n ${2:-} ]]; then
    printf '# allowed here\n%s\n' "$2" > "$dir/.private-terms-allow"
    git_ -C "$dir" add .private-terms-allow
  fi
  git_ -C "$dir" commit -q -m 'start'
  echo "$dir"
}

# Runs hygiene in $dir with the remaining arguments; sets $code and $err.
run() {
  local dir=$1; shift
  set +e
  err=$(cd "$dir" && bash "$HYG" "$@" 2>&1 >/dev/null)
  code=$?
  set -e
}

# expect <label> <pass|fail> [text the output must hold]
expect() {
  local label=$1 want=$2 needle=${3:-}
  local ok=1
  if [[ $want == pass ]]; then [[ $code -eq 0 ]] || ok=0; else [[ $code -ne 0 ]] || ok=0; fi
  if [[ -n $needle && $err != *"$needle"* ]]; then ok=0; fi
  if [[ $ok -eq 1 ]]; then
    echo "PASS  $label  (exit $code)"
  else
    echo "FAIL  $label  (exit $code; output: ${err//$'\n'/ | })"
    failed=1
  fi
}

# One case in all four modes: the text appears in a staged file, in a commit
# message, and then, committed, in the tree and history.
# case <name> <allow entry or ""> <text> <pass|fail> [needle]
case_() {
  local name=$1 allow=$2 text=$3 want=$4 needle=${5:-}
  local dir
  dir=$(repo "$name" "$allow")
  printf '%s\n' "$text" > "$dir/notes.txt"
  git_ -C "$dir" add notes.txt
  run "$dir" staged; expect "$name: staged" "$want" "$needle"
  printf '%s\n' "$text" > "$dir/.git/TEST_MSG"
  run "$dir" message "$dir/.git/TEST_MSG"; expect "$name: message" "$want" "$needle"
  git_ -C "$dir" commit -q -F "$dir/.git/TEST_MSG"
  run "$dir" all; expect "$name: all" "$want" "$needle"
  run "$dir" history main; expect "$name: history" "$want" "$needle"
}

echo 'No .private-terms-allow: as before the allowlist'
case_ none-subject '' "notes on $SUBJECT" fail 'matches a private term'
case_ none-authorship '' "this was $AUTHORSHIP" fail 'matches a private term'
case_ none-clean '' 'nothing to see' pass

echo
echo 'A subject term allowed'
case_ allow-subject "$SUBJECT" "notes on $SUBJECT" pass
case_ allow-subject-authorship-text "$SUBJECT" "this was $AUTHORSHIP" fail 'matches a private term'

echo
echo 'An authorship pattern listed: never allowed, and the run fails'
case_ allow-authorship "$AUTHORSHIP" "this was $AUTHORSHIP" fail 'authorship patterns are never allowed'
case_ allow-authorship-clean "$AUTHORSHIP" 'nothing to see' fail 'authorship patterns are never allowed'

echo
echo 'An entry that matches no term: reported and ignored'
case_ allow-unknown 'quuxle' 'nothing to see' pass 'matches no subject term'
case_ allow-unknown-subject 'quuxle' "notes on $SUBJECT" fail 'matches a private term'

# The allow file is committable: it is not a private path.
dir=$(repo committable "$SUBJECT")
run "$dir" all; expect 'the committed .private-terms-allow is not refused as a private path' pass

# private_case <name> <path to add> <pass|fail>
private_case() {
  local name=$1 path=$2 want=$3 needle=''
  [[ $want == pass ]] || needle='is private and must not be committed'
  local dir
  dir=$(repo "$name")
  mkdir -p "$dir/$(dirname "$path")"
  printf 'x\n' > "$dir/$path"
  git_ -C "$dir" add "$path"
  run "$dir" staged; expect "$name: staged" "$want" "$needle"
  git_ -C "$dir" commit -q -m 'adds a file'
  run "$dir" all; expect "$name: all" "$want" "$needle"
  run "$dir" history main; expect "$name: history" "$want" "$needle"
}

echo
echo 'A private line: refused at any depth and in any letter case'
private_case private-root 'secrets/x' fail
private_case private-nested 'a/b/secrets/x' fail
private_case private-case 'SECRETS/x' fail
private_case private-absent 'notes/x' pass

echo
echo 'A term split by regex metacharacters: refused like the term'
split='with its regex metacharacters removed'
case_ split-bracket '' 'notes on zor[b]lax' fail "$split"
case_ split-bracket-first '' 'notes on [z]orblax' fail "$split"
case_ split-escape '' 'notes on zorbl\ax' fail "$split"
case_ split-group '' 'notes on zor(bl)ax' fail "$split"
case_ split-alternation '' 'notes on (z|Z)orblax' fail "$split"
case_ split-dot-star '' 'notes on z.o*r+b?lax' fail "$split"
case_ split-braces '' 'notes on zor{1}bl^a$x' fail "$split"
case_ split-upper '' 'notes on ZOR[B]LAX' fail "$split"
case_ split-authorship '' 'this was made by zor[b]ot' fail "$split"
case_ split-authorship-words '' 'this was m[a]de by z.orbot' fail "$split"
case_ split-allowed "$SUBJECT" 'notes on zor[b]lax' pass
case_ split-allowed-authorship "$SUBJECT" 'this was made by zor[b]ot' fail "$split"
case_ split-near-miss '' 'notes on zor[b]lox and items[i]' pass

echo
echo 'A baseline: history skips exactly the listed blobs'
dir=$(repo baseline)
printf 'notes on zor[b]lax\n' > "$dir/old.txt"
git_ -C "$dir" add old.txt
git_ -C "$dir" commit -q -m 'an old version'
old=$(git_ -C "$dir" rev-parse HEAD:old.txt)
printf 'nothing to see\n' > "$dir/old.txt"
git_ -C "$dir" commit -q -a -m 'the line goes'
base="$OUT/baseline-list"
run "$dir" history main; expect 'baseline: the old blob fails with no baseline' fail 'matches a private term'
printf '# kept in history\n%s  the old version\n' "$old" > "$base"
export HYGIENE_BASELINE="$base"
run "$dir" history main; expect 'baseline: full history passes with the old blob listed' pass '1 baseline blob(s) skipped'
printf 'notes on zor[b]lax\nand more\n' > "$dir/old.txt"
git_ -C "$dir" add old.txt
run "$dir" staged; expect 'baseline: the line back in a new version, staged' fail 'matches a private term'
git_ -C "$dir" commit -q -m 'the line comes back'
run "$dir" history main; expect 'baseline: a new commit bringing the line back fails history' fail 'matches a private term'
run "$dir" all; expect 'baseline: and fails all' fail 'matches a private term'
git_ -C "$dir" rm -q old.txt; git_ -C "$dir" commit -q -m 'gone again'
printf 'notes on zor[b]lax\n' > "$dir/old.txt"
git_ -C "$dir" add old.txt
run "$dir" staged; expect 'baseline: the listed blob itself, staged again, is refused' fail 'matches a private term'
unset HYGIENE_BASELINE

echo
if [[ $failed -eq 0 ]]; then echo 'every hygiene case holds'; else echo 'hygiene cases FAILED'; fi
exit "$failed"
