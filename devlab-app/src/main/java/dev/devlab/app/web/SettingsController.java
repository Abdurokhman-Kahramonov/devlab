package dev.devlab.app.web;

import dev.devlab.core.DevlabHome;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.settings.Settings;
import dev.devlab.core.settings.SettingsStore;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestParam;

@Controller
public class SettingsController {

  private final SettingsStore settings;
  private final LabEngine engine;
  private final DevlabHome home;

  public SettingsController(SettingsStore settings, LabEngine engine, DevlabHome home) {
    this.settings = settings;
    this.engine = engine;
    this.home = home;
  }

  @GetMapping("/settings")
  public String page(Model model) {
    model.addAttribute("profile", settings.profile());
    model.addAttribute("language", settings.get().language());
    model.addAttribute("theme", settings.get().theme());
    model.addAttribute("mode", settings.get().mode());
    model.addAttribute("themes", Settings.THEMES);
    model.addAttribute("modes", Settings.MODES);
    model.addAttribute("dataDir", home.root().toString());
    model.addAttribute("job", engine.jobs().running().orElse(null));
    model.addAttribute("active", "settings");
    return "settings";
  }

  @PostMapping("/settings")
  public String save(
      @RequestParam String profile,
      @RequestParam String language,
      @RequestParam(required = false) String theme,
      @RequestParam(required = false) String mode) {
    // A request without theme or mode keeps the saved ones; unknown values become the defaults.
    Settings current = settings.get();
    settings.save(
        new Settings(
            profile,
            language,
            theme != null ? theme : current.theme(),
            mode != null ? mode : current.mode()));
    return "redirect:/settings?saved";
  }

  @PostMapping("/settings/delete-vms")
  public String deleteVms(Model model) {
    return LabController.panel(engine.deleteAllVms(), model);
  }
}
