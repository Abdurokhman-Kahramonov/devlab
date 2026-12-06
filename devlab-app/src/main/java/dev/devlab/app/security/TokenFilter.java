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
 * the cookie once, by opening {@code /?token=...}: the token is swapped for an {@code HttpOnly},
 * {@code SameSite=Strict} cookie and the token is removed from the address bar by a redirect. The
 * CLI sends {@code Authorization: Bearer <token>}, accepted on {@code /api/**} only.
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
    String path = request.getRequestURI();
    String fromUrl = request.getParameter(SessionToken.QUERY_PARAM);
    if (fromUrl != null && "GET".equals(request.getMethod())) {
      if (!token.matches(fromUrl)) {
        reject(response);
        return;
      }
      ResponseCookie cookie =
          ResponseCookie.from(SessionToken.COOKIE, token.value())
              .httpOnly(true)
              .sameSite("Strict")
              .path("/")
              .build();
      response.addHeader(HttpHeaders.SET_COOKIE, cookie.toString());
      String clean =
          UriComponentsBuilder.fromPath(path)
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
    if (isPublic(path) || hasValidCookie(request) || hasValidBearer(request, path)) {
      chain.doFilter(request, response);
      return;
    }
    reject(response);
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
      if (SessionToken.COOKIE.equals(c.getName()) && token.matches(c.getValue())) {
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
