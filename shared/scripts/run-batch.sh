#!/usr/bin/env bash
# 依次运行一批实验：每个实验 make verify，把运行输出收进 batch-out/，再 make clean。
# 一个实验失败不影响后面的实验；最后列出结果，有失败就以非零退出。用法：run-batch.sh <实验 id>...
set -uo pipefail
cd "$(dirname "$0")/../.."
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
failed=(); skipped=()
# 单个实验的时间上限：卡住的实验按超时失败，不拖到整批作业的上限
limit="${LABS_EXPERIMENT_TIMEOUT:-60m}"
echo "| 实验 | 结果 | 耗时 |" >>"$summary"
echo "|---|---|---|" >>"$summary"
for exp in "$@"; do
  echo "::group::$exp"
  start=$(date +%s)
  # 先拉好实验用到的固定 digest 镜像：不少脚本用 2>&1 收集 docker run 的输出，首次拉取的进度会混进结果文件。
  # 本机通常已有缓存，所以只在 CI 上出现
  { grep -rhoE '[a-z0-9][a-z0-9._/-]*(:[A-Za-z0-9._-]+)?@sha256:[0-9a-f]{64}' "$exp" --exclude-dir=build --exclude-dir=target 2>/dev/null
    # 通过共用函数用到的 JDK 镜像
    grep -rqE 'JDK_IMAGE|java_in_network' "$exp/scripts" 2>/dev/null && sed -n 's/^JDK_IMAGE="\(.*\)"$/\1/p' shared/scripts/lib.sh
  } | sort -u | while read -r img; do docker pull -q "$img" >/dev/null 2>&1 || true; done
  # Maven 下载失败（例如 Central 返回 429）会留下 *.lastUpdated 与 resolver-status.properties 记录，之后不再重试；.cache 与 setup-java 缓存的 ~/.m2 都跨运行保留，先清掉这些标记
  if sudo -n true 2>/dev/null && [ -d .cache ]; then sudo chown -R "$(id -u):$(id -g)" .cache 2>/dev/null || true; fi
  find .cache "$HOME/.m2/repository" \( -name '*.lastUpdated' -o -name 'resolver-status.properties' \) -delete 2>/dev/null || true
  skipfile=$(mktemp); export LABS_SKIP_FILE="$skipfile"
  runlog=$(mktemp)
  timeout -k 60 "$limit" make verify EXP="$exp" 2>&1 | tee "$runlog"; rc=${PIPESTATUS[0]}
  # Maven Central 对共享 CI 出口限流（429）时，失败与实验无关：等一分钟、清掉失败标记后只重跑一次
  if [ "$rc" -ne 0 ] && [ ! -s "$skipfile" ] && grep -qE 'status code: 429|error: 429|Too Many Requests' "$runlog"; then
    echo "::warning title=429 后重跑::$exp"
    if sudo -n true 2>/dev/null; then sudo chown -R "$(id -u):$(id -g)" "$exp" .cache 2>/dev/null || true; fi
    make clean EXP="$exp" >/dev/null 2>&1 || true
    sleep 60; find .cache "$HOME/.m2/repository" \( -name '*.lastUpdated' -o -name 'resolver-status.properties' \) -delete 2>/dev/null || true
    timeout -k 60 "$limit" make verify EXP="$exp" 2>&1 | tee "$runlog"; rc=${PIPESTATUS[0]}
  fi
  rm -f "$runlog"
  if [ "$rc" -eq 0 ]; then result="通过"
  elif [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then result="**超时**（${limit}）"; failed+=("$exp")
  elif [ -s "$skipfile" ]; then result="跳过：$(cat "$skipfile")"; skipped+=("$exp")
  else result="**失败**"; failed+=("$exp"); fi
  rm -f "$skipfile"; unset LABS_SKIP_FILE
  secs=$(( $(date +%s) - start ))
  # Linux 上容器以 root 写下的文件，宿主用户既打不进制品也删不掉，先收回所有权
  if sudo -n true 2>/dev/null; then sudo chown -R "$(id -u):$(id -g)" "$exp" .cache 2>/dev/null || true; fi
  for d in build/run target/run; do
    [ -d "$exp/$d" ] && mkdir -p "batch-out/$exp" && cp -r "$exp/$d" "batch-out/$exp/"
  done
  make clean EXP="$exp" >/dev/null 2>&1 || true
  echo "::endgroup::"
  echo "| \`$exp\` | $result | ${secs}s |" >>"$summary"
  case "$result" in
    通过) ;;
    跳过*) echo "::warning title=实验跳过::${exp}：${result#跳过：}" ;;
    *) echo "::error title=实验失败::$exp" ;;
  esac
done
echo "$(( $# - ${#failed[@]} - ${#skipped[@]} ))/$# 通过，${#skipped[@]} 个跳过"
[ ${#failed[@]} -eq 0 ] || { printf '失败：%s\n' "${failed[@]}"; exit 1; }
