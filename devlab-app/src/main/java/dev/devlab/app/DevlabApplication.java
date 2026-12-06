package dev.devlab.app;

import dev.devlab.app.config.Browser;
import dev.devlab.app.config.PortPicker;
import dev.devlab.app.config.RunningInstance;
import dev.devlab.core.DevlabHome;
import java.net.URI;
import java.util.Map;
import java.util.Optional;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class DevlabApplication {

  public static void main(String[] args) {
    Optional<URI> running = RunningInstance.find(DevlabHome.resolveDefault().sessionFile());
    if (running.isPresent()) {
      System.out.println("devlab is already running.");
      Browser.open(running.get());
      return;
    }
    SpringApplication app = new SpringApplication(DevlabApplication.class);
    // Spring Boot defaults to headless; opening the browser needs java.awt.Desktop.
    app.setHeadless(false);
    // Default properties have the lowest precedence: an explicit --server.port still wins.
    app.setDefaultProperties(Map.of("server.port", PortPicker.pick()));
    app.run(args);
  }
}
