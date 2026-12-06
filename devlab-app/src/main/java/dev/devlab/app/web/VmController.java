package dev.devlab.app.web;

import dev.devlab.core.engine.LabEngine;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;

@Controller
public class VmController {

  private final LabEngine engine;

  public VmController(LabEngine engine) {
    this.engine = engine;
  }

  @GetMapping("/vms")
  public String vms(Model model) {
    model.addAttribute("vms", engine.vms());
    model.addAttribute("job", engine.jobs().running().orElse(null));
    model.addAttribute("active", "vms");
    return "vms";
  }

  @PostMapping("/vms/stop-all")
  public String stopAll(Model model) {
    return LabController.panel(engine.stopAll(), model);
  }
}
