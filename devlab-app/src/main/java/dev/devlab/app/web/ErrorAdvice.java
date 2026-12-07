package dev.devlab.app.web;

import dev.devlab.core.engine.JobBusyException;
import dev.devlab.core.engine.LabNotFoundException;
import dev.devlab.core.engine.LearnerFacingException;
import dev.devlab.core.labs.LabFormatException;
import dev.devlab.core.settings.SettingsStore;
import dev.devlab.core.ssh.SshException;
import dev.devlab.core.vm.VmException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.ui.Model;
import org.springframework.web.ErrorResponse;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.bind.annotation.ExceptionHandler;

/**
 * Turns exceptions into pages or HTMX fragments the learner can act on. Stack traces go to the log
 * file only (project.md 15).
 */
@ControllerAdvice
public class ErrorAdvice {

  private static final Logger log = LoggerFactory.getLogger(ErrorAdvice.class);

  private final SettingsStore settings;

  public ErrorAdvice(SettingsStore settings) {
    this.settings = settings;
  }

  @ExceptionHandler(LabNotFoundException.class)
  String notFound(
      LabNotFoundException e, HttpServletRequest req, HttpServletResponse res, Model model) {
    return show(404, e.getMessage(), req, res, model);
  }

  @ExceptionHandler(JobBusyException.class)
  String busy(JobBusyException e, HttpServletRequest req, HttpServletResponse res, Model model) {
    model.addAttribute("job", e.running());
    res.setStatus(409);
    return isHtmx(req)
        ? "fragments/log-panel :: panel"
        : show(409, e.getMessage(), req, res, model);
  }

  @ExceptionHandler({
    VmException.class,
    SshException.class,
    LabFormatException.class,
    IllegalArgumentException.class
  })
  String known(RuntimeException e, HttpServletRequest req, HttpServletResponse res, Model model) {
    log.warn("Request {} failed: {}", req.getRequestURI(), e.toString(), e);
    String msg =
        e instanceof IllegalArgumentException ? "That request was not valid." : e.getMessage();
    return show(400, msg, req, res, model);
  }

  @ExceptionHandler(Exception.class)
  String unexpected(Exception e, HttpServletRequest req, HttpServletResponse res, Model model) {
    if (e instanceof ErrorResponse framework) {
      // Spring's own 4xx (no such page, wrong method, bad parameter): not a bug, no stack trace.
      int status = framework.getStatusCode().value();
      return show(
          status,
          status == 404 ? "That page does not exist." : "That request was not valid.",
          req,
          res,
          model);
    }
    if (e instanceof LearnerFacingException) {
      return show(400, e.getMessage(), req, res, model);
    }
    log.error("Unexpected error on {}", req.getRequestURI(), e);
    return show(
        500,
        "Something went wrong. Details were written to the devlab log folder (~/.devlab/logs).",
        req,
        res,
        model);
  }

  private String show(
      int status, String message, HttpServletRequest req, HttpServletResponse res, Model model) {
    res.setStatus(status);
    // @ModelAttribute advice (UiSettingsAdvice) does not run for exception handlers, so the error
    // page would otherwise lose the learner's colour theme and light/dark choice.
    model.addAttribute("ui", settings.get());
    model.addAttribute("status", status);
    model.addAttribute("message", message);
    return isHtmx(req) ? "fragments/error :: error" : "error-page";
  }

  static boolean isHtmx(HttpServletRequest req) {
    return "true".equals(req.getHeader("HX-Request"));
  }
}
