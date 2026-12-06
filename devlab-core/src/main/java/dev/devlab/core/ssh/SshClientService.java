package dev.devlab.core.ssh;

import dev.devlab.core.DevlabHome;
import dev.devlab.core.Ids;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.net.SocketAddress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.PublicKey;
import java.time.Duration;
import java.util.Optional;
import java.util.function.Function;
import org.apache.sshd.client.SshClient;
import org.apache.sshd.client.keyverifier.ServerKeyVerifier;
import org.apache.sshd.client.session.ClientSession;
import org.apache.sshd.common.AttributeRepository;
import org.apache.sshd.common.AttributeRepository.AttributeKey;
import org.apache.sshd.common.config.keys.KeyUtils;
import org.apache.sshd.common.config.keys.PublicKeyEntry;

/**
 * One MINA {@link SshClient} for all VMs. Host keys are pinned per VM name in {@code
 * ~/.devlab/ssh/known_hosts/<vm>}: the first key seen is stored, later connections must present the
 * same key. When devlab relaunches a VM it calls {@link #forget(String)} so the new VM's key is
 * accepted. IP addresses are looked up on every connect because they change after host reboots.
 */
public final class SshClientService implements AutoCloseable {

  static final AttributeKey<String> VM_NAME = new AttributeKey<>();

  private final DevlabHome home;
  private final SshKeyManager keys;
  private final Function<String, Optional<String>> addressOf;
  private final int port;
  private final Duration connectTimeout;
  private final SshClient client;

  public SshClientService(
      DevlabHome home, SshKeyManager keys, Function<String, Optional<String>> addressOf) {
    this(home, keys, addressOf, 22, Duration.ofSeconds(20));
  }

  SshClientService(
      DevlabHome home,
      SshKeyManager keys,
      Function<String, Optional<String>> addressOf,
      int port,
      Duration connectTimeout) {
    this.home = home;
    this.keys = keys;
    this.addressOf = addressOf;
    this.port = port;
    this.connectTimeout = connectTimeout;
    this.client = SshClient.setUpDefaultClient();
    this.client.setServerKeyVerifier(new PinnedPerVm());
    this.client.start();
  }

  /** Opens an authenticated session. The caller closes it. */
  public ClientSession connect(String vm, String user) {
    Ids.requireVmName(vm);
    String host =
        addressOf
            .apply(vm)
            .orElseThrow(() ->
                new SshException(
                    "VM '"
                        + vm
                        + "' has no IP address yet. Make sure it is running (VMs page), then try again."));
    try {
      ClientSession session =
          client
              .connect(user, host, port, AttributeRepository.ofKeyValuePair(VM_NAME, vm))
              .verify(connectTimeout)
              .getSession();
      try {
        session.addPublicKeyIdentity(keys.keyPair());
        session.auth().verify(connectTimeout);
        return session;
      } catch (IOException | RuntimeException e) {
        session.close(true);
        throw e;
      }
    } catch (IOException e) {
      throw new SshException(
          "Cannot connect to VM '"
              + vm
              + "' over SSH. If it was just created, wait a minute; otherwise reset the lab.",
          e);
    }
  }

  /** Drops the pinned host key of a VM that was deleted or recreated. */
  public void forget(String vm) {
    try {
      Files.deleteIfExists(knownHostFile(vm));
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  Path knownHostFile(String vm) {
    return home.knownHostsDir().resolve(Ids.requireVmName(vm));
  }

  @Override
  public void close() {
    client.stop();
  }

  private final class PinnedPerVm implements ServerKeyVerifier {
    @Override
    public boolean verifyServerKey(
        ClientSession session, SocketAddress remote, PublicKey serverKey) {
      String vm =
          session.getConnectionContext() == null
              ? null
              : session.getConnectionContext().getAttribute(VM_NAME);
      if (vm == null) {
        return false;
      }
      Path file = knownHostFile(vm);
      try {
        if (!Files.exists(file)) {
          Files.createDirectories(file.getParent());
          Files.writeString(
              file, PublicKeyEntry.toString(serverKey) + "\n", StandardCharsets.US_ASCII);
          return true;
        }
        String line = Files.readString(file, StandardCharsets.US_ASCII).trim();
        PublicKey pinned =
            PublicKeyEntry.parsePublicKeyEntry(line).resolvePublicKey(null, null, null);
        return KeyUtils.compareKeys(pinned, serverKey);
      } catch (IOException | java.security.GeneralSecurityException | RuntimeException e) {
        return false;
      }
    }
  }
}
