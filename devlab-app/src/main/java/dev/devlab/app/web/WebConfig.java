package dev.devlab.app.web;

import dev.devlab.core.settings.SettingsStore;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.LocaleResolver;

@Configuration(proxyBeanMethods = false)
public class WebConfig {

  @Bean
  LocaleResolver localeResolver(SettingsStore settings) {
    return new SettingsLocaleResolver(settings);
  }
}
