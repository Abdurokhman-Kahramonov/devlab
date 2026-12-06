package dev.devlab.app;

import dev.devlab.app.config.PortPicker;
import java.util.Map;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class DevlabApplication {

  public static void main(String[] args) {
    SpringApplication app = new SpringApplication(DevlabApplication.class);
    // Default properties have the lowest precedence: an explicit --server.port still wins.
    app.setDefaultProperties(Map.of("server.port", PortPicker.pick()));
    app.run(args);
  }
}
