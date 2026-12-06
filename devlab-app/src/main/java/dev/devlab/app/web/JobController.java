package dev.devlab.app.web;

import dev.devlab.core.engine.JobListener;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.engine.LabNotFoundException;
import dev.devlab.core.model.Job;
import java.io.IOException;
import java.time.Duration;
import java.util.Map;
import java.util.concurrent.atomic.AtomicReference;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.ResponseBody;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;

/** Live job logs over Server-Sent Events: {@code log} per line, then one {@code done}. */
@Controller
public class JobController {

  static final Duration SSE_TIMEOUT = Duration.ofMinutes(45);

  private final LabEngine engine;

  public JobController(LabEngine engine) {
    this.engine = engine;
  }

  @GetMapping(path = "/jobs/{id}/events", produces = MediaType.TEXT_EVENT_STREAM_VALUE)
  @ResponseBody
  public SseEmitter events(@PathVariable String id) {
    engine
        .jobs()
        .job(id)
        .orElseThrow(
            () -> new LabNotFoundException("Job " + (id.matches("[0-9a-f]{16}") ? id : "")));
    SseEmitter emitter = new SseEmitter(SSE_TIMEOUT.toMillis());
    AtomicReference<AutoCloseable> subscription = new AtomicReference<>();
    Runnable unsubscribe =
        () -> {
          AutoCloseable s = subscription.getAndSet(null);
          if (s != null) {
            try {
              s.close();
            } catch (Exception ignored) {
              // nothing to clean up beyond removing the listener
            }
          }
        };
    emitter.onCompletion(unsubscribe);
    emitter.onTimeout(unsubscribe);
    emitter.onError(e -> unsubscribe.run());
    subscription.set(
        engine
            .jobs()
            .subscribe(
                id,
                new JobListener() {
                  @Override
                  public void line(String line) {
                    send(emitter, "log", line);
                  }

                  @Override
                  public void finished(Job job) {
                    send(
                        emitter,
                        "done",
                        Map.of(
                            "status",
                            job.status().name(),
                            "message",
                            job.message() == null ? "" : job.message()));
                    emitter.complete();
                  }
                }));
    return emitter;
  }

  /** Re-attaches the log panel, e.g. after navigating back to a lesson while a job runs. */
  @GetMapping("/jobs/{id}/panel")
  public String panel(@PathVariable String id, Model model) {
    Job job = engine.jobs().job(id).orElseThrow(() -> new LabNotFoundException("Job"));
    return LabController.panel(job, model);
  }

  private static void send(SseEmitter emitter, String event, Object data) {
    try {
      emitter.send(SseEmitter.event().name(event).data(data));
    } catch (IOException | IllegalStateException e) {
      // Browser went away; onError/onCompletion unsubscribes.
    }
  }
}
