package dev.devlab.app.web;

import dev.devlab.core.engine.JobBusyException;
import dev.devlab.core.engine.LabNotFoundException;
import dev.devlab.core.engine.LearnerFacingException;
import dev.devlab.core.labs.LabFormatException;
import dev.devlab.core.ssh.SshException;
import dev.devlab.core.vm.VmException;
import jakarta.servlet.http.HttpServletRequest;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.web.ErrorResponse;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

/**
 * Errors of {@link ApiController} as RFC 9457 problem details. Same messages as the UI (from {@link
 * ErrorAdvice}), never a stack trace. Ordered first so it wins over the HTML advice for the API.
 */
@RestControllerAdvice(assignableTypes = ApiController.class)
@Order(Ordered.HIGHEST_PRECEDENCE)
public class ApiErrorAdvice {

  private static final Logger log = LoggerFactory.getLogger(ApiErrorAdvice.class);

  @ExceptionHandler(LabNotFoundException.class)
  ProblemDetail notFound(LabNotFoundException e) {
    return problem(HttpStatus.NOT_FOUND, e.getMessage());
  }

  @ExceptionHandler(JobBusyException.class)
  ProblemDetail busy(JobBusyException e) {
    ProblemDetail p = problem(HttpStatus.CONFLICT, e.getMessage());
    p.setProperty("jobId", e.running().id());
    return p;
  }

  @ExceptionHandler({
    VmException.class,
    SshException.class,
    LabFormatException.class,
    IllegalArgumentException.class
  })
  ProblemDetail known(RuntimeException e, HttpServletRequest req) {
    log.warn("Request {} failed: {}", req.getRequestURI(), e.toString(), e);
    return problem(
        HttpStatus.BAD_REQUEST,
        e instanceof IllegalArgumentException ? "That request was not valid." : e.getMessage());
  }

  @ExceptionHandler(Exception.class)
  ProblemDetail unexpected(Exception e, HttpServletRequest req) {
    if (e instanceof ErrorResponse framework) {
      HttpStatus status = HttpStatus.valueOf(framework.getStatusCode().value());
      return problem(
          status,
          status == HttpStatus.NOT_FOUND ? "No such resource." : "That request was not valid.");
    }
    if (e instanceof LearnerFacingException) {
      return problem(HttpStatus.BAD_REQUEST, e.getMessage());
    }
    log.error("Unexpected error on {}", req.getRequestURI(), e);
    return problem(
        HttpStatus.INTERNAL_SERVER_ERROR,
        "Something went wrong. Details were written to the devlab log folder (~/.devlab/logs).");
  }

  private static ProblemDetail problem(HttpStatus status, String detail) {
    return ProblemDetail.forStatusAndDetail(status, detail);
  }
}
