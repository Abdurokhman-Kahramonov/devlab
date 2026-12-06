package dev.devlab.app.config;

import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;

/** Port 7777, or the next free one up to 7799 (project.md 9.4), checked on 127.0.0.1. */
public final class PortPicker {

  static final int FIRST = 7777;
  static final int LAST = 7799;

  private PortPicker() {}

  public static int pick() {
    for (int port = FIRST; port <= LAST; port++) {
      if (isFree(port)) {
        return port;
      }
    }
    throw new IllegalStateException(
        "Ports "
            + FIRST
            + "-"
            + LAST
            + " are all in use. Close other devlab windows or apps using them.");
  }

  static boolean isFree(int port) {
    try (ServerSocket s = new ServerSocket()) {
      s.setReuseAddress(false);
      s.bind(new InetSocketAddress(InetAddress.getByAddress(new byte[] {127, 0, 0, 1}), port));
      return true;
    } catch (IOException e) {
      return false;
    }
  }
}
