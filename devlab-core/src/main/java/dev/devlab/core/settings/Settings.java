package dev.devlab.core.settings;

import java.util.Set;

/** The learner's choices ({@code ~/.devlab/config.yaml}). */
public record Settings(String profile, String language) {

  public static final Set<String> PROFILES = Set.of("standard", "lite");
  public static final Set<String> LANGUAGES = Set.of("en", "uz");

  public Settings {
    profile = profile != null && PROFILES.contains(profile) ? profile : null;
    language = language != null && LANGUAGES.contains(language) ? language : "en";
  }
}
