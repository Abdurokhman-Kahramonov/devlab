package dev.devlab.shop.web;

import java.util.stream.Collectors;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.NestedExceptionUtils;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.context.request.WebRequest;
import org.springframework.web.servlet.mvc.method.annotation.ResponseEntityExceptionHandler;

/**
 * Turns {@link ShopException} and Spring's own refusals (a body that isn't valid, an unknown path)
 * into RFC 9457 problem details, never a stack trace, and logs why a request was refused or failed
 * (D54): here and not in the server, so the line still carries the request id.
 */
@RestControllerAdvice
class ApiErrors extends ResponseEntityExceptionHandler {

  private static final Logger log = LoggerFactory.getLogger(ApiErrors.class);

  @ExceptionHandler(ShopException.class)
  ProblemDetail shop(ShopException e) {
    refused(e.getMessage());
    return ProblemDetail.forStatusAndDetail(e.status(), e.getMessage());
  }

  /** Everything nobody expected, also an {@link Error} such as a full heap (Spring wraps it). */
  @ExceptionHandler(Exception.class)
  ProblemDetail unexpected(Exception e) {
    Throwable cause = NestedExceptionUtils.getMostSpecificCause(e);
    log.error("failed: {}", cause.getClass().getSimpleName(), e);
    return ProblemDetail.forStatus(HttpStatus.INTERNAL_SERVER_ERROR);
  }

  /**
   * A reason may quote what a client sent (a product name, a path variable). In text logs a line
   * break in it would look like a second, forged line.
   */
  private static void refused(String why) {
    String safe = String.valueOf(why).replaceAll("\\p{Cc}", " ");
    log.warn("refused: {}", safe.length() > 300 ? safe.substring(0, 300) + "..." : safe);
  }

  @Override
  protected ResponseEntity<Object> createResponseEntity(
      Object body, HttpHeaders headers, HttpStatusCode status, WebRequest request) {
    // Every refusal of Spring ends here.
    if (body instanceof ProblemDetail problem && status.is4xxClientError()) {
      refused(problem.getDetail());
    }
    return super.createResponseEntity(body, headers, status, request);
  }

  @Override
  protected ResponseEntity<Object> handleMethodArgumentNotValid(
      MethodArgumentNotValidException e,
      HttpHeaders headers,
      HttpStatusCode status,
      WebRequest request) {
    String why =
        e.getBindingResult().getFieldErrors().stream()
            .map(f -> f.getField() + " " + f.getDefaultMessage())
            .sorted()
            .collect(Collectors.joining(", "));
    ProblemDetail problem = ProblemDetail.forStatusAndDetail(status, why);
    return handleExceptionInternal(e, problem, headers, status, request);
  }
}
