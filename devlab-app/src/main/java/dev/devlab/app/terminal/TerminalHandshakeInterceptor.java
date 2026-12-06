package dev.devlab.app.terminal;

import dev.devlab.app.security.SessionToken;
import java.util.List;
import java.util.Map;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.server.ServerHttpRequest;
import org.springframework.http.server.ServerHttpResponse;
import org.springframework.web.socket.WebSocketHandler;
import org.springframework.web.socket.server.HandshakeInterceptor;

/**
 * WebSocket handshakes are GET requests, so the Origin filter doesn't cover them: a foreign site
 * could otherwise open a terminal with the learner's cookie (cross-site WebSocket hijacking).
 * Requires the session cookie and an Origin of this server.
 */
public class TerminalHandshakeInterceptor implements HandshakeInterceptor {

  private final SessionToken token;

  public TerminalHandshakeInterceptor(SessionToken token) {
    this.token = token;
  }

  @Override
  public boolean beforeHandshake(
      ServerHttpRequest request,
      ServerHttpResponse response,
      WebSocketHandler handler,
      Map<String, Object> attributes) {
    int port = request.getLocalAddress().getPort();
    String origin = request.getHeaders().getOrigin();
    boolean originOk =
        origin != null
            && (origin.equals("http://127.0.0.1:" + port)
                || origin.equals("http://localhost:" + port));
    if (originOk && hasCookie(request.getHeaders().getOrEmpty(HttpHeaders.COOKIE))) {
      return true;
    }
    response.setStatusCode(HttpStatus.FORBIDDEN);
    return false;
  }

  private boolean hasCookie(List<String> cookieHeaders) {
    for (String header : cookieHeaders) {
      for (String part : header.split(";")) {
        String p = part.trim();
        if (p.startsWith(SessionToken.COOKIE + "=")
            && token.matchesCookie(p.substring(SessionToken.COOKIE.length() + 1))) {
          return true;
        }
      }
    }
    return false;
  }

  @Override
  public void afterHandshake(
      ServerHttpRequest request,
      ServerHttpResponse response,
      WebSocketHandler handler,
      Exception exception) {}
}
