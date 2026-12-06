package dev.devlab.app.config;

import java.net.InetAddress;
import java.net.UnknownHostException;
import org.springframework.boot.web.server.ConfigurableWebServerFactory;
import org.springframework.boot.web.server.WebServerFactoryCustomizer;
import org.springframework.core.Ordered;
import org.springframework.stereotype.Component;

/**
 * Forces the embedded server onto 127.0.0.1, whatever {@code server.address} says.
 *
 * <p>devlab serves a root terminal into the learner's VMs, so listening on any other interface
 * would let other devices on the network control them (project.md 9.4). Config files, env vars and
 * command-line flags can all set {@code server.address}; this customizer runs last and overrides
 * them, so no setting can widen the bind address.
 */
@Component
public class LoopbackOnlyCustomizer
    implements WebServerFactoryCustomizer<ConfigurableWebServerFactory>, Ordered {

  static final InetAddress LOOPBACK = ipv4Loopback();

  @Override
  public void customize(ConfigurableWebServerFactory factory) {
    factory.setAddress(LOOPBACK);
  }

  @Override
  public int getOrder() {
    return Ordered.LOWEST_PRECEDENCE;
  }

  // Not InetAddress.getLoopbackAddress(): that may return ::1, and the Host-header allowlist and
  // the URL we open in the browser are both 127.0.0.1.
  private static InetAddress ipv4Loopback() {
    try {
      return InetAddress.getByAddress("localhost", new byte[] {127, 0, 0, 1});
    } catch (UnknownHostException e) {
      throw new IllegalStateException("cannot build 127.0.0.1", e);
    }
  }
}
