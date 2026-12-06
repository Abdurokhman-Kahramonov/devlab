package dev.devlab.app.config;

import dev.devlab.app.security.SessionToken;
import dev.devlab.core.instance.Browser;
import java.net.URI;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.boot.web.server.context.WebServerApplicationContext;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

/** Opens the course in the browser once the server is ready ({@code devlab.open-browser}). */
@Component
public class StartupBrowser {

  private final SessionToken token;
  private final boolean enabled;

  public StartupBrowser(SessionToken token, @Value("${devlab.open-browser:true}") boolean enabled) {
    this.token = token;
    this.enabled = enabled;
  }

  @EventListener
  public void onReady(ApplicationReadyEvent event) {
    if (!enabled || !(event.getApplicationContext() instanceof WebServerApplicationContext web)) {
      return;
    }
    int port = web.getWebServer().getPort();
    Browser.open(
        URI.create(
            "http://127.0.0.1:"
                + port
                + "/?"
                + SessionToken.QUERY_PARAM
                + "="
                + token.issueLoginCode()));
  }
}
