package dev.devlab.app.security;

import java.net.URI;
import java.util.Locale;

/** The only hosts and origins devlab answers to: 127.0.0.1 and localhost on its own port. */
final class LocalOrigins {

  private LocalOrigins() {}

  static boolean isAllowedHost(String hostHeader, int port) {
    if (hostHeader == null) {
      return false;
    }
    String h = hostHeader.trim().toLowerCase(Locale.ROOT);
    return h.equals("127.0.0.1:" + port) || h.equals("localhost:" + port);
  }

  /** Accepts an Origin ({@code http://127.0.0.1:7777}) or a Referer (full URL) on our host. */
  static boolean isAllowedOrigin(String originOrReferer, int port) {
    if (originOrReferer == null || originOrReferer.isBlank()) {
      return false;
    }
    try {
      URI uri = URI.create(originOrReferer.trim());
      if (!"http".equalsIgnoreCase(uri.getScheme())
          || uri.getPort() != port
          || uri.getHost() == null) {
        return false;
      }
      String host = uri.getHost().toLowerCase(Locale.ROOT);
      return host.equals("127.0.0.1") || host.equals("localhost");
    } catch (IllegalArgumentException e) {
      return false;
    }
  }
}
