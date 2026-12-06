package dev.devlab.core.doctor;

import java.io.IOException;
import java.lang.management.ManagementFactory;
import java.nio.file.Files;
import java.nio.file.Path;

/** Host facts the doctor needs. Interface so tests can simulate small machines. */
public interface SystemInfo {

  long totalMemoryBytes();

  int cpuCores();

  long freeDiskBytes(Path path);

  String osName();

  static SystemInfo host() {
    return new SystemInfo() {
      @Override
      public long totalMemoryBytes() {
        if (ManagementFactory.getOperatingSystemMXBean()
            instanceof com.sun.management.OperatingSystemMXBean os) {
          return os.getTotalMemorySize();
        }
        return -1;
      }

      @Override
      public int cpuCores() {
        return Runtime.getRuntime().availableProcessors();
      }

      @Override
      public long freeDiskBytes(Path path) {
        try {
          Path existing = path;
          while (existing != null && !Files.exists(existing)) {
            existing = existing.getParent();
          }
          return existing == null ? -1 : Files.getFileStore(existing).getUsableSpace();
        } catch (IOException e) {
          return -1;
        }
      }

      @Override
      public String osName() {
        return System.getProperty("os.name", "");
      }
    };
  }
}
