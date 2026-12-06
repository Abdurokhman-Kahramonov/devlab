package dev.devlab.shop.config;

import java.util.Map;
import org.springframework.boot.EnvironmentPostProcessor;
import org.springframework.boot.SpringApplication;
import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.MapPropertySource;

/**
 * {@code LOG_FORMAT=plain} gives classic one-line text logs (easier to read in {@code journalctl}
 * for beginners); any other value is passed to Spring Boot's structured logging (ecs, logstash,
 * gelf). Runs before logging starts, which is why it is an {@link EnvironmentPostProcessor}.
 */
public class LogFormat implements EnvironmentPostProcessor {

  @Override
  public void postProcessEnvironment(ConfigurableEnvironment env, SpringApplication app) {
    if ("plain".equalsIgnoreCase(env.getProperty("LOG_FORMAT", "").strip())) {
      env.getPropertySources()
          .addFirst(
              new MapPropertySource(
                  "shopPlainLogs", Map.of("logging.structured.format.console", "")));
    }
  }
}
