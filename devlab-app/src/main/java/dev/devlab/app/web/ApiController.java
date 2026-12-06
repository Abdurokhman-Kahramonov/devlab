package dev.devlab.app.web;

import dev.devlab.app.config.AppShutdown;
import dev.devlab.app.web.LabController.LinkView;
import dev.devlab.app.web.LabController.VmView;
import dev.devlab.core.doctor.DoctorReport;
import dev.devlab.core.engine.LabDetail;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.engine.LabNotFoundException;
import dev.devlab.core.engine.LogSlice;
import dev.devlab.core.model.CheckReport;
import dev.devlab.core.model.Course;
import dev.devlab.core.model.Course.CourseModule;
import dev.devlab.core.model.Course.LabSummary;
import dev.devlab.core.model.Difficulty;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.JobStatus;
import dev.devlab.core.model.JobType;
import dev.devlab.core.model.LabStatus;
import dev.devlab.core.model.VmStatus;
import java.time.Instant;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

/**
 * JSON for the {@code devlab} CLI (project.md 9.2). Same engine calls as the HTML controllers; only
 * the master token (Bearer) gets here, see {@code TokenFilter}. Errors: {@link ApiErrorAdvice}.
 */
@RestController
@RequestMapping(path = "/api", produces = MediaType.APPLICATION_JSON_VALUE)
public class ApiController {

  public record CourseJson(List<ModuleJson> modules) {}

  public record ModuleJson(int id, String title, List<LabJson> labs) {}

  public record LabJson(
      String id, String title, Difficulty difficulty, int minutes, LabStatus status) {}

  public record LabDetailJson(
      String id,
      String title,
      Difficulty difficulty,
      int minutes,
      LabStatus status,
      int hintCount,
      List<VmView> vms,
      List<LinkView> links,
      String readme) {}

  public record JobJson(
      String id,
      String labId,
      JobType type,
      JobStatus status,
      String message,
      Instant startedAt,
      Instant finishedAt) {
    static JobJson of(Job j) {
      return new JobJson(
          j.id(), j.labId(), j.type(), j.status(), j.message(), j.startedAt(), j.finishedAt());
    }
  }

  public record JobLogJson(JobJson job, List<String> lines, long next) {}

  public record MessageJson(String message) {}

  private final LabEngine engine;
  private final DoctorCache doctor;
  private final AppShutdown shutdown;

  public ApiController(LabEngine engine, DoctorCache doctor, AppShutdown shutdown) {
    this.engine = engine;
    this.doctor = doctor;
    this.shutdown = shutdown;
  }

  @GetMapping("/course")
  public CourseJson course(Locale locale) {
    Course course = engine.course();
    return new CourseJson(
        course.modules().stream()
            .map((CourseModule m) ->
                new ModuleJson(
                    m.info().id(),
                    m.info().title().get(locale),
                    m.labs().stream().map(l -> lab(l, locale)).toList()))
            .toList());
  }

  @GetMapping("/labs/{id}")
  public LabDetailJson lab(@PathVariable String id, Locale locale) {
    LabDetail d = engine.lab(id, locale);
    var def = d.lab().definition();
    Map<String, VmStatus> status = LabController.vmStatus(engine);
    return new LabDetailJson(
        def.id(),
        def.title().get(locale),
        def.difficulty(),
        def.minutes(),
        d.progress().status(),
        d.hintCount(),
        LabController.vmViews(def, status),
        LabController.linkViews(def, status),
        d.readme());
  }

  @PostMapping("/labs/{id}/start")
  @ResponseStatus(HttpStatus.ACCEPTED)
  public JobJson start(@PathVariable String id) {
    return JobJson.of(engine.start(id));
  }

  @PostMapping("/labs/{id}/reset")
  @ResponseStatus(HttpStatus.ACCEPTED)
  public JobJson reset(@PathVariable String id) {
    return JobJson.of(engine.reset(id));
  }

  @PostMapping("/labs/{id}/check")
  public CheckReport check(@PathVariable String id) {
    return engine.check(id);
  }

  @GetMapping(path = "/labs/{id}/hints/{n}", produces = "text/markdown;charset=UTF-8")
  public String hint(@PathVariable String id, @PathVariable int n, Locale locale) {
    return engine.hint(id, n, locale);
  }

  /** The job and its log from line {@code from}; the CLI polls with the returned {@code next}. */
  @GetMapping("/jobs/{id}")
  public JobLogJson job(
      @PathVariable String id, @RequestParam(name = "from", defaultValue = "0") long from) {
    Job job = engine.jobs().job(id).orElseThrow(() -> new LabNotFoundException("Job"));
    LogSlice slice = engine.jobs().lines(id, from);
    return new JobLogJson(JobJson.of(job), slice.lines(), slice.next());
  }

  @GetMapping("/vms")
  public List<VmStatus> vms() {
    return engine.vms();
  }

  @PostMapping("/vms/stop-all")
  @ResponseStatus(HttpStatus.ACCEPTED)
  public JobJson stopAll() {
    return JobJson.of(engine.stopAll());
  }

  @GetMapping("/doctor")
  public DoctorReport doctor() {
    return doctor.refresh();
  }

  /** {@code devlab quit}. VMs are not touched: a running lab can be continued after a restart. */
  @PostMapping("/quit")
  @ResponseStatus(HttpStatus.ACCEPTED)
  public MessageJson quit() {
    shutdown.shutdownSoon();
    return new MessageJson(
        "devlab is stopping. Lab VMs keep running; stop them with: devlab stop-all");
  }

  private static LabJson lab(LabSummary l, Locale locale) {
    return new LabJson(l.id(), l.title().get(locale), l.difficulty(), l.minutes(), l.status());
  }
}
