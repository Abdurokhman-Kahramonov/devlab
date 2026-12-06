package dev.devlab.core;

/** Product-wide constants shared by the app and the CLI. */
public final class Devlab {

  public static final String NAME = "devlab";

  /** Default HTTP port of the local web UI. */
  public static final int DEFAULT_PORT = 7777;

  private Devlab() {}

  /**
   * Version from the jar manifest. Returns {@code "dev"} when running from classes (IDE, tests),
   * where there is no manifest.
   */
  public static String version() {
    String v = Devlab.class.getPackage().getImplementationVersion();
    return v == null || v.isBlank() ? "dev" : v;
  }
}
