package dev.devlab.core.settings;

import java.util.List;
import java.util.Set;

/**
 * The learner's choices ({@code ~/.devlab/config.yaml}). Unknown or missing values fall back to the
 * defaults, so an old or hand-edited file still loads.
 *
 * @param theme the colour palette of the UI (one of {@link #THEMES})
 * @param mode light or dark; {@code auto} follows the computer's setting
 */
public record Settings(String profile, String language, String theme, String mode) {

  public static final Set<String> PROFILES = Set.of("standard", "lite");
  public static final Set<String> LANGUAGES = Set.of("en", "uz");

  /** In the order the Settings page shows them; the first is the default. */
  public static final List<String> THEMES = List.of("plum", "forest", "ocean", "mono");

  public static final List<String> MODES = List.of("auto", "light", "dark");

  public Settings {
    profile = profile != null && PROFILES.contains(profile) ? profile : null;
    language = language != null && LANGUAGES.contains(language) ? language : "en";
    theme = theme != null && THEMES.contains(theme) ? theme : THEMES.getFirst();
    mode = mode != null && MODES.contains(mode) ? mode : MODES.getFirst();
  }

  /** Profile and language only; theme and mode get their defaults. */
  public Settings(String profile, String language) {
    this(profile, language, null, null);
  }

  public Settings withLanguage(String newLanguage) {
    return new Settings(profile, newLanguage, theme, mode);
  }
}
