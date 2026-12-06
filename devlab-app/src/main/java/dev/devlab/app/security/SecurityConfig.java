package dev.devlab.app.security;

import org.springframework.boot.web.servlet.FilterRegistrationBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Order matters: security headers on everything (rejections too), then Host (cheapest, blocks
 * rebinding), then the token, then Origin.
 */
@Configuration(proxyBeanMethods = false)
public class SecurityConfig {

  @Bean
  FilterRegistrationBean<SecurityHeadersFilter> securityHeadersFilter() {
    FilterRegistrationBean<SecurityHeadersFilter> r =
        new FilterRegistrationBean<>(new SecurityHeadersFilter());
    r.setOrder(-1);
    return r;
  }

  @Bean
  FilterRegistrationBean<HostHeaderFilter> hostHeaderFilter() {
    FilterRegistrationBean<HostHeaderFilter> r =
        new FilterRegistrationBean<>(new HostHeaderFilter());
    r.setOrder(0);
    return r;
  }

  @Bean
  TokenFilter tokenFilterInstance(SessionToken token) {
    return new TokenFilter(token);
  }

  @Bean
  FilterRegistrationBean<TokenFilter> tokenFilter(TokenFilter filter) {
    FilterRegistrationBean<TokenFilter> r = new FilterRegistrationBean<>(filter);
    r.setOrder(1);
    return r;
  }

  @Bean
  FilterRegistrationBean<OriginFilter> originFilter(TokenFilter tokens) {
    FilterRegistrationBean<OriginFilter> r = new FilterRegistrationBean<>(new OriginFilter(tokens));
    r.setOrder(2);
    return r;
  }
}
