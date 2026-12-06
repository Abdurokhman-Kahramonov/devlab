package dev.devlab.app.web;

import dev.devlab.core.Devlab;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;

@Controller
public class PageController {

  @GetMapping("/")
  public String home(Model model) {
    model.addAttribute("version", Devlab.version());
    return "index";
  }
}
