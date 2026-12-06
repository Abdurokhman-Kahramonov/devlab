package dev.devlab.core;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class DevlabTest {

  @Test
  void version_fallsBackToDev_whenNoManifest() {
    assertThat(Devlab.version()).isEqualTo("dev");
  }

  @Test
  void defaultPort_is7777() {
    assertThat(Devlab.DEFAULT_PORT).isEqualTo(7777);
  }
}
