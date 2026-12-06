package dev.devlab.core.vm;

import dev.devlab.core.engine.LogSink;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.TimeUnit;

/**
 * The only place in devlab that starts a host process (project.md rule 6). Arguments are passed as
 * a list, so nothing is interpreted by a shell; every call has a timeout.
 */
public final class ProcessCommandRunner implements CommandRunner {

  @Override
  public CommandResult run(List<String> command, byte[] stdin, Duration timeout, LogSink log) {
    Process process;
    try {
      process = new ProcessBuilder(command).start();
    } catch (IOException e) {
      throw new UncheckedIOException("Cannot start " + command.getFirst(), e);
    }
    // Input (if any) is written from its own thread so a full pipe can't block us; stdin is then
    // closed, which stops a program from waiting for a prompt.
    Thread.ofVirtual()
        .start(() -> {
          try (var in = process.getOutputStream()) {
            if (stdin != null) {
              in.write(stdin);
            }
          } catch (IOException ignored) {
            // the program exited or doesn't read stdin; its exit code tells the rest
          }
        });
    StringBuilder out = new StringBuilder();
    StringBuilder err = new StringBuilder();
    Thread outReader = Thread.ofVirtual().start(() -> pump(process.getInputStream(), out, log));
    Thread errReader = Thread.ofVirtual().start(() -> pump(process.getErrorStream(), err, log));
    try {
      boolean finished = process.waitFor(timeout.toMillis(), TimeUnit.MILLISECONDS);
      if (!finished) {
        process.descendants().forEach(ProcessHandle::destroyForcibly);
        process.destroyForcibly();
        process.waitFor(5, TimeUnit.SECONDS);
      }
      outReader.join(Duration.ofSeconds(5));
      errReader.join(Duration.ofSeconds(5));
      synchronized (out) {
        synchronized (err) {
          return new CommandResult(
              finished ? process.exitValue() : -1, out.toString(), err.toString(), !finished);
        }
      }
    } catch (InterruptedException e) {
      process.destroyForcibly();
      Thread.currentThread().interrupt();
      throw new IllegalStateException("Interrupted while running " + command.getFirst(), e);
    }
  }

  private static void pump(InputStream in, StringBuilder target, LogSink log) {
    try (BufferedReader reader =
        new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
      String line;
      while ((line = reader.readLine()) != null) {
        synchronized (target) {
          target.append(line).append('\n');
        }
        log.line(line);
      }
    } catch (IOException e) {
      // Stream closed because the process was killed after a timeout: nothing more to read.
    }
  }
}
