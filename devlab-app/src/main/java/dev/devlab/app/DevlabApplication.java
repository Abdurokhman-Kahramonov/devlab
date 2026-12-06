package dev.devlab.app;

import dev.devlab.app.config.PortPicker;
import dev.devlab.core.DevlabHome;
import dev.devlab.core.instance.Browser;
import dev.devlab.core.instance.RunningInstance;
import java.net.URI;
import java.util.Map;
import java.util.Optional;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class DevlabApplication {

  public static void main(String[] args) {
    Optional<RunningInstance.Instance> running =
        RunningInstance.find(DevlabHome.resolveDefault().sessionFile());
    if (running.isPresent()) {
      System.out.println("devlab is already running.");
      Optional<URI> login = running.get().loginUri();
      if (login.isPresent()) {
        Browser.open(login.get());
      } else {
        System.out.println(
            "Could not get a login link from it. Close the devlab window/process and start it again.");
      }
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
