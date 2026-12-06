package dev.devlab.app.web;

import java.util.List;
import org.commonmark.Extension;
import org.commonmark.ext.gfm.tables.TablesExtension;
import org.commonmark.parser.Parser;
import org.commonmark.renderer.html.HtmlRenderer;
import org.springframework.stereotype.Component;

/**
 * Renders lab Markdown to HTML. Lab content comes from contributors, so raw HTML in Markdown is
 * escaped (shown as text) and unsafe link schemes like {@code javascript:} are removed.
 */
@Component
public class MarkdownRenderer {

  private final List<Extension> extensions = List.of(TablesExtension.create());
  private final Parser parser = Parser.builder().extensions(extensions).build();
  private final HtmlRenderer renderer =
      HtmlRenderer.builder().extensions(extensions).escapeHtml(true).sanitizeUrls(true).build();

  public String toHtml(String markdown) {
    return renderer.render(parser.parse(markdown == null ? "" : markdown));
  }
}
