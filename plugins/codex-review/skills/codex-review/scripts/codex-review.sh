#!/usr/bin/env bash
# Codex CLI로 PR 하나를 읽기 전용으로 감사한다.
#
# 사용법: codex-review.sh <저장소 폴더> <PR 번호> <지시문 파일> <출력 폴더>
# 결과: <출력 폴더>/result.json(schema.json 형식), <출력 폴더>/log.txt(Codex 출력)
#
# 환경 변수
#   CODEX_REVIEW_EFFORT  추론 강도. 기본 xhigh.
#   CODEX_REVIEW_MODEL   모델. 없으면 ~/.codex/config.toml의 model, 그것도 없으면 Codex 기본값.
#
# 종료 코드
#   0 감사 완료  2 사용법 오류  3 codex 없음  4 codex 로그인 안 됨
#   5 git 준비 실패  6 codex 실행 실패  7 결과 파일이 없거나 형식이 틀림
#
# 사용자 설정(config.toml)은 읽지 않는다(--ignore-user-config). 감사 중에 MCP 서버·플러그인·훅이
# 돌지 않게 하려는 것이다. 로그인 정보는 그와 별개로 CODEX_HOME에서 읽힌다.
set -uo pipefail

fail() { echo "codex-review: $2" >&2; exit "$1"; }

[ $# -eq 4 ] || fail 2 "사용법: codex-review.sh <저장소 폴더> <PR 번호> <지시문 파일> <출력 폴더>"
repo="$1"; pr="$2"; brief="$3"; out="$4"
[[ "$pr" =~ ^[0-9]+$ ]] || fail 2 "PR 번호가 숫자가 아니다: $pr"
[ -f "$brief" ] || fail 2 "지시문 파일이 없다: $brief"
git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || fail 2 "git 저장소가 아니다: $repo"

command -v codex >/dev/null 2>&1 || fail 3 "codex가 설치되어 있지 않다. 'npm install -g @openai/codex'로 설치한다."
codex login status >/dev/null 2>&1 || fail 4 "codex에 로그인되어 있지 않다. 셸에서 'codex login'을 실행한다."

here="$(cd "$(dirname "$0")" && pwd)"
effort="${CODEX_REVIEW_EFFORT:-xhigh}"
model="${CODEX_REVIEW_MODEL:-}"
if [ -z "$model" ]; then
  cfg="${CODEX_HOME:-$HOME/.codex}/config.toml"
  if [ -f "$cfg" ]; then
    model="$(python3 -c 'import sys,tomllib; print(tomllib.load(open(sys.argv[1],"rb")).get("model",""))' "$cfg" 2>/dev/null || true)"
  fi
fi

mkdir -p "$out" || fail 5 "출력 폴더를 만들지 못했다: $out"
out="$(cd "$out" && pwd)"
tree="$out/tree"
rm -f "$out/result.json"

cleanup() { git -C "$repo" worktree remove --force "$tree" >/dev/null 2>&1 || true; }
trap cleanup EXIT

main_ref="$(git -C "$repo" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)"
main_branch="${main_ref#origin/}"
git -C "$repo" fetch -q origin "$main_branch" || fail 5 "origin/$main_branch를 받지 못했다."
git -C "$repo" fetch -q origin "pull/$pr/head" || fail 5 "PR #$pr를 받지 못했다."
sha="$(git -C "$repo" rev-parse FETCH_HEAD)"
cleanup
git -C "$repo" worktree add -q --detach "$tree" "$sha" || fail 5 "감사용 워크트리를 만들지 못했다: $tree"
# 머지된(squash 포함) PR도 감사할 수 있게 PR 끝과 main의 갈림점을 기준으로 삼는다.
base="$(git -C "$repo" merge-base "origin/$main_branch" "$sha")" || fail 5 "갈림점을 찾지 못했다."

args=(exec -C "$tree" -s read-only --ephemeral --ignore-user-config
      -c "model_reasoning_effort=\"$effort\""
      --output-schema "$here/schema.json" -o "$out/result.json")
[ -n "$model" ] && args+=(-m "$model")

{ cat "$here/base-prompt.md"; printf '\nDiff range: %s...HEAD\n\n' "$base"; cat "$brief"; } \
  | codex "${args[@]}" - >"$out/log.txt" 2>&1
code=$?
[ $code -eq 0 ] || fail 6 "codex가 종료 코드 $code로 끝났다. $out/log.txt를 본다."

python3 - "$out/result.json" <<'PY' || fail 7 "결과가 없거나 형식이 틀렸다. $out/log.txt를 본다."
import json, sys
d = json.load(open(sys.argv[1]))
assert d["verdict"] in ("merge", "fix-then-merge", "block")
assert isinstance(d["findings"], list)
PY

python3 - "$out/result.json" "$sha" "$base" "${model:-default}" "$effort" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
print(f"pr_head={sys.argv[2]} base={sys.argv[3]} model={sys.argv[4]} effort={sys.argv[5]}")
print(f"verdict={d['verdict']} findings={len(d['findings'])} result={sys.argv[1]}")
PY
