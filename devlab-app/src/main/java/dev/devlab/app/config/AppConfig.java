package dev.devlab.app.config;

import dev.devlab.core.DevlabHome;
import java.nio.file.Path;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration(proxyBeanMethods = false)
public class AppConfig {

  /**
   * {@code devlab.home} (property or system property) overrides {@code ~/.devlab}; tests use it.
   */
  @Bean
  DevlabHome devlabHome(@Value("${devlab.home:}") String home) {
    DevlabHome h = home.isBlank() ? DevlabHome.resolveDefault() : new DevlabHome(Path.of(home));
    return h.ensureDirs();
  }
}
