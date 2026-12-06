package dev.devlab.core.doctor;

/** One line of the setup page: what was checked, the result, and how to fix it. */
public record DoctorCheck(String id, String title, Level level, String detail, String fix) {

  public enum Level {
    OK,
    WARN,
    FAIL
  }
}
