package dev.devlab.shop.web;

import org.springframework.boot.autoconfigure.condition.ConditionalOnBooleanProperty;
import org.springframework.boot.web.servlet.FilterRegistrationBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.Ordered;

/** The request log exists only with {@code LOG_REQUESTS=true} (decision D54). */
@Configuration(proxyBeanMethods = false)
@ConditionalOnBooleanProperty("request-log.enabled")
class RequestLogConfig {

  /** Outside every other filter, so the duration and the id cover all of them (chaos too). */
  @Bean
  FilterRegistrationBean<RequestLogFilter> requestLogFilter() {
    FilterRegistrationBean<RequestLogFilter> reg =
        new FilterRegistrationBean<>(new RequestLogFilter());
    reg.addUrlPatterns("/*");
    reg.setOrder(Ordered.HIGHEST_PRECEDENCE);
    return reg;
  }
}
