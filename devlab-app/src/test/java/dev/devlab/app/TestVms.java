package dev.devlab.app;

import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.when;

import dev.devlab.core.vm.ProviderInfo;
import dev.devlab.core.vm.VmProvider;
import java.util.List;
import java.util.Optional;

/** App tests replace Multipass with a Mockito mock ({@code @MockitoBean VmProvider}). */
public final class TestVms {

  private TestVms() {}

  /** A healthy Multipass with no VMs. */
  public static void healthy(VmProvider vms) {
    when(vms.info())
        .thenReturn(
            new ProviderInfo("Multipass", "1.17.0", "1.17.0", "qemu", "/usr/bin/multipass"));
    when(vms.list()).thenReturn(List.of());
    when(vms.ipv4(anyString())).thenReturn(Optional.empty());
    when(vms.supportsSnapshots()).thenReturn(true);
  }

  /** Multipass not installed. */
  public static void missing(VmProvider vms) {
    when(vms.info()).thenReturn(new ProviderInfo("Multipass", "", "", "", ""));
    when(vms.list()).thenThrow(new dev.devlab.core.vm.VmException("Multipass is not installed."));
  }
}
