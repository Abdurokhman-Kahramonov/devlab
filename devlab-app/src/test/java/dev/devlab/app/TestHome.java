package dev.devlab.app;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import org.springframework.test.context.DynamicPropertyRegistry;

/** Points the app at a throwaway data folder so tests never touch ~/.devlab. */
public final class TestHome {

  private TestHome() {}

  public static Path register(DynamicPropertyRegistry registry) {
    try {
      Path dir = Files.createTempDirectory("devlab-test-home");
      registry.add("devlab.home", dir::toString);
      return dir;
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }
}
