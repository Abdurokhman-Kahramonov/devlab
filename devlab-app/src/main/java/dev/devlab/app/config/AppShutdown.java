package dev.devlab.app.config;

import java.time.Duration;
import org.springframework.boot.SpringApplication;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.stereotype.Component;

/**
 * Stops devlab on request ({@code devlab quit}): a started-in-the-background app has no window to
 * close. Shuts down a moment later so the HTTP answer still reaches the CLI; VMs keep running.
 */
@Component
public class AppShutdown {

  static final Duration DELAY = Duration.ofMillis(300);

  private final ConfigurableApplicationContext context;

  public AppShutdown(ConfigurableApplicationContext context) {
    this.context = context;
  }

  public void shutdownSoon() {
    Thread.ofPlatform()
        .name("devlab-quit")
        .daemon(false)
        .start(() -> {
          try {
            Thread.sleep(DELAY);
          } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
          }
          System.exit(SpringApplication.exit(context, () -> 0));
        });
  }
}
