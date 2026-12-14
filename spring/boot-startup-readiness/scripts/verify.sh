#!/usr/bin/env bash
# 端口能连上，应用就绪了吗：启动事件与 Runner 的顺序、Runner 期间的请求与就绪探针、优雅停机的在途请求、Runner 失败（Spring Boot 4.1.2，内嵌 Tomcat 11）
# 用法：scripts/verify.sh [输出目录]，默认 target/run；make evidence 时输出到 evidence/
set -euo pipefail
cd "$(dirname "$0")/.."
source ../../shared/scripts/lib.sh

OUT="${1:-target/run}"
require_java 21
require mvn python3 
mkdir -p "$OUT"; find "$OUT" -mindepth 1 ! -name README.md -delete
rm -f target/facts.tsv

log "运行 JUnit 测试（mvn test）"
mvn -B -q -Dstyle.color=never test >"$OUT/maven-test.log" 2>&1 || { cat "$OUT/maven-test.log"; fail "测试失败"; }
python3 ../../shared/scripts/surefire-summary.py target/surefire-reports "$OUT/test-results.txt"
sort target/facts.tsv >"$OUT/facts.tsv"
mvn -B -q -Dstyle.color=never dependency:list -DincludeScope=runtime -DoutputFile="$PWD/$OUT/dependencies.txt" >/dev/null
sed -i.bak -E 's/ -- module .*//' "$OUT/dependencies.txt" && rm -f "$OUT/dependencies.txt.bak"
write_environment "$OUT/environment.txt" "maven: $(mvn -v | sed -n 1p | awk '{print $3}')"
cp target/timeline.txt "$OUT/timeline.txt"
normalize_paths <"$OUT/maven-test.log" | sed -E 's/^[0-9-]+T[0-9:.+-]+ +/<timestamp> /' >"$OUT/maven-test.log.tmp" && mv "$OUT/maven-test.log.tmp" "$OUT/maven-test.log"

f="$OUT/facts.tsv"
expect_line "$OUT/test-results.txt" "tests=2 failures=0" "2 个测试全部通过"
expect_line "$f" "事件顺序：ApplicationStartedEvent → runner 开始 → runner 结束 → ApplicationReadyEvent 为 true" "order"
expect_line "$f" "端口在 runner 开始之前就能连上=true；runner 运行期间 /price 返回 200 cold=true" "port"
expect_line "$f" "runner 运行期间就绪探针返回 503=true；就绪探针变成 200 的时刻在 runner 结束之后=true" "readiness"
expect_line "$f" "runner 结束后 /price 返回 200 cached" "price.after"
expect_line "$f" "关闭上下文时在途的 /slow 请求返回 200 done；关闭过程中新的请求得到 ERR ConnectException；关闭后端口还能连上=false" "shutdown"
expect_line "$f" "runner 运行 2 秒后抛异常：启动失败（缓存加载失败）；失败之前 /price 已经返回过 200=true；之后端口还能连上=false" "runner.fail"
expect_line "$OUT/dependencies.txt" "org.springframework.boot:spring-boot:jar:4.1.2:compile" "spring-boot 4.1.2"
expect_line "$OUT/dependencies.txt" "org.apache.tomcat.embed:tomcat-embed-core:jar:11.0.27:compile" "tomcat-embed-core 11.0.27"
log "全部通过，输出在 ${OUT}"
