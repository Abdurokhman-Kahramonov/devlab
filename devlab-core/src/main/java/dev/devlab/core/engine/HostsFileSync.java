package dev.devlab.core.engine;

import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import dev.devlab.core.ssh.ExecResult;
import dev.devlab.core.ssh.RemoteExec;
import dev.devlab.core.ssh.SshException;
import dev.devlab.core.vm.VmProvider;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.stream.Collectors;

/**
 * Writes the names and current IPs of all running devlab VMs into a managed block of every lab VM's
 * {@code /etc/hosts}, so configs can say {@code web1} instead of an IP that changes after a host
 * reboot (project.md design rule 4).
 */
public final class HostsFileSync {

  static final String BEGIN = "# BEGIN devlab";
  static final String END = "# END devlab";
  static final String BLOCK_FILE = "/opt/devlab/hosts.block";
  static final String APPLY =
      "sed -i '/^# BEGIN devlab$/,/^# END devlab$/d' /etc/hosts && cat "
          + BLOCK_FILE
          + " >> /etc/hosts";

  private final VmProvider vms;
  private final RemoteExec remote;

  public HostsFileSync(VmProvider vms, RemoteExec remote) {
    this.vms = vms;
    this.remote = remote;
  }

  public void sync(List<String> labVms, LogSink log) {
    List<VmStatus> entries = new ArrayList<>();
    for (VmStatus v : vms.list()) {
      if (v.state() != VmState.RUNNING) {
        continue;
      }
      String ip = v.ipv4() != null ? v.ipv4() : vms.ipv4(v.name()).orElse(null);
      if (ip != null) {
        entries.add(new VmStatus(v.name(), v.state(), ip));
      }
    }
    String block = block(entries);
    log.line("Updating /etc/hosts on " + String.join(", ", labVms) + "...");
    for (String vm : labVms) {
      remote.upload(vm, BLOCK_FILE, block.getBytes(StandardCharsets.UTF_8), 0644);
      ExecResult r = remote.exec(vm, APPLY, Duration.ofSeconds(30), LogSink.NONE);
      if (!r.ok()) {
        throw new SshException("Could not update /etc/hosts on VM '" + vm + "'. Try Reset.");
      }
    }
  }

  static String block(List<VmStatus> vms) {
    return BEGIN
        + "\n"
        + vms.stream()
            .map(v -> v.ipv4() + " " + v.name())
            .collect(Collectors.joining("\n", "", vms.isEmpty() ? "" : "\n"))
        + END
        + "\n";
  }
}
