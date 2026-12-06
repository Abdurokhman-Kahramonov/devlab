package dev.devlab.core.ssh;

import dev.devlab.core.DevlabHome;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.security.GeneralSecurityException;
import java.security.KeyPair;
import java.util.Iterator;
import org.apache.sshd.common.NamedResource;
import org.apache.sshd.common.config.keys.KeyUtils;
import org.apache.sshd.common.config.keys.PublicKeyEntry;
import org.apache.sshd.common.config.keys.writer.openssh.OpenSSHKeyPairResourceWriter;
import org.apache.sshd.common.keyprovider.KeyPairProvider;
import org.apache.sshd.common.util.security.SecurityUtils;

/**
 * devlab's own SSH key ({@code ~/.devlab/ssh/id_ed25519}, OpenSSH format). Generated on first use;
 * the public key is injected into every VM by cloud-init. The private key file is readable only by
 * the current user and is never logged or sent to the browser.
 */
public final class SshKeyManager {

  static final String COMMENT = "devlab";

  private final Path privateKey;
  private final Path publicKey;
  private volatile KeyPair cached;

  public SshKeyManager(DevlabHome home) {
    this.privateKey = home.sshDir().resolve("id_ed25519");
    this.publicKey = home.sshDir().resolve("id_ed25519.pub");
  }

  public boolean exists() {
    return Files.isRegularFile(privateKey) && Files.isRegularFile(publicKey);
  }

  public Path privateKeyFile() {
    return privateKey;
  }

  /** Loads the key pair, generating it first if it doesn't exist yet. */
  public synchronized KeyPair keyPair() {
    if (cached == null) {
      cached = exists() ? load() : generate();
    }
    return cached;
  }

  /** {@code ssh-ed25519 AAAA... devlab}, for authorized_keys. */
  public String publicKeyLine() {
    return PublicKeyEntry.toString(keyPair().getPublic()) + " " + COMMENT;
  }

  private KeyPair generate() {
    try {
      KeyPair kp = KeyUtils.generateKeyPair(KeyPairProvider.SSH_ED25519, 256);
      Files.createDirectories(privateKey.getParent());
      DevlabHome.restrictToOwner(privateKey.getParent());
      // Write to a temp file that is restricted *before* it holds the key, then move into place.
      Path tmp = Files.createTempFile(privateKey.getParent(), "id_ed25519", ".tmp");
      DevlabHome.restrictToOwner(tmp);
      try (OutputStream out = Files.newOutputStream(tmp)) {
        OpenSSHKeyPairResourceWriter.INSTANCE.writePrivateKey(kp, COMMENT, null, out);
      }
      Files.move(
          tmp, privateKey, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
      Files.writeString(
          publicKey,
          PublicKeyEntry.toString(kp.getPublic()) + " " + COMMENT + "\n",
          StandardCharsets.US_ASCII);
      return kp;
    } catch (IOException e) {
      throw new UncheckedIOException(
          "Cannot create devlab's SSH key in " + privateKey.getParent(), e);
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException("Cannot generate an Ed25519 key", e);
    }
  }

  private KeyPair load() {
    try (InputStream in = Files.newInputStream(privateKey)) {
      Iterable<KeyPair> pairs =
          SecurityUtils.loadKeyPairIdentities(
              null, NamedResource.ofName(privateKey.toString()), in, null);
      Iterator<KeyPair> it = pairs == null ? null : pairs.iterator();
      if (it == null || !it.hasNext()) {
        throw new IllegalStateException(
            "devlab's SSH key "
                + privateKey
                + " is empty or damaged. Delete the ssh folder and reset your labs.");
      }
      return it.next();
    } catch (IOException | GeneralSecurityException e) {
      throw new IllegalStateException(
          "Cannot read devlab's SSH key "
              + privateKey
              + ". Delete the ssh folder and reset your labs.",
          e);
    }
  }
}
