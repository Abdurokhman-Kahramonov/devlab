package dev.devlab.shop;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;

/** Default mode (D11): no DB_URL, no REDIS_HOST, so H2 + in-process cache. Chaos is off. */
@ExtendWith(OutputCaptureExtension.class)
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class ShopApiTest {

  @Value("${local.server.port}")
  int port;

  Http http;

  @BeforeEach
  void setUp() {
    http = new Http(port);
  }

  @Test
  void root_saysWhichAppAnswered() throws Exception {
    Http.Response r = http.get("/");

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body()).startsWith("shop ").contains(" on ");
  }

  @Test
  void products_seededAndReadable() throws Exception {
    Http.Response list = http.get("/api/products");
    assertThat(list.status()).isEqualTo(200);
    assertThat(list.body()).contains("Coffee mug").contains("Rubber duck");

    Http.Response one = http.get("/api/products/1");
    assertThat(one.status()).isEqualTo(200);
    assertThat(one.body()).contains("\"name\":\"Coffee mug\"").contains("\"priceCents\":1200");
  }

  @Test
  void product_unknownId_is404Problem() throws Exception {
    Http.Response r = http.get("/api/products/9999");

    assertThat(r.status()).isEqualTo(404);
    assertThat(r.body()).contains("No product with id 9999").doesNotContain("Exception");
  }

  @Test
  void product_create_andInvalidBodyRejected() throws Exception {
    Http.Response created =
        http.post("/api/products", "{\"name\":\"Lamp\",\"priceCents\":4000,\"stock\":3}");
    assertThat(created.status()).isEqualTo(201);
    assertThat(created.body()).contains("\"name\":\"Lamp\"");

    Http.Response bad = http.post("/api/products", "{\"name\":\" \",\"priceCents\":-1}");
    assertThat(bad.status()).isEqualTo(400);
  }

  @Test
  void order_takesStock_andComputesTotal() throws Exception {
    Http.Response before = http.get("/api/products/4");
    assertThat(before.body()).contains("\"stock\":100");

    Http.Response order = http.post("/api/orders", "{\"productId\":4,\"quantity\":3}");
    assertThat(order.status()).isEqualTo(201);
    assertThat(order.body()).contains("\"totalCents\":2400").contains("\"quantity\":3");

    // The cached product must not show the old stock.
    assertThat(http.get("/api/products/4").body()).contains("\"stock\":97");
    assertThat(http.get("/api/orders").body()).contains("\"productId\":4");
  }

  @Test
  void order_invalid_is400() throws Exception {
    assertThat(http.post("/api/orders", "{\"productId\":9999,\"quantity\":1}").status())
        .isEqualTo(400);
    assertThat(http.post("/api/orders", "{\"productId\":1,\"quantity\":0}").status())
        .isEqualTo(400);
    Http.Response tooMany = http.post("/api/orders", "{\"productId\":5,\"quantity\":11}");
    assertThat(tooMany.status()).isEqualTo(400);
    assertThat(tooMany.body()).contains("Not enough stock");
  }

  @Test
  void order_unknownId_is404() throws Exception {
    assertThat(http.get("/api/orders/9999").status()).isEqualTo(404);
  }

  @Test
  void probesAndMetrics() throws Exception {
    assertThat(http.get("/actuator/health/liveness").body()).contains("UP");
    Http.Response readiness = http.get("/actuator/health/readiness");
    assertThat(readiness.status()).isEqualTo(200);
    assertThat(readiness.body()).contains("UP");
    Http.Response health = http.get("/actuator/health");
    assertThat(health.status()).isEqualTo(200);

    http.get("/api/products");
    assertThat(http.get("/actuator/prometheus").body()).contains("http_server_requests");
  }

  @Test
  void requestLog_isOffByDefault(CapturedOutput output) throws Exception {
    http.get("/api/products/2");

    assertThat(output.getOut()).doesNotContain("GET /api/products/2");
  }

  @Test
  void chaos_isOffByDefault() throws Exception {
    assertThat(http.post("/chaos/slow?ms=10").status()).isEqualTo(404);
    assertThat(http.post("/chaos/crash").status()).isEqualTo(404);
  }
}
