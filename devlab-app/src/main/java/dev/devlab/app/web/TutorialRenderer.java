package dev.devlab.app.web;

import dev.devlab.core.labs.Tutorial;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import org.commonmark.node.Document;
import org.commonmark.node.FencedCodeBlock;
import org.commonmark.node.Node;
import org.commonmark.parser.Parser;
import org.commonmark.renderer.NodeRenderer;
import org.commonmark.renderer.html.HtmlRenderer;
import org.commonmark.renderer.html.HtmlWriter;
import org.springframework.stereotype.Component;

/**
 * Renders a lab's {@code TUTORIAL.md} as step cards (project.md 6.7, D18): {@code run} blocks get a
 * Run button, {@code quiz} blocks become clickable options. Same safety as {@link
 * MarkdownRenderer}: raw HTML is escaped, unsafe link schemes removed, and every value goes through
 * {@link HtmlWriter}, which escapes text and attributes. A malformed block (lint catches those) is
 * shown as plain code rather than failing the page.
 */
@Component
public class TutorialRenderer {

  /** One step card: heading and body as HTML. */
  public record StepView(String titleHtml, String html) {}

  /** The rendered tutorial: intro (shown above the first step, may be empty), steps, minutes. */
  public record TutorialView(String introHtml, List<StepView> steps, int minutes) {}

  /** Button text, from the UI language. */
  public record Labels(String run) {}

  static final int WORDS_PER_MINUTE = 150;

  private final Parser parser = MarkdownRenderer.parser().build();
  // Titles and quiz options are one line of text: no block syntax, so "1. Basics" stays text and
  // "# comment" doesn't become a heading inside a button.
  private final Parser lineParser = MarkdownRenderer.parser().enabledBlockTypes(Set.of()).build();
  private final HtmlRenderer plain = MarkdownRenderer.safeHtml().build();

  /** The tutorial as step cards, or null when it has no steps (no {@code ## } heading). */
  public TutorialView render(String markdown, Labels labels) {
    Tutorial tutorial = Tutorial.parse(markdown);
    if (tutorial.steps().isEmpty()) {
      return null;
    }
    HtmlRenderer renderer =
        MarkdownRenderer.safeHtml()
            .nodeRendererFactory(context -> new Blocks(context.getWriter(), labels))
            .build();
    List<StepView> steps = new ArrayList<>();
    for (Tutorial.Step step : tutorial.steps()) {
      steps.add(
          new StepView(lineHtml(step.title()), renderer.render(parser.parse(step.markdown()))));
    }
    String intro = renderer.render(parser.parse(tutorial.intro()));
    return new TutorialView(intro, List.copyOf(steps), minutes(markdown));
  }

  static int minutes(String markdown) {
    String text = markdown.strip();
    int words = text.isEmpty() ? 0 : text.split("\\s+").length;
    return Math.max(1, (words + WORDS_PER_MINUTE - 1) / WORDS_PER_MINUTE);
  }

  /** One line of Markdown (a heading or quiz option) as HTML without the paragraph around it. */
  private String lineHtml(String text) {
    String html = plain.render(lineParser.parse(text)).strip();
    if (html.startsWith("<p>") && html.endsWith("</p>")) {
      html = html.substring(3, html.length() - 4);
    }
    return html;
  }

  private String blockHtml(String markdown) {
    return plain.render(parser.parse(markdown));
  }

  /** Renders fenced code blocks: {@code run} and {@code quiz} specially, others as plain code. */
  private final class Blocks implements NodeRenderer {

    private final HtmlWriter html;
    private final Labels labels;

    Blocks(HtmlWriter html, Labels labels) {
      this.html = html;
      this.labels = labels;
    }

    @Override
    public Set<Class<? extends Node>> getNodeTypes() {
      return Set.of(FencedCodeBlock.class);
    }

    @Override
    public void render(Node node) {
      FencedCodeBlock block = (FencedCodeBlock) node;
      String info = block.getInfo() == null ? "" : block.getInfo().strip();
      String kind = info.isEmpty() ? "" : info.split("\\s+")[0].toLowerCase(Locale.ROOT);
      // Only top-level blocks become buttons; inside a list or quote they stay code (lint warns).
      boolean topLevel = block.getParent() instanceof Document;
      try {
        if (topLevel && Tutorial.RUN.equals(kind)) {
          run(Tutorial.parseRun(block.getLiteral()));
          return;
        }
        if (topLevel && Tutorial.QUIZ.equals(kind)) {
          quiz(Tutorial.parseQuiz(block.getLiteral()));
          return;
        }
      } catch (IllegalArgumentException malformed) {
        // Shown as plain code below; devlab lint reports it.
      }
      code(block.getLiteral(), kind);
    }

    private void run(String command) {
      html.line();
      html.tag("div", attrs("class", "run-block"));
      html.tag("pre");
      html.tag("code");
      html.text(command);
      html.tag("/code");
      html.tag("/pre");
      html.tag(
          "button", attrs("type", "button", "class", "small primary run-btn", "data-run", command));
      html.text(labels.run());
      html.tag("/button");
      html.tag("span", attrs("class", "run-note small muted", "aria-live", "polite"));
      html.tag("/span");
      html.tag("/div");
      html.line();
    }

    private void quiz(Tutorial.Quiz quiz) {
      html.line();
      html.tag("div", attrs("class", "quiz", "role", "group"));
      html.tag("div", attrs("class", "quiz-q"));
      html.raw(blockHtml(quiz.question()));
      html.tag("/div");
      html.tag("div", attrs("class", "quiz-options"));
      for (Tutorial.Option option : quiz.options()) {
        html.tag(
            "button",
            attrs(
                "type",
                "button",
                "class",
                "quiz-option",
                "data-correct",
                Boolean.toString(option.correct())));
        html.raw(lineHtml(option.text()));
        html.tag("/button");
      }
      html.tag("/div");
      html.tag("p", attrs("class", "quiz-feedback", "aria-live", "polite"));
      html.tag("/p");
      if (!quiz.why().isEmpty()) {
        html.tag("div", attrs("class", "quiz-why", "hidden", ""));
        html.raw(blockHtml(quiz.why()));
        html.tag("/div");
      }
      html.tag("/div");
      html.line();
    }

    private void code(String literal, String language) {
      html.line();
      html.tag("pre");
      html.tag("code", language.isEmpty() ? Map.of() : attrs("class", "language-" + language));
      html.text(literal);
      html.tag("/code");
      html.tag("/pre");
      html.line();
    }
  }

  private static Map<String, String> attrs(String... keyValues) {
    Map<String, String> map = new LinkedHashMap<>();
    for (int i = 0; i < keyValues.length; i += 2) {
      map.put(keyValues[i], keyValues[i + 1]);
    }
    return map;
  }
}
