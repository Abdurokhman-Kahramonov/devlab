package dev.devlab.core.settings;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class SettingsStoreTest {

  @TempDir Path dir;

  @Test
  void defaults_useRecommendedProfile() {
    SettingsStore store = new SettingsStore(dir.resolve("config.yaml"), () -> "lite");

    assertThat(store.profile()).isEqualTo("lite");
    assertThat(store.get().language()).isEqualTo("en");
  }

  @Test
  void saveAndReload() {
    new SettingsStore(dir.resolve("config.yaml"), () -> "lite")
        .save(new Settings("standard", "uz"));

    SettingsStore reloaded = new SettingsStore(dir.resolve("config.yaml"), () -> "lite");

    assertThat(reloaded.profile()).isEqualTo("standard");
    assertThat(reloaded.get().language()).isEqualTo("uz");
  }

  @Test
  void invalidValues_fallBackToDefaults() throws Exception {
    Files.writeString(dir.resolve("config.yaml"), "profile: huge\nlanguage: xx\nextra: 1\n");

    SettingsStore store = new SettingsStore(dir.resolve("config.yaml"), () -> "standard");

    assertThat(store.profile()).isEqualTo("standard");
    assertThat(store.get().language()).isEqualTo("en");
  }

  @Test
  void themeAndMode_areSavedAndReloaded() {
    new SettingsStore(dir.resolve("config.yaml"), () -> "lite")
        .save(new Settings("standard", "uz", "forest", "light"));

    Settings reloaded = new SettingsStore(dir.resolve("config.yaml"), () -> "lite").get();

    assertThat(reloaded.theme()).isEqualTo("forest");
    assertThat(reloaded.mode()).isEqualTo("light");
    assertThat(reloaded.withLanguage("en").theme()).isEqualTo("forest");
  }

  @Test
  void fileFromBeforeThemes_getsPlumAndAuto() throws Exception {
    Files.writeString(dir.resolve("config.yaml"), "profile: lite\nlanguage: uz\n");

    Settings s = new SettingsStore(dir.resolve("config.yaml"), () -> "standard").get();

    assertThat(s.language()).isEqualTo("uz");
    assertThat(s.theme()).isEqualTo("plum");
    assertThat(s.mode()).isEqualTo("auto");
  }

  @Test
  void unknownThemeOrMode_fallBackToDefaults() throws Exception {
    Files.writeString(dir.resolve("config.yaml"), "theme: neon\nmode: dim\n");

    Settings s = new SettingsStore(dir.resolve("config.yaml"), () -> "standard").get();

    assertThat(s.theme()).isEqualTo("plum");
    assertThat(s.mode()).isEqualTo("auto");
  }

  @Test
  void damagedFile_meansDefaults() throws Exception {
    Files.writeString(dir.resolve("config.yaml"), "profile: [unclosed");

    assertThat(new SettingsStore(dir.resolve("config.yaml"), () -> "lite").profile())
        .isEqualTo("lite");
  }
}
