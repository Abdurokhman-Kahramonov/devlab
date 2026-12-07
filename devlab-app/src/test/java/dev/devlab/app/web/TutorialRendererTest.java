package dev.devlab.app.web;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class TutorialRendererTest {

  private final TutorialRenderer renderer = new TutorialRenderer();
  private final TutorialRenderer.Labels labels = new TutorialRenderer.Labels("Run it");

  @Test
  void stepsGetTitles_andTheIntroIsSeparate() {
    TutorialRenderer.TutorialView view =
        renderer.render("Welcome.\n\n## Where am I? `pwd`\nOne.\n\n## Two\nSecond.\n", labels);

    assertThat(view.introHtml()).isEqualTo("<p>Welcome.</p>\n");
    assertThat(view.steps()).hasSize(2);
    assertThat(view.steps().get(0).titleHtml()).isEqualTo("Where am I? <code>pwd</code>");
    assertThat(view.steps().get(0).html()).isEqualTo("<p>One.</p>\n");
    assertThat(view.steps().get(1).html()).isEqualTo("<p>Second.</p>\n");
    assertThat(view.minutes()).isEqualTo(1);
  }

  @Test
  void titlesAndOptions_areOneLineOfText_notBlocks() {
    TutorialRenderer.TutorialView view =
        renderer.render(
            "## 2. Moving around\n```quiz\nWhat does # do?\n- [x] # starts a comment\n"
                + "- [ ] > overwrites\n- [ ] 1. nothing\n```\n",
            labels);

    assertThat(view.steps().getFirst().titleHtml()).isEqualTo("2. Moving around");
    assertThat(view.steps().getFirst().html())
        .contains("data-correct=\"true\"># starts a comment</button>")
        .contains("data-correct=\"false\">&gt; overwrites</button>")
        .contains("data-correct=\"false\">1. nothing</button>")
        .doesNotContain("<h1>", "<blockquote>", "<ol");
  }

  @Test
  void runAndQuizInsideAList_stayPlainCode() {
    String html =
        renderer
            .render("## S\n1. Try:\n    ```run\n    pwd\n    ```\n", labels)
            .steps()
            .getFirst()
            .html();

    assertThat(html).contains("<code class=\"language-run\">pwd").doesNotContain("run-btn");
  }

  @Test
  void noSteps_meansNoTutorial() {
    assertThat(renderer.render("Just an intro.\n", labels)).isNull();
  }

  @Test
  void runBlock_becomesAButtonCarryingTheCommand() {
    String html =
        renderer.render("## S\n```run\nls -l /var/log\n```\n", labels).steps().getFirst().html();

    assertThat(html)
        .contains("<pre><code>ls -l /var/log</code></pre>")
        .contains(
            "<button type=\"button\" class=\"small primary run-btn\" data-run=\"ls -l /var/log\">Run it</button>");
  }

  @Test
  void runBlock_commandIsEscapedInTextAndAttribute() {
    String html =
        renderer
            .render("## S\n```run\necho \"<b>x</b>\" > '&f'\n```\n", labels)
            .steps()
            .getFirst()
            .html();

    assertThat(html)
        .contains("<code>echo &quot;&lt;b&gt;x&lt;/b&gt;&quot; &gt; '&amp;f'</code>")
        .contains("data-run=\"echo &quot;&lt;b&gt;x&lt;/b&gt;&quot; &gt; '&amp;f'\"")
        .doesNotContain("<b>");
  }

  @Test
  void quizBlock_becomesOptionButtonsWithAHiddenWhy() {
    String html =
        renderer
            .render(
                "## S\n```quiz\nWhat is `~`?\n- [x] Home\n- [ ] Root\n> Short for /home/you.\n```\n",
                labels)
            .steps()
            .getFirst()
            .html();

    assertThat(html)
        .contains("<div class=\"quiz-q\"><p>What is <code>~</code>?</p>")
        .contains("class=\"quiz-option\" data-correct=\"true\">Home</button>")
        .contains("class=\"quiz-option\" data-correct=\"false\">Root</button>")
        .contains("<div class=\"quiz-why\" hidden=\"\"><p>Short for /home/you.</p>");
  }

  @Test
  void twoColumnTable_becomesADefinitionList_widerOnesStayTables() {
    String html =
        renderer
            .render(
                "## Commands\n| Command | What it does |\n|---|---|\n| `pwd` | Shows <b>where</b> |\n"
                    + "| `ls` | Lists [x](javascript:alert(1)) |\n\n"
                    + "| A | B | C |\n|---|---|---|\n| 1 | 2 | 3 |\n",
                labels)
            .steps()
            .getFirst()
            .html();

    assertThat(html)
        .contains(
            "<dl class=\"commands\"><div><dt><code>pwd</code></dt><dd>Shows &lt;b&gt;where&lt;/b&gt;</dd></div>")
        .doesNotContain("What it does")
        .doesNotContain("javascript:")
        .contains("<table><thead><tr><th>A</th><th>B</th><th>C</th></tr></thead>")
        .contains("<tbody><tr><td>1</td><td>2</td><td>3</td></tr></tbody></table>");
  }

  @Test
  void rawHtmlInTheTutorial_isEscaped() {
    String html =
        renderer
            .render(
                "## <img src=x onerror=alert(1)>\n<script>alert(1)</script>\n"
                    + "```quiz\n<i>Q</i>?\n- [x] <b>a</b>\n- [ ] [b](javascript:alert(1))\n```\n",
                labels)
            .steps()
            .getFirst()
            .toString();

    assertThat(html).doesNotContain("<img", "<script", "<i>", "<b>", "javascript:");
  }

  @Test
  void malformedBlocks_showAsPlainCode() {
    String html =
        renderer
            .render("## S\n```run\nls\npwd\n```\n```quiz\nQ?\n- [ ] a\n```\n", labels)
            .steps()
            .getFirst()
            .html();

    assertThat(html)
        .contains("<pre><code class=\"language-run\">ls\npwd\n</code></pre>")
        .contains("<pre><code class=\"language-quiz\">")
        .doesNotContain("run-btn", "quiz-option");
  }

  @Test
  void readingTime_isWordsOver150_roundedUp() {
    assertThat(TutorialRenderer.minutes("")).isEqualTo(1);
    assertThat(TutorialRenderer.minutes("word ".repeat(150))).isEqualTo(1);
    assertThat(TutorialRenderer.minutes("word ".repeat(151))).isEqualTo(2);
  }
}
