package dev.devlab.app.config;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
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

  private RunningInstance() {}

  /** The login URL of a live instance, or empty when the file is missing, stale or damaged. */
  public static Optional<URI> find(Path sessionFile) {
    if (!Files.isRegularFile(sessionFile)) {
      return Optional.empty();
    }
    try {
      JsonNode s = JsonMapper.builder().build().readTree(Files.readString(sessionFile));
      int port = s.path("port").asInt(0);
      long pid = s.path("pid").asLong(0);
      String token = s.path("token").asString("");
      if (port <= 0
          || port > 65535
          || !token.matches("[A-Za-z0-9_-]{20,100}")
          || pid == ProcessHandle.current().pid()
          || !ProcessHandle.of(pid).map(ProcessHandle::isAlive).orElse(false)
          || !listening(port)) {
        return Optional.empty();
      }
      return Optional.of(URI.create("http://127.0.0.1:" + port + "/?token=" + token));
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
