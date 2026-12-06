package dev.devlab.core.engine;

import dev.devlab.core.model.Job;

/** Follows a job: earlier lines are replayed first, then live lines, then {@link #finished}. */
public interface JobListener {

  void line(String line);

  void finished(Job job);
}
