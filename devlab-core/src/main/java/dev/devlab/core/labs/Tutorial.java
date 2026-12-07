package dev.devlab.core.labs;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * A lab's {@code TUTORIAL.md} split into steps (project.md 6.7, D18). Each {@code ## } heading
 * outside a code block starts a step; text before the first one is the intro. The step bodies stay
 * Markdown: the app renders them, with {@code run} and {@code quiz} blocks as buttons. Pure text
 * parsing, shared by {@code devlab lint} and the app.
 */
public record Tutorial(String intro, List<Step> steps) {

  /** One card on screen: the heading text (Markdown inline) and the body (Markdown). */
  public record Step(String title, String markdown) {}

  /** A {@code quiz} block: question (Markdown), options, and the optional "why" shown after. */
  public record Quiz(String question, List<Option> options, String why) {}

  public record Option(String text, boolean correct) {}

  public static final String RUN = "run";
  public static final String QUIZ = "quiz";
  static final int MIN_OPTIONS = 2;
  static final int MAX_OPTIONS = 5;

  private static final Pattern FENCE = Pattern.compile("^ {0,3}(`{3,}|~{3,})\\s*([^`\\s]*).*$");
  private static final Pattern OPTION = Pattern.compile("^\\s*[-*] \\[([ xX])\\]\\s+(.+)$");
  private static final Pattern WHY = Pattern.compile("^\\s*>\\s?(.*)$");
  // Every control and format character, tab included: in a terminal Tab means "complete this".
  private static final Pattern HIDDEN = Pattern.compile("[\\p{Cc}\\p{Cf}]");
  private static final String BOM = String.valueOf((char) 0xFEFF);
  private static final Pattern NESTED =
      Pattern.compile("^(?:\\s|>|[-*+]\\s|\\d+[.)]\\s)+(?:`{3,}|~{3,})\\s*(?i:run|quiz)\\b");

  public static Tutorial parse(String markdown) {
    StringBuilder intro = new StringBuilder();
    List<Step> steps = new ArrayList<>();
    String title = null;
    StringBuilder body = intro;
    String fence = null;
    for (String line : lines(markdown)) {
      if (fence == null && line.startsWith("## ")) {
        if (title != null) {
          steps.add(new Step(title, body.toString().strip()));
        }
        title = line.substring(3).strip();
        body = new StringBuilder();
        continue;
      }
      fence = nextFence(fence, line);
      body.append(line).append('\n');
    }
    if (title != null) {
      steps.add(new Step(title, body.toString().strip()));
    }
    return new Tutorial(intro.toString().strip(), List.copyOf(steps));
  }

  /** Parses the inside of a {@code quiz} block; throws with a readable message if malformed. */
  public static Quiz parseQuiz(String block) {
    StringBuilder question = new StringBuilder();
    List<Option> options = new ArrayList<>();
    StringBuilder why = new StringBuilder();
    for (String line : lines(block)) {
      Matcher option = OPTION.matcher(line);
      Matcher whyLine = WHY.matcher(line);
      if (option.matches()) {
        if (!why.isEmpty()) {
          throw new IllegalArgumentException("quiz: options must come before the '>' line");
        }
        options.add(new Option(option.group(2).strip(), !option.group(1).isBlank()));
      } else if (whyLine.matches()) {
        why.append(whyLine.group(1)).append('\n');
      } else if (!line.isBlank()) {
        if (!options.isEmpty()) {
          throw new IllegalArgumentException(
              "quiz: unexpected line after the options: " + line.strip());
        }
        question.append(line).append('\n');
      }
    }
    if (question.isEmpty()) {
      throw new IllegalArgumentException("quiz: the question is missing");
    }
    if (options.size() < MIN_OPTIONS || options.size() > MAX_OPTIONS) {
      throw new IllegalArgumentException(
          "quiz: needs " + MIN_OPTIONS + "-" + MAX_OPTIONS + " options, has " + options.size());
    }
    long right = options.stream().filter(Option::correct).count();
    if (right != 1) {
      throw new IllegalArgumentException("quiz: exactly one option must be [x], found " + right);
    }
    return new Quiz(question.toString().strip(), List.copyOf(options), why.toString().strip());
  }

  /** The command of a {@code run} block; throws unless it is exactly one non-empty line. */
  public static String parseRun(String block) {
    List<String> lines = lines(block).stream().filter(l -> !l.isBlank()).toList();
    if (lines.size() != 1) {
      throw new IllegalArgumentException(
          "run: needs exactly one command line, has " + lines.size());
    }
    String command = lines.get(0).strip();
    if (HIDDEN.matcher(command).find()) {
      // Control keys (e.g. Ctrl-O runs the line) or bidi marks would make the button run something
      // other than what the learner and the reviewer see.
      throw new IllegalArgumentException(
          "run: contains invisible control or formatting characters");
    }
    return command;
  }

  /** Everything wrong with a tutorial, as "line N: message" texts; empty when it is fine. */
  public static List<String> problems(String markdown) {
    List<String> problems = new ArrayList<>();
    if (parse(markdown).steps().isEmpty()) {
      problems.add("needs at least one step (a '## ' heading)");
    }
    List<String> lines = lines(markdown);
    String fence = null;
    String kind = null;
    int start = 0;
    StringBuilder block = new StringBuilder();
    for (int i = 0; i < lines.size(); i++) {
      String line = lines.get(i);
      String next = nextFence(fence, line);
      if (fence == null && NESTED.matcher(line).find()) {
        // The app only turns top-level blocks into buttons; inside a list or quote it's plain code.
        problems.add(
            "line "
                + (i + 1)
                + ": run and quiz blocks must start at the beginning of the line"
                + " (not indented, not inside a list or quote)");
      }
      if (fence == null && next != null) {
        Matcher m = FENCE.matcher(line);
        kind = m.matches() ? m.group(2).toLowerCase(Locale.ROOT) : "";
        start = i + 1;
        block.setLength(0);
      } else if (fence != null && next == null) {
        check(kind, block.toString(), start, problems);
      } else if (fence != null) {
        block.append(line).append('\n');
      }
      fence = next;
    }
    if (fence != null) {
      problems.add("line " + start + ": code block is never closed");
    }
    return problems;
  }

  private static void check(String kind, String block, int line, List<String> problems) {
    try {
      if (RUN.equals(kind)) {
        parseRun(block);
      } else if (QUIZ.equals(kind)) {
        parseQuiz(block);
      }
    } catch (IllegalArgumentException e) {
      problems.add("line " + line + ": " + e.getMessage());
    }
  }

  /**
   * The open fence after this line: null outside a code block, else the fence that opened it. A
   * block closes on a line of the same character, at least as long, with nothing after it.
   */
  private static String nextFence(String open, String line) {
    Matcher m = FENCE.matcher(line);
    if (!m.matches()) {
      return open;
    }
    String marker = m.group(1);
    if (open == null) {
      return marker;
    }
    boolean closes =
        marker.charAt(0) == open.charAt(0)
            && marker.length() >= open.length()
            && line.strip().equals(marker);
    return closes ? null : open;
  }

  private static List<String> lines(String text) {
    if (text == null) {
      return List.of();
    }
    // A byte order mark (Windows Notepad adds one) would hide the first "## " heading.
    String clean = text.startsWith(BOM) ? text.substring(1) : text;
    return clean.replace("\r\n", "\n").lines().toList();
  }
}
