package dev.devlab.app.web;

import dev.devlab.core.settings.Settings;
import dev.devlab.core.settings.SettingsStore;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.bind.annotation.ModelAttribute;

/**
 * Gives every page the saved settings as {@code ui}, so each {@code <html>} element can carry
 * {@code data-theme} and {@code data-mode} for the stylesheet. Settings are cached in memory, so
 * this costs nothing per request.
 */
@ControllerAdvice
public class UiSettingsAdvice {

  private final SettingsStore settings;

  public UiSettingsAdvice(SettingsStore settings) {
    this.settings = settings;
  }

  @ModelAttribute("ui")
  public Settings ui() {
    return settings.get();
  }
}
