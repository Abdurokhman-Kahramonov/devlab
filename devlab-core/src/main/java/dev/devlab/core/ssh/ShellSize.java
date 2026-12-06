package dev.devlab.core.ssh;

/** Terminal size in character cells, clamped to sane values. */
public record ShellSize(int cols, int rows) {

  public ShellSize {
    cols = Math.clamp(cols, 20, 500);
    rows = Math.clamp(rows, 5, 200);
  }

  public static final ShellSize DEFAULT = new ShellSize(120, 32);
}
