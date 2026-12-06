package dev.devlab.core.engine;

import java.util.List;

/**
 * Part of a job's log for clients that poll ({@code devlab start}). {@code next} is the absolute
 * line number to ask for next time; it keeps counting when old lines are dropped from memory, so a
 * slow client skips the dropped lines instead of seeing some twice.
 */
public record LogSlice(List<String> lines, long next) {
  public LogSlice {
    lines = List.copyOf(lines);
  }
}
