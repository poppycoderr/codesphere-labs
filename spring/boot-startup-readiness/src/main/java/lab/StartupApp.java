package lab;

import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicBoolean;

import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.availability.AvailabilityChangeEvent;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.boot.context.event.ApplicationStartedEvent;
import org.springframework.context.ApplicationEvent;
import org.springframework.context.ApplicationListener;
import org.springframework.context.annotation.Bean;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * 启动时有一个 Runner 要做 2 秒的预热（加载缓存）；业务接口返回预热是否完成。所有里程碑记入 TIMELINE。
 */
@SpringBootApplication
@RestController
public class StartupApp {

    public static final List<String> TIMELINE = new CopyOnWriteArrayList<>();
    public static final AtomicBoolean WARM = new AtomicBoolean();
    public static volatile long t0;
    public static volatile boolean failRunner;

    static void mark(String what) {
        TIMELINE.add(((System.nanoTime() - t0) / 1_000_000) + "\t" + what);
    }

    @GetMapping("/price")
    String price() {
        return WARM.get() ? "cached" : "cold";
    }

    @GetMapping("/slow")
    String slow() throws InterruptedException {
        Thread.sleep(1500);
        return "done";
    }

    @Bean
    ApplicationRunner warmup() {
        return args -> {
            mark("runner-start");
            Thread.sleep(2000);
            if (failRunner) {
                mark("runner-fail");
                throw new IllegalStateException("缓存加载失败");
            }
            WARM.set(true);
            mark("runner-end");
        };
    }

    @Bean
    ApplicationListener<ApplicationEvent> milestones() {
        return e -> {
            if (e instanceof ApplicationStartedEvent) {
                mark("ApplicationStartedEvent");
            } else if (e instanceof ApplicationReadyEvent) {
                mark("ApplicationReadyEvent");
            } else if (e instanceof AvailabilityChangeEvent<?> a) {
                mark("availability " + a.getState());
            }
        };
    }

    public static void main(String[] args) {
        SpringApplication.run(StartupApp.class, args);
    }
}
