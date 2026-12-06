package dev.devlab.shop.web;

import java.net.InetAddress;
import java.net.UnknownHostException;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.boot.info.BuildProperties;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

/** {@code GET /}: one line that tells learners which app, version and machine answered. */
@RestController
class RootController {

  private final String line;

  RootController(ObjectProvider<BuildProperties> build) {
    BuildProperties props = build.getIfAvailable();
    String version = props == null ? "dev" : props.getVersion();
    this.line = "shop " + version + " on " + hostname() + "\n";
  }

  @GetMapping(value = "/", produces = MediaType.TEXT_PLAIN_VALUE)
  String root() {
    return line;
  }

  private static String hostname() {
    try {
      return InetAddress.getLocalHost().getHostName();
    } catch (UnknownHostException e) {
      return "unknown-host";
    }
  }
}
