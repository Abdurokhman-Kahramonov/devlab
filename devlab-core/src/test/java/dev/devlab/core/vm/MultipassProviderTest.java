package dev.devlab.core.vm;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.devlab.core.engine.LogSink;
import dev.devlab.core.model.VmResources;
import dev.devlab.core.model.VmSpec;
import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class MultipassProviderTest {

  static final Path BIN = Path.of("multipass");
  final FakeCommandRunner runner = new FakeCommandRunner();
  final MultipassProvider provider = new MultipassProvider(runner, () -> Optional.of(BIN));

  static String fixture(String name) {
    try (InputStream in = MultipassProviderTest.class.getResourceAsStream("/multipass/" + name)) {
      return new String(in.readAllBytes(), StandardCharsets.UTF_8);
    } catch (IOException e) {
      throw new IllegalStateException(e);
    }
  }

  @Test
  void list_returnsOnlyDevlabVms_withPlainNames() {
    runner.ok("list --format json", fixture("list.json"));

    assertThat(provider.list())
        .containsExactly(
            new VmStatus("lab1", VmState.RUNNING, "172.23.48.12"),
            new VmStatus("lab2", VmState.STOPPED, null));
  }

  @Test
  void list_realCapturedOutput() {
    runner.ok("list", fixture("list-real-stopped.json"));

    assertThat(provider.list()).containsExactly(new VmStatus("lab1", VmState.STOPPED, null));
  }

  @Test
  void ipv4_stoppedVm_realCapturedOutput_isEmpty() {
    runner.ok("list", fixture("list-real-stopped.json"));

    assertThat(provider.ipv4("lab1")).isEmpty();
  }

  @Test
  void logLines_dropSpinnerAndControlCodes() {
    String esc = "\u001B[2K\u001B[0A\u001B[0E";

    assertThat(
            MultipassProvider.cleanForLog(esc + "Creating devlab-lab1 in zone1  /-\\|/-\\| " + esc))
        .isEqualTo("Creating devlab-lab1 in zone1");
    assertThat(MultipassProvider.cleanForLog(esc + "Snapshot taken: devlab-lab1.clean"))
        .isEqualTo("Snapshot taken: devlab-lab1.clean");
    assertThat(MultipassProvider.cleanForLog(esc + "  /-\\| " + esc)).isEmpty();
    // Real Multipass on Windows: spinner characters separated by backspaces.
    assertThat(MultipassProvider.cleanForLog("Starting devlab-lab1  \b/\b-\b\\\b|\b/\b"))
        .isEqualTo("Starting devlab-lab1");
    assertThat(MultipassProvider.cleanForLog("Launched: devlab-lab1"))
        .isEqualTo("Launched: devlab-lab1");
  }

  @Test
  void list_empty() {
    runner.ok("list", fixture("list-empty.json"));

    assertThat(provider.list()).isEmpty();
  }

  @Test
  void list_garbageOutput_givesFriendlyError() {
    runner.ok("list", "this is not json {");

    assertThatThrownBy(provider::list)
        .isInstanceOf(VmException.class)
        .hasMessageContaining("could not read");
  }

  @Test
  void ipv4_fromList_withoutCallingInfo() {
    // Multipass's info logs in to the VM and times out right after a start; list does not.
    runner.ok("list --format json", fixture("list.json"));
    runner.fail("info", "info failed: ssh ... timed out after 5000 ms");

    assertThat(provider.ipv4("lab1")).contains("172.23.48.12");
  }

  @Test
  void ipv4_badName_isRejectedBeforeAnyProcess() {
    assertThatThrownBy(() -> provider.ipv4("lab1; rm -rf /"))
        .isInstanceOf(IllegalArgumentException.class);
    assertThat(runner.calls).isEmpty();
  }

  @Test
  void ipv4_missingVm_isEmpty() {
    runner.ok("list --format json", fixture("list.json"));

    assertThat(provider.ipv4("lab9")).isEmpty();
  }

  @Test
  void launch_passesSizeAndCloudInit_asSeparateArgs(@org.junit.jupiter.api.io.TempDir Path dir)
      throws Exception {
    Path cloudInit = dir.resolve("ci.yaml");
    java.nio.file.Files.writeString(cloudInit, "#cloud-config\n");
    provider.launch(
        new VmSpec("lab1", "24.04", new VmResources(2, "2G", "15G")), cloudInit, LogSink.NONE);

    assertThat(runner.lastArgs())
        .containsSequence(
            "launch",
            "24.04",
            "--name",
            "devlab-lab1",
            "--cpus",
            "2",
            "--memory",
            "2G",
            "--disk",
            "15G",
            "--cloud-init",
            "-")
        .contains("--timeout");
    // Through stdin: snap-confined Multipass can't read ~/.devlab (a hidden folder).
    assertThat(new String(runner.lastStdin, java.nio.charset.StandardCharsets.UTF_8))
        .isEqualTo("#cloud-config\n");
  }

  @Test
  void names_areValidatedBeforeUse() {
    assertThatThrownBy(() -> provider.start("lab1; rm -rf /", LogSink.NONE))
        .isInstanceOf(IllegalArgumentException.class);
    assertThat(runner.calls).isEmpty();
  }

  @Test
  void delete_purges() {
    provider.delete("lab1", LogSink.NONE);

    assertThat(runner.lastArgs()).containsExactly("delete", "--purge", "devlab-lab1");
  }

  @Test
  void snapshotAndRestore_commands() {
    provider.snapshot("lab1", "clean", LogSink.NONE);
    assertThat(runner.lastArgs()).containsExactly("snapshot", "--name", "clean", "devlab-lab1");

    provider.restore("lab1", "clean", LogSink.NONE);
    assertThat(runner.lastArgs()).containsExactly("restore", "--destructive", "devlab-lab1.clean");
  }

  @Test
  void snapshotUnsupported_isRemembered() {
    runner.fail(
        "snapshot", "snapshot failed: Snapshots are not supported with the selected driver");

    assertThat(provider.supportsSnapshots()).isTrue();
    assertThatThrownBy(() -> provider.snapshot("lab1", "clean", LogSink.NONE))
        .isInstanceOf(VmException.SnapshotsUnsupported.class);
    assertThat(provider.supportsSnapshots()).isFalse();
  }

  @Test
  void timeout_givesFriendlyError() {
    runner.on("start", new CommandResult(-1, "", "", true));

    assertThatThrownBy(() -> provider.start("lab1", LogSink.NONE))
        .isInstanceOf(VmException.class)
        .hasMessageContaining("did not finish");
  }

  @Test
  void notInstalled_givesInstallHint() {
    MultipassProvider missing = new MultipassProvider(runner, Optional::empty);

    assertThatThrownBy(missing::list)
        .hasMessageContaining("not installed")
        .hasMessageContaining("canonical.com/multipass");
    assertThat(missing.info().version()).isEmpty();
  }

  @Test
  void info_readsVersionAndDriver() {
    runner.ok("version --format json", fixture("version.json")).ok("get local.driver", "hcs\n");

    ProviderInfo info = provider.info();

    assertThat(info.version()).isEqualTo("1.17.0+win");
    assertThat(info.driver()).isEqualTo("hcs");
  }

  @ParameterizedTest
  @CsvSource(
      delimiter = '|',
      value = {
        "list failed: cannot connect to the multipass socket | not running",
        "launch failed: Not enough disk space | Not enough free memory or disk",
        "launch failed: Please enable virtualization in BIOS | virtualization",
        "start failed: instance \"devlab-lab1\" does not exist | does not exist",
        "something odd happened | something odd happened"
      })
  void errors_areTranslated(String stderr, String expected) {
    runner.fail("start", stderr);

    assertThatThrownBy(() -> provider.start("lab1", LogSink.NONE)).hasMessageContaining(expected);
  }
}
