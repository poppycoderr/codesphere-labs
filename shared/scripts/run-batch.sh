#!/usr/bin/env bash
# 依次运行一批实验：每个实验 make verify，把运行输出收进 batch-out/，再 make clean。
# 一个实验失败不影响后面的实验；最后列出结果，有失败就以非零退出。用法：run-batch.sh <实验 id>...
set -uo pipefail
cd "$(dirname "$0")/../.."
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
failed=()
echo "| 实验 | 结果 | 耗时 |" >>"$summary"
echo "|---|---|---|" >>"$summary"
for exp in "$@"; do
  echo "::group::$exp"
  start=$(date +%s)
  if make verify EXP="$exp"; then result="通过"; else result="**失败**"; failed+=("$exp"); fi
  secs=$(( $(date +%s) - start ))
  # Linux 上容器以 root 写下的文件，宿主用户既打不进制品也删不掉，先收回所有权
  if sudo -n true 2>/dev/null; then sudo chown -R "$(id -u):$(id -g)" "$exp" .cache 2>/dev/null || true; fi
  for d in build/run target/run; do
    [ -d "$exp/$d" ] && mkdir -p "batch-out/$exp" && cp -r "$exp/$d" "batch-out/$exp/"
  done
  make clean EXP="$exp" >/dev/null 2>&1 || true
  echo "::endgroup::"
  echo "| \`$exp\` | $result | ${secs}s |" >>"$summary"
  [ "$result" = "通过" ] || echo "::error title=实验失败::$exp"
done
echo "$(( $# - ${#failed[@]} ))/$# 通过"
[ ${#failed[@]} -eq 0 ] || { printf '失败：%s\n' "${failed[@]}"; exit 1; }
