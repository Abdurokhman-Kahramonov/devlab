package dev.devlab.shop.chaos;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.servlet.HandlerInterceptor;

/**
 * Applies {@code slow} and {@code errors} to every request except {@code /chaos/**} (so a lab can
 * always switch chaos off) and {@code /actuator/**} (so probes and metrics keep telling the truth
 * about the process). An interceptor and not a filter: Spring has found the endpoint by then, so
 * the metrics count an injected error under its path, like a real one (D54).
 */
class ChaosInterceptor implements HandlerInterceptor {

  private static final Logger log = LoggerFactory.getLogger(ChaosInterceptor.class);

  private final ChaosState state;

  ChaosInterceptor(ChaosState state) {
    this.state = state;
  }

  @Override
  public boolean preHandle(HttpServletRequest request, HttpServletResponse response, Object handler)
      throws IOException {
    int ms = state.slowMs();
    if (ms > 0) {
      try {
        Thread.sleep(ms);
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
      }
    }
    if (state.shouldFail()) {
      log.warn("chaos: injected error");
      response.setStatus(HttpServletResponse.SC_INTERNAL_SERVER_ERROR);
      response.setContentType("application/problem+json");
      response
          .getWriter()
          .write(
              "{\"title\":\"Internal Server Error\",\"status\":500,"
                  + "\"detail\":\"chaos: injected error\"}");
      return false;
    }
    return true;
  }
}
