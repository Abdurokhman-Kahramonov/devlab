package dev.devlab.app.web;

import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.model.Course;
import dev.devlab.core.model.Course.CourseModule;
import dev.devlab.core.model.LabStatus;
import java.util.LinkedHashMap;
import java.util.Map;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;

@Controller
public class PageController {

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
    for (CourseModule m : course.modules()) {
      long done = m.labs().stream().filter(l -> l.status() == LabStatus.COMPLETED).count();
      percent.put(m.info().id(), m.labs().isEmpty() ? 0 : (int) (100 * done / m.labs().size()));
    }
    model.addAttribute("course", course);
    model.addAttribute("percent", percent);
    model.addAttribute("active", "map");
    return "map";
  }
}
