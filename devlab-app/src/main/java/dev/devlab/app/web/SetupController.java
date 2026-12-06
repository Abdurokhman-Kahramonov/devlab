package dev.devlab.app.web;

import dev.devlab.core.settings.SettingsStore;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;

@Controller
public class SetupController {

  private final DoctorCache doctor;
  private final SettingsStore settings;

  public SetupController(DoctorCache doctor, SettingsStore settings) {
    this.doctor = doctor;
    this.settings = settings;
  }

  @GetMapping("/setup")
  public String setup(Model model) {
    model.addAttribute("report", doctor.refresh());
    model.addAttribute("profile", settings.profile());
    model.addAttribute("active", "setup");
    return "setup";
  }
}
