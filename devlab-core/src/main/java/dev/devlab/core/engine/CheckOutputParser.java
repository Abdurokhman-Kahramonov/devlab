package dev.devlab.core.engine;

import dev.devlab.core.model.CheckItem;
import dev.devlab.core.model.CheckStatus;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Parses {@code check.sh} output (project.md 6.3): lines starting with {@code PASS}, {@code FAIL}
 * or {@code INFO} become items; everything else is ignored here (it stays in the job log).
 */
public final class CheckOutputParser {

  static final int MAX_ITEMS = 200;
  static final int MAX_MESSAGE = 500;
  private static final Pattern LINE = Pattern.compile("^(PASS|FAIL|INFO)(?:[ \\t]+(.*))?$");

  public List<CheckItem> parse(String output) {
    List<CheckItem> items = new ArrayList<>();
    if (output == null) {
      return items;
    }
    for (String raw : output.split("\\R")) {
      Matcher m = LINE.matcher(raw.strip());
      if (!m.matches()) {
        continue;
      }
      String msg =
          m.group(2) == null || m.group(2).isBlank() ? "(no description)" : m.group(2).strip();
      if (msg.length() > MAX_MESSAGE) {
        msg = msg.substring(0, MAX_MESSAGE) + "...";
      }
      items.add(new CheckItem(CheckStatus.valueOf(m.group(1)), msg.replaceAll("\\p{Cntrl}", "")));
      if (items.size() == MAX_ITEMS) {
        break;
      }
    }
    return items;
  }
}
