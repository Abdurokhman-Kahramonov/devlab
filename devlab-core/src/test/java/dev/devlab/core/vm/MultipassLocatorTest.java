package dev.devlab.core.vm;

import static org.assertj.core.api.Assertions.assertThat;

import java.io.File;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;

class MultipassLocatorTest {

  @Test
  void prefersPath() {
    Path onPath = Path.of("tools", "bin", "multipass");
    MultipassLocator l =
        new MultipassLocator("Linux", "tools" + File.separator + "bin", p -> p.equals(onPath));

    assertThat(l.find()).contains(onPath);
  }

  @Test
  void fallsBackToKnownLocation_onWindows() {
    MultipassLocator l =
        new MultipassLocator(
            "Windows 11",
            "",
            p -> p.toString().endsWith("multipass.exe") && p.toString().contains("Program Files"));

    assertThat(l.find()).isPresent();
  }

  @Test
  void notFound() {
    assertThat(new MultipassLocator("Mac OS X", "/usr/bin", p -> false).find()).isEmpty();
  }
}
