# 证据说明

全部由 `make evidence`（即 `scripts/verify.sh evidence`）生成。

| 文件 | 内容 |
|---|---|
| `facts.tsv` | 每个场景的结论行 |
| `timeline.txt` | 一次启动的时间线（毫秒，随机器变化，不参与断言） |
| `test-results.txt` | 测试汇总 |
| `dependencies.txt` | 运行时依赖版本 |
| `maven-test.log` | 测试日志（含 Runner 失败的预期异常） |
| `environment.txt` | 运行环境 |
