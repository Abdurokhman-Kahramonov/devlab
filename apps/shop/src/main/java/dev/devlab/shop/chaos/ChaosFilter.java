package dev.devlab.shop.chaos;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * Applies {@code slow} and {@code errors} to every request except {@code /chaos/**} (so a lab can
 * always switch chaos off) and {@code /actuator/**} (so probes and metrics keep telling the truth
 * about the process).
 */
class ChaosFilter extends OncePerRequestFilter {

  private final ChaosState state;

  ChaosFilter(ChaosState state) {
    this.state = state;
  }

  @Override
  protected boolean shouldNotFilter(HttpServletRequest request) {
    String path = request.getRequestURI();
    return path.startsWith("/chaos") || path.startsWith("/actuator");
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    int ms = state.slowMs();
    if (ms > 0) {
      try {
        Thread.sleep(ms);
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
      }
    }
    if (state.shouldFail()) {
      response.setStatus(HttpServletResponse.SC_INTERNAL_SERVER_ERROR);
      response.setContentType("application/problem+json");
      response
          .getWriter()
          .write(
              "{\"title\":\"Internal Server Error\",\"status\":500,"
                  + "\"detail\":\"chaos: injected error\"}");
      return;
    }
    chain.doFilter(request, response);
  }
}
