package dev.devlab.shop.chaos;

import org.springframework.boot.autoconfigure.condition.ConditionalOnBooleanProperty;
import org.springframework.boot.autoconfigure.condition.ConditionalOnMissingBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

/**
 * Chaos beans exist only with {@code CHAOS_ENABLED=true} ({@code chaos.enabled} in
 * application.yaml); otherwise {@code /chaos/**} is a plain 404 and no request is touched.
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
  WebMvcConfigurer chaosInterceptor(ChaosState state) {
    return new WebMvcConfigurer() {
      @Override
      public void addInterceptors(InterceptorRegistry registry) {
        registry
            .addInterceptor(new ChaosInterceptor(state))
            .excludePathPatterns("/chaos/**", "/actuator/**", "/error");
      }
    };
  }
}
