package dev.devlab.app.web;

import dev.devlab.core.engine.LabDetail;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.labs.Tutorial;
import dev.devlab.core.model.Course;
import dev.devlab.core.model.Course.CourseModule;
import dev.devlab.core.model.Course.LabSummary;
import dev.devlab.core.model.LabStatus;
import dev.devlab.core.model.LocalizedText;
import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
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

  /**
   * The course page's hero: the lab to do now, its module, its VMs and how many lesson steps it has
   * (0 without a tutorial). The browser adds where the learner is in the lesson.
   */
  public record Hero(LabSummary lab, Kind kind, LocalizedText module, List<String> vms, int steps) {

    /** The lab number, e.g. "1.2" of "1.2-disk-full". */
    public String number() {
      return PageController.number(lab.id());
    }
  }

  private final LabEngine engine;
  private final DoctorCache doctor;

  public PageController(LabEngine engine, DoctorCache doctor) {
    this.engine = engine;
    this.doctor = doctor;
  }

  /** Course map. Sends first-time users with a broken setup to the setup page. */
  @GetMapping("/")
  public String map(
      @RequestParam(name = "skipSetup", defaultValue = "false") boolean skipSetup,
      Locale locale,
      Model model) {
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
    model.addAttribute("hero", next == null ? null : hero(course, next, locale));
    model.addAttribute("allDone", next == null && anyLabs);
    model.addAttribute("active", "map");
    return "map";
  }

  /**
   * The hero's machine sentence ("lab1 is up and waiting."), loaded by the course page after it
   * renders so the page never waits for Multipass. When Multipass fails the request fails and the
   * page keeps its sentence without this part.
   */
  @GetMapping("/course/hero-machine")
  public String heroMachine(@RequestParam String lab, Locale locale, Model model) {
    List<String> names = engine.lab(lab, locale).lab().definition().vms();
    List<String> running =
        engine.vms().stream()
            .filter(v -> v.state() == VmState.RUNNING)
            .map(VmStatus::name)
            .toList();
    model.addAttribute("machineNames", names);
    model.addAttribute("machinesUp", !names.isEmpty() && running.containsAll(names));
    return "fragments/hero-machine :: machine";
  }

  private Hero hero(Course course, NextLab next, Locale locale) {
    LocalizedText module =
        course.modules().stream()
            .filter(m -> m.labs().contains(next.lab()))
            .map(m -> m.info().title())
            .findFirst()
            .orElse(null);
    LabDetail detail = engine.lab(next.lab().id(), locale);
    int steps = detail.tutorial() == null ? 0 : Tutorial.parse(detail.tutorial()).steps().size();
    return new Hero(next.lab(), next.kind(), module, detail.lab().definition().vms(), steps);
  }

  /** The lab number, e.g. "1.2" of "1.2-disk-full". */
  static String number(String labId) {
    int dash = labId.indexOf('-');
    return dash < 0 ? labId : labId.substring(0, dash);
  }

  /**
   * The lab in progress that was started most recently (course order breaks ties and goes first
   * when no start time is known); otherwise the first one not started, in course order. Empty when
   * every lab is completed (or there are none).
   */
  static Optional<NextLab> nextLab(Course course) {
    var labs = course.modules().stream().flatMap(m -> m.labs().stream()).toList();
    Optional<LabSummary> inProgress =
        labs.stream()
            .filter(l -> l.status() == LabStatus.IN_PROGRESS)
            .max(
                Comparator.comparing(
                    LabSummary::startedAt, Comparator.nullsFirst(Comparator.naturalOrder())))
            // max keeps the last of equal elements; prefer course order when times are equal.
            .flatMap(latest ->
                labs.stream()
                    .filter(l -> l.status() == LabStatus.IN_PROGRESS)
                    .filter(l -> Objects.equals(l.startedAt(), latest.startedAt()))
                    .findFirst());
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
