package dev.devlab.shop.chaos;

import org.springframework.boot.autoconfigure.condition.ConditionalOnBooleanProperty;
import org.springframework.boot.autoconfigure.condition.ConditionalOnMissingBean;
import org.springframework.boot.web.servlet.FilterRegistrationBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Chaos beans exist only with {@code CHAOS_ENABLED=true} ({@code chaos.enabled} in
 * application.yaml); otherwise {@code /chaos/**} is a plain 404 and no filter runs.
 */
@Configuration(proxyBeanMethods = false)
@ConditionalOnBooleanProperty("chaos.enabled")
class ChaosConfig {

  @Bean
  ChaosState chaosState() {
    return new ChaosState();
  }

  @Bean
  @ConditionalOnMissingBean
  Exiter exiter() {
    return System::exit;
  }

  @Bean
  FilterRegistrationBean<ChaosFilter> chaosFilter(ChaosState state) {
    FilterRegistrationBean<ChaosFilter> reg = new FilterRegistrationBean<>(new ChaosFilter(state));
    reg.addUrlPatterns("/*");
    return reg;
  }
}
