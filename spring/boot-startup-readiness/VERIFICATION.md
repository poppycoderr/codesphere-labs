# 验证记录：端口能连上，应用就绪了吗

> 轻量记录：按 [验证标准](../../docs/verification-standard.md) 的十个部分合并为七节。

## 一、待验证结论与实际结果

| 场景 | 结果 |
|---|---|
| 事件顺序 | StartedEvent → Runner 开始 → Runner 结束 → ReadyEvent |
| 端口 | Runner 开始之前就能连上 |
| Runner 期间 /price | 200 cold |
| Runner 期间就绪探针 | 503 OUT_OF_SERVICE，Runner 结束后 200 |
| 关闭时在途请求 | 200 done；新连接被拒绝 |
| Runner 失败 | 启动失败之前 /price 已返回过 200 |

## 二、环境

见 [`evidence/environment.txt`](evidence/environment.txt)。

## 三、执行步骤

见 `scripts/verify.sh` 与 `src/`。

## 四、证据

见 [`evidence/README.md`](evidence/README.md)。文件由 `make evidence` 生成，未手工修改。

## 五、误差、限制与不能推出的结论

- 应用与探测在同一个 JVM 里，时间先后由轮询间隔（50ms）决定精度。
- 就绪状态在 Kubernetes 上还要经过 kubelet 探测与 Service 端点更新，见 kubernetes/pod-readiness-rollout；本实验只看应用自身。
- 内嵌 Tomcat 在刷新阶段开始监听是 Boot 4.1 的行为，其他服务器或部署方式（WAR）不同。

## 六、复现与清理

```bash
make verify
make evidence
make clean
```

## 七、验证历史

| 日期 | 结果 | 文章是否需要更新 |
|---|---|---|
| 2026-11-02 | 首次建立，脚本断言全部通过 | 新文章，结论取自本次证据 |
