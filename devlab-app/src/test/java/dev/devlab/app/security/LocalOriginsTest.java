package dev.devlab.app.security;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class LocalOriginsTest {

  @ParameterizedTest
  @CsvSource({
    "127.0.0.1:7777, true",
    "localhost:7777, true",
    "LOCALHOST:7777, true",
    "127.0.0.1, false",
    "127.0.0.1:7778, false",
    "evil.example:7777, false",
    "127.0.0.1.evil.example:7777, false",
    "0.0.0.0:7777, false",
    "[::1]:7777, false"
  })
  void hosts(String host, boolean allowed) {
    assertThat(LocalOrigins.isAllowedHost(host, 7777)).isEqualTo(allowed);
  }

  @ParameterizedTest
  @CsvSource({
    "http://127.0.0.1:7777, true",
    "http://localhost:7777/labs/1.1-x, true",
    "https://127.0.0.1:7777, false",
    "http://127.0.0.1:8080, false",
    "http://evil.example, false",
    "http://127.0.0.1.evil.example:7777, false",
    "null, false",
    "'', false",
    "http://127.0.0.1:7777@evil.example, false"
  })
  void origins(String origin, boolean allowed) {
    assertThat(LocalOrigins.isAllowedOrigin(origin, 7777)).isEqualTo(allowed);
  }
}
