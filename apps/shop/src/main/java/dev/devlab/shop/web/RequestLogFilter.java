package dev.devlab.shop.web;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.UUID;
import java.util.regex.Pattern;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.slf4j.MDC;
import org.slf4j.event.Level;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * One log line per request, and a request id on every line that is logged while it runs (decision
 * D54). The id comes from the proxy in front ({@code X-Request-Id}) or is made here, and goes back
 * to the client in the same header, so a customer can name it. {@code /actuator/**} is left out:
 * probes and metrics would drown everything else. The id is a JSON field: {@code LOG_FORMAT=plain}
 * shows the line without it.
 */
class RequestLogFilter extends OncePerRequestFilter {

  static final String HEADER = "X-Request-Id";
  static final String KEY = "requestId";

  private static final Logger log = LoggerFactory.getLogger("dev.devlab.shop.requests");

  /** What we take from outside: anything else could forge log lines or fill the disk. */
  private static final Pattern SAFE_ID = Pattern.compile("[A-Za-z0-9._-]{1,64}");

  @Override
  protected boolean shouldNotFilter(HttpServletRequest request) {
    return request.getRequestURI().startsWith("/actuator");
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    String id = requestId(request);
    response.setHeader(HEADER, id);
    long start = System.nanoTime();
    Throwable failure = null;
    try (MDC.MDCCloseable ignored = MDC.putCloseable(KEY, id)) {
      try {
        chain.doFilter(request, response);
      } catch (ServletException | IOException | RuntimeException | Error e) {
        failure = e;
        throw e;
      } finally {
        line(request, response, failure, (System.nanoTime() - start) / 1_000_000);
      }
    }
  }

  private static void line(
      HttpServletRequest request, HttpServletResponse response, Throwable failure, long millis) {
    // The server answers an exception with 500, but only after this filter.
    int status = failure == null ? response.getStatus() : 500;
    log.atLevel(status >= 500 ? Level.ERROR : Level.INFO)
        .setCause(failure)
        .addKeyValue("method", request.getMethod())
        .addKeyValue("path", request.getRequestURI())
        .addKeyValue("status", status)
        .addKeyValue("durationMs", millis)
        .log("{} {} {} {} ms", request.getMethod(), request.getRequestURI(), status, millis);
  }

  private static String requestId(HttpServletRequest request) {
    String given = request.getHeader(HEADER);
    return given != null && SAFE_ID.matcher(given).matches()
        ? given
        : UUID.randomUUID().toString().replace("-", "");
  }
}
