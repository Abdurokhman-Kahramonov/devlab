package dev.devlab.core.instance;

import java.awt.Desktop;
import java.net.URI;

/** Opens the learner's browser. Where that isn't possible (no desktop), the URL is printed. */
public final class Browser {

  private Browser() {}

  /**
   * Prints to the console only (never to the log file): the URL carries the session token, which
   * must not end up in logs (project.md 9.4).
   */
  public static void open(URI uri) {
    boolean opened = false;
    try {
      if (Desktop.isDesktopSupported() && Desktop.getDesktop().isSupported(Desktop.Action.BROWSE)) {
        Desktop.getDesktop().browse(uri);
        opened = true;
      }
    } catch (Exception e) {
      // fall through to printing the URL
    }
    System.out.println(
        opened
            ? "devlab opened in your browser. If it didn't, open: " + uri
            : "Open this address in your browser: " + uri);
  }
}
