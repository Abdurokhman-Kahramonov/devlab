package dev.devlab.app.web;

import dev.devlab.core.engine.LabDetail;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.model.CheckReport;
import dev.devlab.core.model.Course;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.LabDefinition;
import dev.devlab.core.model.LabLink;
import dev.devlab.core.model.LabStatus;
import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.function.Function;
import java.util.stream.Collectors;
import org.springframework.context.MessageSource;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestParam;

@Controller
public class LabController {

  /** A lab VM as the lesson page shows it. */
  public record VmView(String name, boolean running, String ip) {}

  /** A {@code links:} entry resolved to a URL (only when its VM runs). */
  public record LinkView(String label, String url) {}

  private final LabEngine engine;
  private final MarkdownRenderer markdown;
  private final TutorialRenderer tutorials;
  private final MessageSource messages;

  public LabController(
      LabEngine engine,
      MarkdownRenderer markdown,
      TutorialRenderer tutorials,
      MessageSource messages) {
    this.engine = engine;
    this.markdown = markdown;
    this.tutorials = tutorials;
    this.messages = messages;
  }

  @GetMapping("/labs/{id}")
  public String lesson(
      @PathVariable String id,
      @RequestParam(name = "tab", required = false) String tab,
      Locale locale,
      Model model) {
    LabDetail detail = engine.lab(id, locale);
    Map<String, VmStatus> status = vmStatus(engine);
    List<VmView> vms = vmViews(detail.lab().definition(), status);
    List<LinkView> links = linkViews(detail.lab().definition(), status);
    model.addAttribute("detail", detail);
    model.addAttribute("lab", detail.lab().definition());
    Course course = engine.course();
    model.addAttribute(
        "missingRequires", missingRequires(detail.lab().definition().requires(), course));
    // The breadcrumb's middle part: the module this lab belongs to.
    model.addAttribute(
        "module",
        course.modules().stream()
            .map(Course.CourseModule::info)
            .filter(m -> m.id() == detail.lab().definition().module())
            .findFirst()
            .orElse(null));
    model.addAttribute("readmeHtml", markdown.toHtml(detail.readme()));
    TutorialRenderer.TutorialView tutorial =
        detail.tutorial() == null
            ? null
            : tutorials.render(
                detail.tutorial(),
                new TutorialRenderer.Labels(messages.getMessage("tutorial.run", null, locale)));
    model.addAttribute("tutorial", tutorial);
    model.addAttribute("openTab", openTab(tutorial != null, detail.progress().status(), tab));
    model.addAttribute("vms", vms);
    model.addAttribute("anyRunning", vms.stream().anyMatch(VmView::running));
    model.addAttribute("links", links);
    model.addAttribute("job", engine.jobs().running().orElse(null));
    // Matches no nav item on purpose: a lab is not the course page, so nothing is aria-current.
    model.addAttribute("active", "lab");
    return "lesson";
  }

  /**
   * A new lab opens on Learn, so the learner reads before the task; once started, on Practice. The
   * browser remembers the learner's own choice per lab and overrides this.
   */
  static String openTab(boolean hasTutorial, LabStatus status) {
    return hasTutorial && status == LabStatus.NOT_STARTED ? "learn" : "practice";
  }

  /** As above, unless the link asked for a tab ({@code ?tab=learn} from the course page). */
  static String openTab(boolean hasTutorial, LabStatus status, String asked) {
    if ("practice".equals(asked) || ("learn".equals(asked) && hasTutorial)) {
      return asked;
    }
    return openTab(hasTutorial, status);
  }

  /** The recommended labs the learner hasn't completed yet; done ones aren't worth a note. */
  static List<Course.LabSummary> missingRequires(List<String> requires, Course course) {
    Map<String, Course.LabSummary> byId =
        course.modules().stream()
            .flatMap(m -> m.labs().stream())
            .collect(Collectors.toMap(Course.LabSummary::id, l -> l, (x, y) -> x));
    // Unknown ids can't happen in linted content; they are skipped rather than shown as links.
    return requires.stream()
        .map(byId::get)
        .filter(l -> l != null && l.status() != LabStatus.COMPLETED)
        .toList();
  }

  @PostMapping("/labs/{id}/start")
  public String start(@PathVariable String id, Model model) {
    return panel(engine.start(id), model);
  }

  @PostMapping("/labs/{id}/reset")
  public String reset(@PathVariable String id, Model model) {
    return panel(engine.reset(id), model);
  }

  @PostMapping("/labs/{id}/check")
  public String check(@PathVariable String id, Model model) {
    CheckReport report = engine.check(id);
    model.addAttribute("report", report);
    return "fragments/check-results :: results";
  }

  @GetMapping("/labs/{id}/hints/{n}")
  public String hint(@PathVariable String id, @PathVariable int n, Locale locale, Model model) {
    LabDetail detail = engine.lab(id, locale);
    model.addAttribute("labId", id);
    model.addAttribute("n", n);
    model.addAttribute("hintHtml", markdown.toHtml(engine.hint(id, n, locale)));
    model.addAttribute("next", n < detail.hintCount() ? n + 1 : null);
    return "fragments/hint :: hint";
  }

  static Map<String, VmStatus> vmStatus(LabEngine engine) {
    return engine.vms().stream().collect(Collectors.toMap(VmStatus::name, Function.identity()));
  }

  /** The lab's VMs in {@code vms} order, with state and address. */
  static List<VmView> vmViews(LabDefinition lab, Map<String, VmStatus> status) {
    List<VmView> vms = new ArrayList<>();
    for (String name : lab.vms()) {
      VmStatus s = status.get(name);
      vms.add(
          new VmView(name, s != null && s.state() == VmState.RUNNING, s == null ? null : s.ipv4()));
    }
    return vms;
  }

  /** The lab's {@code links:} whose VM runs, as URLs. */
  static List<LinkView> linkViews(LabDefinition lab, Map<String, VmStatus> status) {
    List<LinkView> links = new ArrayList<>();
    for (LabLink l : lab.links()) {
      VmStatus s = status.get(l.vm());
      if (s != null && s.state() == VmState.RUNNING && s.ipv4() != null) {
        links.add(
            new LinkView(
                l.label(),
                "http://" + s.ipv4() + ":" + l.port() + (l.path() == null ? "/" : l.path())));
      }
    }
    return links;
  }

  static String panel(Job job, Model model) {
    model.addAttribute("job", job);
    return "fragments/log-panel :: panel";
  }
}
