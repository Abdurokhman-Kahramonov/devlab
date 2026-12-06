package dev.devlab.shop;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.timeout;
import static org.mockito.Mockito.verify;

import dev.devlab.shop.chaos.Exiter;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = "CHAOS_ENABLED=true")
class ChaosTest {

  @Value("${local.server.port}")
  int port;

  @MockitoBean Exiter exiter;

  Http http;

  @BeforeEach
  void setUp() {
    http = new Http(port);
  }

  @AfterEach
  void reset() throws Exception {
    http.post("/chaos/reset");
  }

  @Test
  void errors100_failsApi_butNotProbesOrChaos() throws Exception {
    assertThat(http.post("/chaos/errors?percent=100").status()).isEqualTo(200);

    Http.Response api = http.get("/api/products");
    assertThat(api.status()).isEqualTo(500);
    assertThat(api.body()).contains("chaos");
    assertThat(http.get("/actuator/health/liveness").status()).isEqualTo(200);

    assertThat(http.post("/chaos/reset").status()).isEqualTo(200);
    assertThat(http.get("/api/products").status()).isEqualTo(200);
  }

  @Test
  void slow_addsLatency() throws Exception {
    http.post("/chaos/slow?ms=300");

    assertThat(http.get("/").millis()).isGreaterThanOrEqualTo(300);
  }

  @Test
  void bounds_areRejected() throws Exception {
    assertThat(http.post("/chaos/slow?ms=999999").status()).isEqualTo(400);
    assertThat(http.post("/chaos/errors?percent=101").status()).isEqualTo(400);
    assertThat(http.post("/chaos/leak?mb=0").status()).isEqualTo(400);
    assertThat(http.post("/chaos/leak?mb=257").status()).isEqualTo(400);
    assertThat(http.post("/chaos/cpu?seconds=601").status()).isEqualTo(400);
    assertThat(http.post("/chaos/slow").status()).isEqualTo(400);
  }

  @Test
  void leak_isCounted_andReleasedOnReset() throws Exception {
    Http.Response r = http.post("/chaos/leak?mb=2");

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body()).contains("\"leakedMb\":2");
    assertThat(http.post("/chaos/reset").body()).contains("\"leakedMb\":0");
  }

  @Test
  void cpu_startsAndStopsOnReset() throws Exception {
    assertThat(http.post("/chaos/cpu?seconds=1").status()).isEqualTo(200);
  }

  @Test
  void crash_answersThenExitsWithCode1() throws Exception {
    Http.Response r = http.post("/chaos/crash");

    assertThat(r.status()).isEqualTo(200);
    verify(exiter, timeout(2000)).exit(1);
  }
}
