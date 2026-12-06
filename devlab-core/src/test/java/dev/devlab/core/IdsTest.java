package dev.devlab.core;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

class IdsTest {

  @ParameterizedTest
  @ValueSource(strings = {"1.1-shell-basics", "0.1-hello", "12.34-a-b-c"})
  void validLabIds(String id) {
    assertThat(Ids.isLabId(id)).isTrue();
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "",
        "1.1",
        "1-hello",
        "1.1-Hello",
        "1.1-hello/..",
        "../1.1-x",
        "1.1-a b",
        "1.1-a\n"
      })
  void invalidLabIds(String id) {
    assertThat(Ids.isLabId(id)).isFalse();
  }

  @ParameterizedTest
  @ValueSource(strings = {"lab1", "web-1", "k8s"})
  void validVmNames(String name) {
    assertThat(Ids.isVmName(name)).isTrue();
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "",
        "1lab",
        "Lab1",
        "lab1;rm",
        "lab 1",
        "../lab1",
        "devlab-abcdefghijklmnopqrstuvwxyz0123"
      })
  void invalidVmNames(String name) {
    assertThat(Ids.isVmName(name)).isFalse();
  }
}
