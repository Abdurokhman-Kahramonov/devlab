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
  void damagedFile_meansDefaults() throws Exception {
    Files.writeString(dir.resolve("config.yaml"), "profile: [unclosed");

    assertThat(new SettingsStore(dir.resolve("config.yaml"), () -> "lite").profile())
        .isEqualTo("lite");
  }
}
