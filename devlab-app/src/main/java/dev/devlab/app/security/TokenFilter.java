package dev.devlab.app.security;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.Cookie;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.List;
import org.springframework.http.HttpHeaders;
import org.springframework.http.ResponseCookie;
import org.springframework.web.filter.OncePerRequestFilter;
import org.springframework.web.util.UriComponentsBuilder;

/**
 * Every request needs the session cookie, except static assets (project.md 9.4). The browser gets
 * the cookie by opening {@code /?token=<login code>}: the single-use code (see {@link
 * SessionToken}) is swapped for an {@code HttpOnly}, {@code SameSite=Strict} cookie and removed
 * from the address bar by a redirect. The CLI sends {@code Authorization: Bearer <master token>},
 * accepted on {@code /api/**} only.
 */
public class TokenFilter extends OncePerRequestFilter {

  static final List<String> PUBLIC_PREFIXES = List.of("/css/", "/js/", "/vendor/", "/favicon.ico");

  private final SessionToken token;

  public TokenFilter(SessionToken token) {
    this.token = token;
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    // The servlet path is decoded and normalized by the container ("/css/%2e%2e/x" -> "/x"), so the
    // public-path and /api/ checks see the path that will actually be served.
    String path = servletPath(request);
    String fromUrl = request.getParameter(SessionToken.QUERY_PARAM);
    if (fromUrl != null && "GET".equals(request.getMethod())) {
      if (!token.redeemLoginCode(fromUrl)) {
        reject(response);
        return;
      }
      ResponseCookie cookie =
          ResponseCookie.from(SessionToken.COOKIE, token.cookieValue())
              .httpOnly(true)
              .sameSite("Strict")
              .path("/")
              .build();
      response.addHeader(HttpHeaders.SET_COOKIE, cookie.toString());
      String clean =
          // A single leading slash: "//host/..." would be read as another site.
          UriComponentsBuilder.fromPath("/" + path.replaceFirst("^/+", ""))
              .query(request.getQueryString())
              .replaceQueryParam(SessionToken.QUERY_PARAM)
              .build()
              .toUriString();
      response.setStatus(HttpServletResponse.SC_SEE_OTHER);
      response.setHeader(HttpHeaders.LOCATION, clean);
      response.setHeader(HttpHeaders.CACHE_CONTROL, "no-store");
      response.setHeader("Referrer-Policy", "no-referrer");
      return;
    }
    // /api/** is for the CLI and takes only the master token; the browser never calls it, so a
    // leaked cookie can't be turned into the master token's powers there.
    boolean api = path.startsWith("/api/");
    if (isPublic(path) || (!api && hasValidCookie(request)) || hasValidBearer(request, path)) {
      chain.doFilter(request, response);
      return;
    }
    reject(response);
  }

  static String servletPath(HttpServletRequest request) {
    String path =
        request.getServletPath() + (request.getPathInfo() == null ? "" : request.getPathInfo());
    return path.isEmpty() ? "/" : path;
  }

  static boolean isPublic(String path) {
    return PUBLIC_PREFIXES.stream().anyMatch(path::startsWith) && !path.contains("..");
  }

  private boolean hasValidCookie(HttpServletRequest request) {
    Cookie[] cookies = request.getCookies();
    if (cookies == null) {
      return false;
    }
    for (Cookie c : cookies) {
      if (SessionToken.COOKIE.equals(c.getName()) && token.matchesCookie(c.getValue())) {
        return true;
      }
    }
    return false;
  }

  boolean hasValidBearer(HttpServletRequest request, String path) {
    String auth = request.getHeader(HttpHeaders.AUTHORIZATION);
    return path.startsWith("/api/")
        && auth != null
        && auth.startsWith("Bearer ")
        && token.matches(auth.substring(7).trim());
  }

  private static void reject(HttpServletResponse response) throws IOException {
    Responses.reject(
        response,
        HttpServletResponse.SC_UNAUTHORIZED,
        "Please open devlab from its app",
        "This page needs a session. Start devlab from its app icon (or run <code>devlab ui</code>); it opens the right link for you.");
  }
}
