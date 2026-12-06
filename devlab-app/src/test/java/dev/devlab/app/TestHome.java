package dev.devlab.app;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import org.springframework.test.context.DynamicPropertyRegistry;

/** Points the app at a throwaway data folder (never ~/.devlab) and the test course. */
public final class TestHome {

  /** A one-lab course used by the app tests ({@code src/test/resources/content}). */
  public static final Path CONTENT = Path.of("src/test/resources/content").toAbsolutePath();

  private TestHome() {}

  public static Path register(DynamicPropertyRegistry registry) {
    try {
      Path dir = Files.createTempDirectory("devlab-test-home");
      registry.add("devlab.home", dir::toString);
      registry.add("devlab.content-dir", () -> CONTENT.toString());
      registry.add("devlab.open-browser", () -> "false");
      return dir;
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }
}
