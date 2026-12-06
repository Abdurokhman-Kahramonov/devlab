package dev.devlab.core.doctor;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.doctor.DoctorCheck.Level;
import dev.devlab.core.engine.LogSink;
import dev.devlab.core.model.VmSpec;
import dev.devlab.core.model.VmStatus;
import dev.devlab.core.vm.ProviderInfo;
import dev.devlab.core.vm.VmException;
import dev.devlab.core.vm.VmProvider;
import java.nio.file.Path;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class DoctorServiceTest {

  static final long GB = DoctorService.GB;

  record Sys(long ram, int cores, long disk, String os) implements SystemInfo {
    @Override
    public long totalMemoryBytes() {
      return ram;
    }

    @Override
    public int cpuCores() {
      return cores;
    }

    @Override
    public long freeDiskBytes(Path path) {
      return disk;
    }

    @Override
    public String osName() {
      return os;
    }
  }

  static VmProvider provider(ProviderInfo info, boolean daemonUp) {
    return new VmProvider() {
      public List<VmStatus> list() {
        if (!daemonUp) {
          throw new VmException("Multipass is not running.");
        }
        return List.of();
      }

      public void launch(VmSpec spec, Path cloudInit, LogSink log) {}

      public void start(String name, LogSink log) {}

      public void stop(String name, LogSink log) {}

      public void delete(String name, LogSink log) {}

      public boolean supportsSnapshots() {
        return true;
      }

      public void snapshot(String name, String snapshot, LogSink log) {}

      public void restore(String name, String snapshot, LogSink log) {}

      public Optional<String> ipv4(String name) {
        return Optional.empty();
      }

      public ProviderInfo info() {
        return info;
      }
    };
  }

  static final ProviderInfo OK_INFO =
      new ProviderInfo("Multipass", "1.17.0+win", "1.17.0+win", "hcs", "C:/mp.exe");

  DoctorReport run(ProviderInfo info, boolean up, Sys sys) {
    return new DoctorService(provider(info, up), sys, Path.of("."), () -> true).run();
  }

  Level level(DoctorReport r, String id) {
    return r.checks().stream().filter(c -> c.id().equals(id)).findFirst().orElseThrow().level();
  }

  @Test
  void healthyMachine() {
    DoctorReport r = run(OK_INFO, true, new Sys(32 * GB, 8, 200 * GB, "Windows 11"));

    assertThat(r.hasBlockingFailures()).isFalse();
    assertThat(r.checks()).allSatisfy(c -> assertThat(c.level()).isEqualTo(Level.OK));
    assertThat(r.recommendedProfile()).isEqualTo("standard");
  }

  @Test
  void multipassMissing_isBlocking_withOsSpecificHint() {
    ProviderInfo none = new ProviderInfo("Multipass", "", "", "", "");

    DoctorReport mac = run(none, false, new Sys(16 * GB, 8, 100 * GB, "Mac OS X"));
    DoctorReport linux = run(none, false, new Sys(16 * GB, 8, 100 * GB, "Linux"));

    assertThat(mac.hasBlockingFailures()).isTrue();
    assertThat(mac.checks().getFirst().fix()).contains("brew install --cask multipass");
    assertThat(linux.checks().getFirst().fix()).contains("snap install multipass");
  }

  @Test
  void daemonDown_isBlocking() {
    DoctorReport r = run(OK_INFO, false, new Sys(16 * GB, 8, 100 * GB, "Windows 11"));

    assertThat(level(r, "multipass-daemon")).isEqualTo(Level.FAIL);
  }

  @Test
  void oldMultipassOnWindows_warns() {
    ProviderInfo old =
        new ProviderInfo("Multipass", "1.14.1+win", "1.14.1+win", "hyperv", "C:/mp.exe");

    assertThat(level(run(old, true, new Sys(16 * GB, 8, 100 * GB, "Windows 10")), "multipass"))
        .isEqualTo(Level.WARN);
  }

  @Test
  void smallMachine_getsLiteProfile_andWarnings() {
    DoctorReport r = run(OK_INFO, true, new Sys((long) (7.8 * GB), 2, 20 * GB, "Linux"));

    assertThat(r.recommendedProfile()).isEqualTo("lite");
    assertThat(level(r, "ram")).isEqualTo(Level.WARN);
    assertThat(level(r, "cpu")).isEqualTo(Level.WARN);
    assertThat(level(r, "disk")).isEqualTo(Level.WARN);
    assertThat(r.hasBlockingFailures()).isFalse();
  }

  @Test
  void tooLittleRamOrDisk_isBlocking() {
    assertThat(level(run(OK_INFO, true, new Sys(4 * GB, 4, 100 * GB, "Linux")), "ram"))
        .isEqualTo(Level.FAIL);
    assertThat(level(run(OK_INFO, true, new Sys(16 * GB, 4, 5 * GB, "Linux")), "disk"))
        .isEqualTo(Level.FAIL);
  }

  @Test
  void versionCompare() {
    assertThat(DoctorService.compareVersions("1.17.0+win", "1.17")).isZero();
    assertThat(DoctorService.compareVersions("1.9.2", "1.17")).isNegative();
    assertThat(DoctorService.compareVersions("2.0", "1.17")).isPositive();
  }
}
