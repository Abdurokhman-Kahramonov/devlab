package dev.devlab.app.web;

import java.util.List;
import org.commonmark.Extension;
import org.commonmark.ext.gfm.tables.TablesExtension;
import org.commonmark.parser.Parser;
import org.commonmark.renderer.html.HtmlNodeRendererFactory;
import org.commonmark.renderer.html.HtmlRenderer;
import org.springframework.stereotype.Component;

/**
 * Renders lab Markdown to HTML. Lab content comes from contributors, so raw HTML in Markdown is
 * escaped (shown as text) and unsafe link schemes like {@code javascript:} are removed. {@link
 * TutorialRenderer} builds on the same settings, so hardening here covers tutorials too.
 */
@Component
public class MarkdownRenderer {

  static final List<Extension> EXTENSIONS = List.of(TablesExtension.create());

  private final Parser parser = parser().build();
  private final HtmlRenderer renderer = safeHtml().build();

  public String toHtml(String markdown) {
    return renderer.render(parser.parse(markdown == null ? "" : markdown));
  }

  static Parser.Builder parser() {
    return Parser.builder().extensions(EXTENSIONS);
  }

  /** The only way lab Markdown becomes HTML: raw HTML escaped, unsafe URLs removed. */
  static HtmlRenderer.Builder safeHtml() {
    return safeHtml(null);
  }

  /**
   * As above, with renderers of our own that take precedence over the extensions' (commonmark uses
   * the first factory registered for a node type, so ours must come before {@code extensions}).
   */
  static HtmlRenderer.Builder safeHtml(HtmlNodeRendererFactory first) {
    HtmlRenderer.Builder builder = HtmlRenderer.builder();
    if (first != null) {
      builder.nodeRendererFactory(first);
    }
    return builder.extensions(EXTENSIONS).escapeHtml(true).sanitizeUrls(true);
  }
}
