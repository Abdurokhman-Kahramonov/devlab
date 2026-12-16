package dev.devlab.shop;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/** Decision D54: one JSON line per request, with an id that the other lines of it carry too. */
@ExtendWith(OutputCaptureExtension.class)
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = {"LOG_REQUESTS=true", "CHAOS_ENABLED=true"})
class RequestLogTest {

  private static final JsonMapper JSON = JsonMapper.builder().build();

  @Value("${local.server.port}")
  int port;

  private final HttpClient client = HttpClient.newHttpClient();

  @AfterEach
  void reset() throws Exception {
    new Http(port).post("/chaos/reset");
  }

  @Test
  void aRequest_isOneLine_withItsIdFromTheProxy(CapturedOutput output) throws Exception {
    HttpResponse<String> r = send("GET", "/api/products/1?page=secret", "proxy-42", null);

    assertThat(r.headers().firstValue("X-Request-Id")).contains("proxy-42");
    List<JsonNode> lines = linesOf(output, "proxy-42");
    assertThat(lines).hasSize(1);
    JsonNode line = lines.getFirst();
    assertThat(line.at("/log/level").asString()).isEqualTo("INFO");
    assertThat(line.get("method").asString()).isEqualTo("GET");
    assertThat(line.get("path").asString()).isEqualTo("/api/products/1");
    assertThat(line.get("status").asInt()).isEqualTo(200);
    assertThat(line.get("durationMs").isNumber()).isTrue();
  }

  @Test
  void aRefusedOrder_tellsWhy_underTheSameId(CapturedOutput output) throws Exception {
    send("POST", "/api/orders", "order-1", "{\"productId\":9999,\"quantity\":1}");

    List<JsonNode> lines = linesOf(output, "order-1");
    assertThat(lines).hasSize(2);
    assertThat(lines.get(0).get("message").asString())
        .isEqualTo("refused: No product with id 9999");
    assertThat(lines.get(1).get("status").asInt()).isEqualTo(400);
  }

  @Test
  void anInvalidOrder_tellsWhichField(CapturedOutput output) throws Exception {
    HttpResponse<String> r =
        send("POST", "/api/orders", "order-2", "{\"productId\":1,\"quantity\":0}");

    assertThat(r.statusCode()).isEqualTo(400);
    assertThat(r.body()).contains("quantity must be");
    assertThat(linesOf(output, "order-2").getFirst().get("message").asString())
        .startsWith("refused: quantity must be");
  }

  @Test
  void aBodyThatIsNoJson_isNotQuotedInTheLog(CapturedOutput output) throws Exception {
    send("POST", "/api/orders", "order-3", "{\"productId\": forged-text");

    assertThat(linesOf(output, "order-3")).hasSize(2);
    assertThat(output.getOut()).doesNotContain("forged-text");
  }

  @Test
  void metrics_haveBuckets_andInjectedErrorsCountUnderTheirPath() throws Exception {
    Http http = new Http(port);
    http.get("/api/products");
    http.post("/chaos/errors?percent=100");
    http.get("/api/products");

    String metrics = http.get("/actuator/prometheus").body();
    assertThat(metrics.lines().filter(l -> l.startsWith("http_server_requests_seconds_bucket")))
        .anyMatch(l -> l.contains("uri=\"/api/products\"") && l.contains("status=\"200\""))
        .anyMatch(l -> l.contains("uri=\"/api/products\"") && l.contains("status=\"500\""));
  }

  @Test
  void aServerError_isLoggedAsError_andChaosTimeCounts(CapturedOutput output) throws Exception {
    Http http = new Http(port);
    http.post("/chaos/slow?ms=200");
    http.post("/chaos/errors?percent=100");

    send("GET", "/api/products", "broken-1", null);

    List<JsonNode> lines = linesOf(output, "broken-1");
    assertThat(lines.getFirst().get("message").asString()).isEqualTo("chaos: injected error");
    JsonNode line = lines.getLast();
    assertThat(line.at("/log/level").asString()).isEqualTo("ERROR");
    assertThat(line.get("status").asInt()).isEqualTo(500);
    assertThat(line.get("durationMs").asInt()).isGreaterThanOrEqualTo(200);
  }

