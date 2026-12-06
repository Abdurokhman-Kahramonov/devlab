package dev.devlab.app.web;

import dev.devlab.core.settings.Settings;
import dev.devlab.core.settings.SettingsStore;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.util.Locale;
import org.springframework.web.servlet.LocaleResolver;

/** UI language comes from the learner's settings, not the browser (one user, one machine). */
public class SettingsLocaleResolver implements LocaleResolver {

  private final SettingsStore settings;

  public SettingsLocaleResolver(SettingsStore settings) {
    this.settings = settings;
  }

  @Override
  public Locale resolveLocale(HttpServletRequest request) {
    return Locale.forLanguageTag(settings.get().language());
  }

  @Override
  public void setLocale(HttpServletRequest request, HttpServletResponse response, Locale locale) {
    Settings s = settings.get();
    settings.save(new Settings(s.profile(), locale == null ? "en" : locale.getLanguage()));
  }
}
