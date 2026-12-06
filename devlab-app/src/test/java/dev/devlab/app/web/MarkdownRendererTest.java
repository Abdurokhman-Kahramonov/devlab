package dev.devlab.app.web;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

class MarkdownRendererTest {

  final MarkdownRenderer md = new MarkdownRenderer();

  @Test
  void rawHtml_isEscaped() {
    assertThat(md.toHtml("hi <script>alert(1)</script> <img src=x onerror=alert(1)>"))
        .doesNotContain("<script")
        .doesNotContain("<img")
        .contains("&lt;script&gt;");
  }

  @Test
  void javascriptLinks_areRemoved() {
    assertThat(md.toHtml("[x](javascript:alert(1))")).doesNotContain("javascript:");
  }

  @Test
  void normalMarkdown_andTables_render() {
    String html =
        md.toHtml("# T\n\n`code` **b** [ok](https://example.com)\n\n| a |\n|---|\n| 1 |\n");

    assertThat(html)
        .contains("<h1>T</h1>")
        .contains("<code>code</code>")
        .contains("href=\"https://example.com\"")
        .contains("<table>");
  }

  @Test
  void null_isEmpty() {
    assertThat(md.toHtml(null)).isEmpty();
  }
}
