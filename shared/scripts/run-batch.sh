#!/usr/bin/env bash
# 依次运行一批实验：每个实验 make verify，把运行输出收进 batch-out/，再 make clean。
# 一个实验失败不影响后面的实验；最后列出结果，有失败就以非零退出。用法：run-batch.sh <实验 id>...
# 失败的实验重跑一次：两次都失败才算失败；重跑通过的记为「不稳定」，发警告、写进摘要，第一次的输出留在 <实验>/first-failure。
# 共享机器的抖动会让计时类实验偶尔越线，但偶发的真缺陷看起来也一样，所以不稳定的实验要去看，不能当作通过了事
set -uo pipefail
cd "$(dirname "$0")/../.."
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
failed=(); skipped=(); unstable=()
# 单个实验的时间上限：卡住的实验按超时失败，不拖到整批作业的上限
limit="${LABS_EXPERIMENT_TIMEOUT:-60m}"
# Linux 上容器以 root 写下的文件，宿主用户既打不进制品也删不掉，先收回所有权
own() { if sudo -n true 2>/dev/null; then sudo chown -R "$(id -u):$(id -g)" "$1" .cache 2>/dev/null || true; fi; }
# collect <实验> <目标目录>：收走实验的运行输出
collect() { local d; for d in build/run target/run; do if [ -d "$1/$d" ]; then mkdir -p "$2"; cp -r "$1/$d" "$2/"; fi; done; }
forget_failed_downloads() { find .cache "$HOME/.m2/repository" \( -name '*.lastUpdated' -o -name 'resolver-status.properties' \) -delete 2>/dev/null || true; }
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
  own "$exp"; forget_failed_downloads
  skipfile=$(mktemp); export LABS_SKIP_FILE="$skipfile"
  runlog=$(mktemp)
  timeout -k 60 "$limit" make verify EXP="$exp" 2>&1 | tee "$runlog"; rc=${PIPESTATUS[0]}
  reran=""
  # 超时的不重跑：再等一个上限会拖垮整批
  if [ "$rc" -ne 0 ] && [ "$rc" -ne 124 ] && [ "$rc" -ne 137 ] && [ ! -s "$skipfile" ]; then
    own "$exp"
    if grep -qE 'status code: 429|error: 429|Too Many Requests' "$runlog"; then
      # Maven Central 对共享 CI 出口限流，与实验无关：等一分钟再跑，通过了不算不稳定
      reran=429; echo "::warning title=429 后重跑::$exp"; sleep "${LABS_RATE_LIMIT_WAIT:-60}"; forget_failed_downloads
    else
      reran=unstable; first="batch-out/$exp/first-failure"; collect "$exp" "$first"; mkdir -p "$first"; cp "$runlog" "$first/verify.log"
      echo "::notice title=失败后重跑::$exp"
    fi
    make clean EXP="$exp" >/dev/null 2>&1 || true
    timeout -k 60 "$limit" make verify EXP="$exp" 2>&1 | tee "$runlog"; rc=${PIPESTATUS[0]}
  fi
  rm -f "$runlog"
  if [ "$rc" -eq 0 ] && [ "$reran" = unstable ]; then result="**不稳定**：第一次失败，重跑通过"; unstable+=("$exp")
  elif [ "$rc" -eq 0 ]; then result="通过"
  elif [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then result="**超时**（${limit}）"; failed+=("$exp")
  elif [ -s "$skipfile" ]; then result="跳过：$(cat "$skipfile")"; skipped+=("$exp")
  else result="**失败**"; failed+=("$exp"); fi
  rm -f "$skipfile"; unset LABS_SKIP_FILE
  secs=$(( $(date +%s) - start ))
  own "$exp"; collect "$exp" "batch-out/$exp"
  make clean EXP="$exp" >/dev/null 2>&1 || true
  echo "::endgroup::"
  echo "| \`$exp\` | $result | ${secs}s |" >>"$summary"
  case "$result" in
    通过) ;;
    *不稳定*) echo "::warning title=不稳定的实验::${exp}：第一次失败，重跑通过。第一次的输出在制品的 ${exp}/first-failure" ;;
    跳过*) echo "::warning title=实验跳过::${exp}：${result#跳过：}" ;;
    *) echo "::error title=实验失败::$exp" ;;
  esac
done
if [ ${#unstable[@]} -gt 0 ]; then
  { echo; echo "**不稳定的实验**（第一次失败，重跑通过），第一次的失败原因："; echo
    for exp in "${unstable[@]}"; do
      echo "- \`$exp\`"
      sed $'s/\033\\[[0-9;]*m//g' "batch-out/$exp/first-failure/verify.log" | grep -E '失败：|断言失败|AssertionError|Error:|^[<>] ' | head -5 | cut -c1-300 | sed 's/^/  - /'
    done; } >>"$summary"
fi
echo "$(( $# - ${#failed[@]} - ${#skipped[@]} ))/$# 通过，其中 ${#unstable[@]} 个不稳定，${#skipped[@]} 个跳过"
[ ${#unstable[@]} -eq 0 ] || printf '不稳定：%s\n' "${unstable[@]}"
[ ${#failed[@]} -eq 0 ] || { printf '失败：%s\n' "${failed[@]}"; exit 1; }
