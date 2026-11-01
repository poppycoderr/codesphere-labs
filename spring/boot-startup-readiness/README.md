# 端口能连上，应用就绪了吗

对应文章：[boot-startup-readiness.md](https://github.com/poppycoderr/codesphere/blob/master/docs/spring/boot-startup-readiness.md)。

`src/main/java/lab/StartupApp.java` 是一个最小的 Web 应用：一个 ApplicationRunner 预热 2 秒，业务接口 `/price` 返回预热是否完成，监听器记录启动事件与可用性状态的时刻；开启 Actuator 的就绪探针。`StartupTest` 在后台线程启动应用，同时每 50ms 探测端口、`/price` 与 `/actuator/health/readiness`，把各自第一次出现的状态与事件合成一条时间线；再验证关闭时的在途请求，以及 Runner 失败时启动期间是否已经处理过请求。端口固定为 18080。

```bash
make verify     # 需要 JDK 21+ 与 Maven；约 1 分钟（需要本机 JDK 21+ 与 Maven，首次下载依赖更久）
make evidence   # 重新采集 evidence/
make clean
```
