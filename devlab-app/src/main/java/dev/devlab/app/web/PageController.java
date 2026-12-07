package dev.devlab.app.web;

import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.model.Course;
import dev.devlab.core.model.Course.CourseModule;
import dev.devlab.core.model.Course.LabSummary;
import dev.devlab.core.model.LabStatus;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;

@Controller
public class PageController {

  /** Which heading the course map's top card gets. */
  public enum Kind {
    /** A lab is in progress. */
    CONTINUE,
    /** Nothing done yet. */
    START,
    /** Some labs done; this is the next one not started. */
    NEXT
  }

  /** The lab the course map points the learner to. */
  public record NextLab(LabSummary lab, Kind kind) {}

  private final LabEngine engine;
  private final DoctorCache doctor;

  public PageController(LabEngine engine, DoctorCache doctor) {
    this.engine = engine;
    this.doctor = doctor;
  }

  /** Course map. Sends first-time users with a broken setup to the setup page. */
  @GetMapping("/")
  public String map(
      @RequestParam(name = "skipSetup", defaultValue = "false") boolean skipSetup, Model model) {
    if (!skipSetup && doctor.get().hasBlockingFailures()) {
      return "redirect:/setup";
    }
    Course course = engine.course();
    Map<Integer, Integer> percent = new LinkedHashMap<>();
    Map<Integer, Long> done = new LinkedHashMap<>();
    for (CourseModule m : course.modules()) {
      long d = m.labs().stream().filter(l -> l.status() == LabStatus.COMPLETED).count();
      done.put(m.info().id(), d);
      percent.put(m.info().id(), m.labs().isEmpty() ? 0 : (int) (100 * d / m.labs().size()));
    }
    NextLab next = nextLab(course).orElse(null);
    model.addAttribute("course", course);
    model.addAttribute("percent", percent);
    model.addAttribute("done", done);
    boolean anyLabs = course.modules().stream().anyMatch(m -> !m.labs().isEmpty());
    model.addAttribute("next", next);
    model.addAttribute("allDone", next == null && anyLabs);
    model.addAttribute("active", "map");
    return "map";
  }

  /**
   * The first lab in progress; otherwise the first one not started, in course order. Empty when
   * every lab is completed (or there are none).
   */
  static Optional<NextLab> nextLab(Course course) {
    var labs = course.modules().stream().flatMap(m -> m.labs().stream()).toList();
    Optional<LabSummary> inProgress =
        labs.stream().filter(l -> l.status() == LabStatus.IN_PROGRESS).findFirst();
    if (inProgress.isPresent()) {
      return Optional.of(new NextLab(inProgress.get(), Kind.CONTINUE));
    }
    boolean anyDone = labs.stream().anyMatch(l -> l.status() == LabStatus.COMPLETED);
    return labs.stream()
        .filter(l -> l.status() == LabStatus.NOT_STARTED)
        .findFirst()
        .map(l -> new NextLab(l, anyDone ? Kind.NEXT : Kind.START));
  }
}
