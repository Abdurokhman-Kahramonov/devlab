package dev.devlab.cli;

import java.util.regex.Pattern;

/**
 * Text from the app (VM output in job logs and checks, lab content) before it reaches the learner's
 * terminal: control characters other than newline and tab are removed, so escape sequences can't
 * rewrite the screen, set the clipboard (OSC 52) or fake links.
 */
final class TerminalText {

  /** C0 and C1 control characters (Unicode category Cc), except \n and \t. */
  private static final Pattern CONTROL = Pattern.compile("[\\p{Cc}&&[^\\n\\t]]");

  private TerminalText() {}

  static String safe(String text) {
    return text == null ? "" : CONTROL.matcher(text).replaceAll("");
  }
}
