package lab;

import java.io.FileWriter;
import java.io.IOException;
import java.io.PrintWriter;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;

import org.junit.jupiter.api.MethodOrderer;
import org.junit.jupiter.api.Order;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestMethodOrder;
import org.springframework.boot.SpringApplication;
import org.springframework.context.ConfigurableApplicationContext;

/**
 * 在后台线程启动应用，同时每 50ms 探测一次端口、业务接口与就绪探针，按时间记录第一次看到的状态。
 */
@TestMethodOrder(MethodOrderer.OrderAnnotation.class)
class StartupTest {

    static final HttpClient HTTP = HttpClient.newBuilder().connectTimeout(Duration.ofMillis(200)).build();

    static void fact(String key, String text) throws IOException {
        try (PrintWriter w = new PrintWriter(new FileWriter("target/facts.tsv", true))) {
            w.println(key + "\t" + text);
        }
    }

    static String get(String path) {
        try {
            HttpResponse<String> r = HTTP.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:18080" + path)).timeout(Duration.ofSeconds(5)).build(),
                    HttpResponse.BodyHandlers.ofString());
            return r.statusCode() + " " + r.body().replaceAll("\\s", "");
        } catch (Exception e) {
            return "ERR " + e.getClass().getSimpleName();
        }
    }

    static boolean portOpen() {
        try (Socket s = new Socket()) {
            s.connect(new java.net.InetSocketAddress("127.0.0.1", 18080), 100);
            return true;
        } catch (IOException e) {
            return false;
        }
    }

    /** 记录每种观察第一次出现的时刻（相对启动的毫秒数）。 */
    static List<String> probe(AtomicBoolean stop) {
        List<String> seen = new ArrayList<>();
        String lastPrice = null;
        String lastReady = null;
        boolean port = false;
        while (!stop.get()) {
            long ms = (System.nanoTime() - StartupApp.t0) / 1_000_000;
            if (!port && portOpen()) {
                port = true;
                seen.add(ms + "\tport-open");
            }
            if (port) {
                String p = get("/price");
                if (!p.equals(lastPrice)) {
                    seen.add(ms + "\t/price " + p);
                    lastPrice = p;
                }
                String r = get("/actuator/health/readiness");
                long after = (System.nanoTime() - StartupApp.t0) / 1_000_000;   // 用响应返回之后的时刻，避免把晚到的 200 记早
                if (!r.equals(lastReady)) {
                    seen.add(after + "\treadiness " + r);
                    lastReady = r;
                }
            }
            try {
                Thread.sleep(50);
            } catch (InterruptedException e) {
                return seen;
            }
        }
        return seen;
    }

    static long at(List<String> lines, String prefix) {
        return lines.stream().filter(l -> l.split("\t")[1].startsWith(prefix)).mapToLong(l -> Long.parseLong(l.split("\t")[0])).findFirst().orElse(-1);
    }

    @Test
    @Order(1)
    void startupTimeline() throws Exception {
        StartupApp.TIMELINE.clear();
        StartupApp.WARM.set(false);
        StartupApp.failRunner = false;
        StartupApp.t0 = System.nanoTime();
        AtomicBoolean stop = new AtomicBoolean();
        CompletableFuture<List<String>> poller = CompletableFuture.supplyAsync(() -> probe(stop));
        ConfigurableApplicationContext ctx = SpringApplication.run(StartupApp.class);
        Thread.sleep(500);
        stop.set(true);
        List<String> seen = poller.get();
        List<String> all = new ArrayList<>(StartupApp.TIMELINE);
        all.addAll(seen);
        all.sort((a, b) -> Long.compare(Long.parseLong(a.split("\t")[0]), Long.parseLong(b.split("\t")[0])));
        try (PrintWriter w = new PrintWriter(new FileWriter("target/timeline.txt"))) {
            all.forEach(w::println);
        }
        long port = at(all, "port-open");
        long cold = at(all, "/price 200 cold");
        long runnerStart = at(all, "runner-start");
        long runnerEnd = at(all, "runner-end");
        long started = at(all, "ApplicationStartedEvent");
        long ready = at(all, "ApplicationReadyEvent");
        long probeUp = at(all, "readiness 200");
        long probeDown = at(all, "readiness 503");
        fact("order", "事件顺序：ApplicationStartedEvent → runner 开始 → runner 结束 → ApplicationReadyEvent 为 "
                + (started < runnerStart && runnerStart < runnerEnd && runnerEnd <= ready));
        fact("port", "端口在 runner 开始之前就能连上=" + (port >= 0 && port <= runnerStart + 100) + "；runner 运行期间 /price 返回 200 cold=" + (cold >= 0 && cold < runnerEnd));
        fact("readiness", "runner 运行期间就绪探针返回 503=" + (probeDown >= 0 && probeDown < runnerEnd) + "；就绪探针变成 200 的时刻在 runner 结束之后=" + (probeUp >= runnerEnd));
        fact("price.after", "runner 结束后 /price 返回 " + get("/price"));

        // 优雅停机：先发一个要 1.5 秒的请求，再关闭上下文
        CompletableFuture<String> inflight = CompletableFuture.supplyAsync(() -> get("/slow"));
        Thread.sleep(300);
        CompletableFuture<Void> closing = CompletableFuture.runAsync(ctx::close);
        Thread.sleep(300);
        String during = get("/price");
        String done = inflight.get();
        closing.get();
        fact("shutdown", "关闭上下文时在途的 /slow 请求返回 " + done + "；关闭过程中新的请求得到 " + during + "；关闭后端口还能连上=" + portOpen());
    }

    @Test
    @Order(2)
    void runnerFailure() throws Exception {
        StartupApp.TIMELINE.clear();
        StartupApp.WARM.set(false);
        StartupApp.failRunner = true;
        StartupApp.t0 = System.nanoTime();
        AtomicBoolean stop = new AtomicBoolean();
        CompletableFuture<List<String>> poller = CompletableFuture.supplyAsync(() -> probe(stop));
        String error;
        try {
            SpringApplication.run(StartupApp.class).close();
            error = "无";
        } catch (Exception e) {
            Throwable c = e;
            while (c.getCause() != null) {
                c = c.getCause();
            }
            error = c.getMessage();
        }
        stop.set(true);
        List<String> seen = poller.get();
        long served = seen.stream().filter(l -> l.contains("/price 200")).count();
        fact("runner.fail", "runner 运行 2 秒后抛异常：启动失败（" + error + "）；失败之前 /price 已经返回过 200=" + (served > 0) + "；之后端口还能连上=" + portOpen());
    }
}
