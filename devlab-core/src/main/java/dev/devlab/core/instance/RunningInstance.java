package dev.devlab.core.instance;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Optional;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * Single instance (project.md 9.4): if {@code session.json} points to a devlab that is still alive
 * and listening, a second launch opens the browser there instead of starting another server.
 */
public final class RunningInstance {

  private static final int CONNECT_TIMEOUT_MS = 500;
  private static final Duration REQUEST_TIMEOUT = Duration.ofSeconds(3);
  private static final String SECRET = "[A-Za-z0-9_-]{20,100}";

  /** A live devlab: its port and master token (from the owner-only session.json). */
  public record Instance(int port, String token) {

    /** The URL that logs the browser in, with a fresh single-use code from the instance. */
    public Optional<URI> loginUri() {
      HttpRequest request =
          HttpRequest.newBuilder(URI.create(base() + "/api/login-code"))
              .header("Authorization", "Bearer " + token)
              .timeout(REQUEST_TIMEOUT)
              .POST(HttpRequest.BodyPublishers.noBody())
              .build();
      try (HttpClient client =
          HttpClient.newBuilder()
              .connectTimeout(Duration.ofMillis(CONNECT_TIMEOUT_MS))
              .proxy(HttpClient.Builder.NO_PROXY)
              .build()) {
        HttpResponse<String> r = client.send(request, HttpResponse.BodyHandlers.ofString());
        String code = r.body().strip();
        if (r.statusCode() != 200 || !code.matches(SECRET)) {
          return Optional.empty();
        }
        return Optional.of(URI.create(base() + "/?token=" + code));
      } catch (IOException e) {
        return Optional.empty();
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
        return Optional.empty();
      }
    }

    public URI base() {
      return URI.create("http://127.0.0.1:" + port);
    }

    @Override
    public String toString() {
      return "Instance[port=" + port + ", token=hidden]";
    }
  }

  private RunningInstance() {}

  /** The live instance, or empty when the file is missing, stale or damaged. */
  public static Optional<Instance> find(Path sessionFile) {
    if (!Files.isRegularFile(sessionFile)) {
      return Optional.empty();
    }
    try {
      JsonNode s = JsonMapper.builder().build().readTree(Files.readString(sessionFile));
      int port = s.path("port").asInt(0);
      long pid = s.path("pid").asLong(0);
      String token = s.path("token").asString("");
      boolean dead =
          pid != ProcessHandle.current().pid()
              && !ProcessHandle.of(pid).map(ProcessHandle::isAlive).orElse(false);
      if (dead) {
        // Left behind by a crash. Removing it means a recycled pid can't make it look alive later.
        Files.deleteIfExists(sessionFile);
        return Optional.empty();
      }
      if (port <= 0
          || port > 65535
          || !token.matches(SECRET)
          || pid == ProcessHandle.current().pid()
          || !ProcessHandle.of(pid).map(ProcessHandle::isAlive).orElse(false)
          || !listening(port)) {
        return Optional.empty();
      }
      return Optional.of(new Instance(port, token));
    } catch (IOException | JacksonException e) {
      return Optional.empty();
    }
  }

  static boolean listening(int port) {
    try (Socket socket = new Socket()) {
      socket.connect(new InetSocketAddress("127.0.0.1", port), CONNECT_TIMEOUT_MS);
      return true;
    } catch (IOException e) {
      return false;
    }
  }
}
