package dev.devlab.core.model;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonValue;
import java.util.Locale;
import java.util.Map;

/** Text in several languages, e.g. {@code {en: "Foundation", uz: "Poydevor"}}. */
public record LocalizedText(@JsonValue Map<String, String> values) {

  public static final String FALLBACK = "en";

  @JsonCreator(mode = JsonCreator.Mode.DELEGATING)
  public LocalizedText {
    values = values == null ? Map.of() : Map.copyOf(values);
  }

  public static LocalizedText en(String text) {
    return new LocalizedText(Map.of(FALLBACK, text));
  }

  /** Text for the locale's language, falling back to English, then to an empty string. */
  public String get(Locale locale) {
    String lang = locale == null ? FALLBACK : locale.getLanguage();
    String text = values.get(lang);
    if (text == null || text.isBlank()) {
      text = values.getOrDefault(FALLBACK, "");
    }
    return text;
  }

  public boolean hasEnglish() {
    String en = values.get(FALLBACK);
    return en != null && !en.isBlank();
  }
}
