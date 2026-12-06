package dev.devlab.app.security;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.Set;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * State-changing requests must come from devlab's own pages (Origin, or Referer when a browser
 * omits Origin), which blocks cross-site request forgery even if a cookie were somehow sent. The
 * CLI sends no Origin; it is accepted only with the Bearer token.
 */
public class OriginFilter extends OncePerRequestFilter {

  static final Set<String> SAFE_METHODS = Set.of("GET", "HEAD", "OPTIONS");

  private final TokenFilter tokens;

  public OriginFilter(TokenFilter tokens) {
    this.tokens = tokens;
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    if (!SAFE_METHODS.contains(request.getMethod())) {
      int port = request.getLocalPort();
      String origin = request.getHeader("Origin");
      String referer = request.getHeader("Referer");
      boolean ok;
      if (origin != null) {
        ok = LocalOrigins.isAllowedOrigin(origin, port);
      } else if (referer != null) {
        ok = LocalOrigins.isAllowedOrigin(referer, port);
      } else {
        ok = tokens.hasValidBearer(request, TokenFilter.servletPath(request));
      }
      if (!ok) {
        Responses.reject(
            response,
            HttpServletResponse.SC_FORBIDDEN,
            "Blocked",
            "This request did not come from devlab's own page.");
        return;
      }
    }
    chain.doFilter(request, response);
  }
}
