package dev.devlab.app.security;

import dev.devlab.core.DevlabHome;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import org.springframework.boot.web.server.context.WebServerInitializedEvent;
import org.springframework.context.event.ContextClosedEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

/**
 * Writes {@code ~/.devlab/session.json} ({@code port}, {@code token}, {@code pid}) once the server
 * is listening, readable only by the user, so the CLI and a second app launch can find this
 * instance. Removed on clean shutdown.
 */
@Component
public class SessionFile {

  private final DevlabHome home;
  private final SessionToken token;

  public SessionFile(DevlabHome home, SessionToken token) {
    this.home = home;
    this.token = token;
  }

  @EventListener
  public void onStarted(WebServerInitializedEvent event) {
    write(event.getWebServer().getPort());
  }

  @EventListener
  public void onClosed(ContextClosedEvent event) {
    try {
      Files.deleteIfExists(home.sessionFile());
    } catch (IOException ignored) {
      // a stale file is detected by the pid/port check on the next start
    }
  }

  void write(int port) {
    Path file = home.sessionFile();
    try {
      Path tmp = Files.createTempFile(file.getParent(), "session", ".tmp");
      DevlabHome.restrictToOwner(tmp);
      String json =
          "{\"port\":"
              + port
              + ",\"token\":\""
              + token.value()
              + "\",\"pid\":"
              + ProcessHandle.current().pid()
              + "}\n";
      Files.writeString(tmp, json, StandardCharsets.US_ASCII);
      Files.move(tmp, file, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
    } catch (IOException e) {
      throw new UncheckedIOException("Cannot write " + file, e);
    }
  }
}
