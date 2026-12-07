package dev.devlab.app.web;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.settings.Settings;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Stream;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

/**
 * Reads the colour themes from app.css and checks that every text colour is readable (WCAG AA,
 * 4.5:1) on every background it is used on, in light and in dark mode. A new theme or a changed
 * colour that breaks this fails the build.
 */
class ThemeContrastTest {

  private static final Pattern BLOCK = Pattern.compile("\\[data-theme=\"(\\w+)\"]\\s*\\{([^}]*)}");
  private static final Pattern PAIR =
      Pattern.compile("--([\\w-]+):\\s*light-dark\\((#\\p{XDigit}{6}),\\s*(#\\p{XDigit}{6})\\);");
  private static final Pattern PLAIN = Pattern.compile("--([\\w-]+):\\s*(#\\p{XDigit}{6});");
  private static final Pattern DECLARATION = Pattern.compile("--[\\w-]+:");

  /** Tokens written as plain hex, per theme; app.js reads the terminal ones as literal colours. */
  private static final Map<String, List<String>> PLAIN_TOKENS = new LinkedHashMap<>();

  private static final List<String> BACKGROUNDS =
      List.of("bg-page", "surface", "surface-active", "surface-sunken");
  private static final List<String> TEXTS =
      List.of("text", "text-muted", "accent", "ok", "warn", "bad");

  /** Theme name, then mode ("light"/"dark"), then token, then #rrggbb. */
  private static final Map<String, Map<String, Map<String, String>>> THEMES = new LinkedHashMap<>();

  @BeforeAll
  static void readThemes() throws IOException {
    String css;
    try (InputStream in = ThemeContrastTest.class.getResourceAsStream("/static/css/app.css")) {
      css = new String(in.readAllBytes(), StandardCharsets.UTF_8);
    }
    Matcher block = BLOCK.matcher(css);
    while (block.find()) {
      Map<String, String> light = new LinkedHashMap<>();
      Map<String, String> dark = new LinkedHashMap<>();
      Matcher pair = PAIR.matcher(block.group(2));
      while (pair.find()) {
        light.put(pair.group(1), pair.group(2));
        dark.put(pair.group(1), pair.group(3));
      }
      Matcher plain = PLAIN.matcher(block.group(2));
      while (plain.find()) {
        light.put(plain.group(1), plain.group(2));
        dark.put(plain.group(1), plain.group(2));
        PLAIN_TOKENS.computeIfAbsent(block.group(1), k -> new ArrayList<>()).add(plain.group(1));
      }
      // Every declaration must be one of the two forms above, or this test would skip it.
      long declared = DECLARATION.matcher(block.group(2)).results().count();
      assertThat(light).as("parsed tokens of theme %s", block.group(1)).hasSize((int) declared);
      THEMES.put(block.group(1), Map.of("light", light, "dark", dark));
    }
  }

  @Test
  void everyThemeInSettings_hasAPalette() {
    assertThat(THEMES.keySet()).containsExactlyInAnyOrderElementsOf(Settings.THEMES);
  }

  @Test
  void ownFiles_useOnlyTheThemeTokens_notTheOldNames() throws IOException {
    // The step 1 aliases are gone (terminal-first step 5); a leftover would silently resolve to
    // nothing and lose its colour. Checks the stylesheet, app.js and the templates (not vendor/).
    Pattern old =
        Pattern.compile(
            "var\\(--(bg|fg|muted|panel|accent-bg|accent-fg|accent-soft|ok-soft|warn-soft"
                + "|bad-soft|ok-fg|term-bg|radius|shadow|read-width|border-strong)\\s*[,)]");
    Path resources = Path.of("src/main/resources");
    List<String> found = new ArrayList<>();
    try (Stream<Path> files = Files.walk(resources)) {
      for (Path file :
          files
              .filter(f -> f.toString().matches(".*\\.(css|js|html)"))
              .filter(f -> !f.toString().contains("vendor"))
              .toList()) {
        Matcher m = old.matcher(Files.readString(file));
        while (m.find()) {
          found.add(resources.relativize(file) + ": " + m.group());
        }
      }
    }
    assertThat(found).isEmpty();
  }

  @Test
  void everyTheme_definesTheSameTokens() {
    var expected = THEMES.get("plum").get("dark").keySet();
    assertThat(expected).contains("bg-page", "text", "accent", "on-accent", "bg-terminal");
    THEMES.forEach(
        (name, modes) -> assertThat(modes.get("dark").keySet()).as(name).isEqualTo(expected));
  }

  @Test
  void terminalColours_arePlainHex_becauseXtermReadsThemLiterally() {
    THEMES
        .keySet()
        .forEach(name ->
            assertThat(PLAIN_TOKENS.get(name)).as(name).contains("bg-terminal", "terminal-text"));
  }

  @Test
  void everyTextColour_passesAa_inBothModes() {
    List<String> failures = new ArrayList<>();
    THEMES.forEach((name, modes) ->
        modes.forEach((mode, t) -> {
          for (String fg : TEXTS) {
            for (String bg : BACKGROUNDS) {
              check(failures, name + " " + mode, t, fg, bg);
            }
          }
          check(failures, name + " " + mode, t, "text", "border");
          check(failures, name + " " + mode, t, "text-muted", "border");
          check(failures, name + " " + mode, t, "on-accent", "accent");
          check(failures, name + " " + mode, t, "on-accent", "text");
          check(failures, name + " " + mode, t, "on-accent", "ok");
        }));
    // The terminal area is dark in both modes, so its text uses the dark values; xterm uses
    // ok, accent, warn and bad as its green, magenta, yellow and red.
    THEMES.forEach((name, modes) -> {
      for (String fg : List.of("terminal-text", "text-muted", "ok", "accent", "warn", "bad")) {
        check(failures, name + " terminal", modes.get("dark"), fg, "bg-terminal");
      }
    });

    assertThat(failures).isEmpty();
  }

  private static void check(
      List<String> failures, String where, Map<String, String> t, String fg, String bg) {
    double ratio = contrast(t.get(fg), t.get(bg));
    if (ratio < 4.5) {
      failures.add("%s: %s on %s is %.2f:1".formatted(where, fg, bg, ratio));
    }
  }

  static double contrast(String a, String b) {
    double la = luminance(a);
    double lb = luminance(b);
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
  }

  private static double luminance(String hex) {
    double[] c = new double[3];
    for (int i = 0; i < 3; i++) {
      double v = Integer.parseInt(hex.substring(1 + 2 * i, 3 + 2 * i), 16) / 255.0;
      c[i] = v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    }
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
  }
}
