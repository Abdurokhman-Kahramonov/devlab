package dev.devlab.app.security;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Rejects requests whose {@code Host} isn't {@code 127.0.0.1:<port>} or {@code localhost:<port>}.
 * This blocks DNS rebinding: a malicious site that points its own domain at 127.0.0.1 still sends
 * its domain in the Host header.
 */
public class HostHeaderFilter extends OncePerRequestFilter {

  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    if (!LocalOrigins.isAllowedHost(request.getHeader("Host"), request.getLocalPort())) {
      Responses.reject(
          response,
          421,
          "Wrong address",
          "Open devlab at http://127.0.0.1:" + request.getLocalPort() + "/");
      return;
    }
    chain.doFilter(request, response);
  }
}
