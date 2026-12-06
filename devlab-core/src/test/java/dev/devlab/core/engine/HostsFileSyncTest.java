package dev.devlab.core.engine;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.model.VmState;
import java.util.List;
import org.junit.jupiter.api.Test;

class HostsFileSyncTest {

  @Test
  void writesAllRunningVms_toEveryLabVm() {
    FakeVmProvider vms =
        new FakeVmProvider()
            .with("lb", VmState.RUNNING)
            .with("web1", VmState.RUNNING)
            .with("db", VmState.STOPPED);
    FakeRemoteExec remote = new FakeRemoteExec();

    new HostsFileSync(vms, remote).sync(List.of("lb", "web1"), LogSink.NONE);

    String block = remote.uploads.get("lb:" + HostsFileSync.BLOCK_FILE);
    assertThat(block).isEqualTo("# BEGIN devlab\n10.0.0.10 lb\n10.0.0.11 web1\n# END devlab\n");
    assertThat(remote.uploads.get("web1:" + HostsFileSync.BLOCK_FILE)).isEqualTo(block);
    assertThat(remote.commands)
        .containsExactly("lb: " + HostsFileSync.APPLY, "web1: " + HostsFileSync.APPLY);
  }
}
