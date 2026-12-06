package dev.devlab.cli;

import dev.devlab.core.instance.RunningInstance.Instance;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

/**
 * Talks to a running devlab over {@code /api/**} with the master token (project.md 9.2, 9.4).
 * Loopback only, never through a proxy, every call with a timeout.
 */
class ApiClient {

  static final Duration CONNECT_TIMEOUT = Duration.ofSeconds(2);
  static final Duration REQUEST_TIMEOUT = Duration.ofSeconds(60);

  /** A check runs every check script of the lab; their timeouts are at most a few minutes. */
  static final Duration CHECK_TIMEOUT = Duration.ofMinutes(20);

  private static final ObjectMapper JSON = JsonMapper.builder().build();

  private final URI base;
  private final String token;
  private final HttpClient http;

  ApiClient(Instance instance) {
    this(instance.base(), instance.token());
  }

  ApiClient(URI base, String token) {
    this.base = base;
    this.token = token;
    this.http =
        HttpClient.newBuilder()
            .connectTimeout(CONNECT_TIMEOUT)
            .proxy(HttpClient.Builder.NO_PROXY)
            .build();
  }

  JsonNode get(String path) {
    return JSON.readTree(send("GET", path, REQUEST_TIMEOUT));
  }

  JsonNode post(String path) {
    return post(path, REQUEST_TIMEOUT);
  }

  JsonNode post(String path, Duration timeout) {
    return JSON.readTree(send("POST", path, timeout));
  }

  String getText(String path) {
    return send("GET", path, REQUEST_TIMEOUT);
  }

  private String send(String method, String path, Duration timeout) {
    HttpRequest request =
        HttpRequest.newBuilder(base.resolve(path))
            .header("Authorization", "Bearer " + token)
            .header("Accept", "application/json, text/markdown")
            .timeout(timeout)
            .method(method, HttpRequest.BodyPublishers.noBody())
            .build();
    HttpResponse<String> r;
    try {
      r = http.send(request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
    } catch (IOException e) {
      throw new CliException(
          "devlab stopped answering (" + e.getClass().getSimpleName() + "). Is it still running?");
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      throw new CliException("Interrupted.");
    }
    if (r.statusCode() >= 400) {
      throw new ApiException(r.statusCode(), problemDetail(r.body()), problemField(r, "jobId"));
    }
    return r.body();
  }

  private static String problemDetail(String body) {
    try {
      String detail = JSON.readTree(body).path("detail").asString("");
      return detail.isBlank() ? "devlab answered with an error." : TerminalText.safe(detail);
    } catch (JacksonException e) {
      return "devlab answered with an error.";
    }
  }

  private static String problemField(HttpResponse<String> r, String field) {
    try {
      return JSON.readTree(r.body()).path(field).asString(null);
    } catch (JacksonException e) {
      return null;
    }
  }

  /** An error answer from the app: HTTP status, its learner-facing message, the busy job's id. */
  static final class ApiException extends CliException {
    private final int status;
    private final String jobId;

    ApiException(int status, String detail, String jobId) {
      super(detail);
      this.status = status;
      this.jobId = jobId;
    }

    int status() {
      return status;
    }

    String jobId() {
      return jobId;
    }
  }
}