  @Test
  void anUnexpectedFailure_isLoggedOnce_underItsId(CapturedOutput output) throws Exception {
    HttpResponse<String> r = send("GET", "/test/boom", "boom-1", null);

    assertThat(r.statusCode()).isEqualTo(500);
    assertThat(r.body()).doesNotContain("the pool is empty");
    List<JsonNode> lines = linesOf(output, "boom-1");
    assertThat(lines).hasSize(2);
    assertThat(lines.get(0).at("/error/message").asString()).isEqualTo("the pool is empty");
    assertThat(lines.get(1).get("status").asInt()).isEqualTo(500);
    assertThat(output.getOut().lines().filter(l -> l.contains("the pool is empty"))).hasSize(1);
  }

  @Test
  void anErrorOfTheJvm_isLoggedUnderItsId_too(CapturedOutput output) throws Exception {
    assertThat(send("GET", "/test/heap", "heap-1", null).statusCode()).isEqualTo(500);

    List<JsonNode> lines = linesOf(output, "heap-1");
    assertThat(lines).hasSize(2);
    assertThat(lines.getFirst().get("message").asString()).isEqualTo("failed: OutOfMemoryError");
  }

  @Test
  void aReason_hasNoLineBreaksFromOutside(CapturedOutput output) throws Exception {
    send("GET", "/api/products/x%0Aforged%1B%5B31m", "break-1", null);

    assertThat(linesOf(output, "break-1").getFirst().get("message").asString())
        .startsWith("refused: ")
        .contains("x forged")
        .doesNotContainPattern("\\p{Cntrl}");
  }

  @Test
  void anOddIdFromOutside_isReplaced(CapturedOutput output) throws Exception {
    HttpResponse<String> r = send("GET", "/", "x\" injected=\"1", null);

    String id = r.headers().firstValue("X-Request-Id").orElseThrow();
    assertThat(id).matches("[0-9a-f]{32}");
    assertThat(linesOf(output, id)).hasSize(1);
    assertThat(output.getOut()).doesNotContain("injected");
  }

  @Test
  void probesAndMetrics_areLeftOut(CapturedOutput output) throws Exception {
    send("GET", "/actuator/health", "probe-1", null);
    send("GET", "/", "after-probe", null);

    assertThat(linesOf(output, "after-probe")).hasSize(1);
    assertThat(linesOf(output, "probe-1")).isEmpty();
  }

  @TestConfiguration
  static class Failing {

    @RestController
    static class FailingController {

      @GetMapping("/test/boom")
      String boom() {
        throw new IllegalStateException("the pool is empty");
      }

      @GetMapping("/test/heap")
      String heap() {
        throw new OutOfMemoryError("a test");
      }
    }
  }

  private HttpResponse<String> send(String method, String path, String id, String json)
      throws Exception {
    HttpRequest.BodyPublisher body =
        json == null
            ? HttpRequest.BodyPublishers.noBody()
            : HttpRequest.BodyPublishers.ofString(json);
    return client.send(
        HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + path))
            .timeout(Duration.ofSeconds(30))
            .header("X-Request-Id", id)
            .header("Content-Type", "application/json")
            .method(method, body)
            .build(),
        HttpResponse.BodyHandlers.ofString());
  }

  /** The log lines with this request id. The line may come a moment after the answer. */
  private static List<JsonNode> linesOf(CapturedOutput output, String id) throws Exception {
    List<JsonNode> found = List.of();
    for (int i = 0; i < 20; i++) {
      found =
          output
              .getOut()
              .lines()
              .filter(l -> l.startsWith("{"))
              .map(JSON::readTree)
              .filter(n -> id.equals(n.path("requestId").asString("")))
              .toList();
      if (found.stream().anyMatch(n -> n.has("status"))) {
        break;
      }
      Thread.sleep(50);
    }
    return found;
  }
}
