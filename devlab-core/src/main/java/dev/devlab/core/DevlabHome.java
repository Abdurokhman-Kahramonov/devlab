package dev.devlab.core;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.AclEntry;
import java.nio.file.attribute.AclEntryPermission;
import java.nio.file.attribute.AclEntryType;
import java.nio.file.attribute.AclFileAttributeView;
import java.nio.file.attribute.PosixFileAttributeView;
import java.nio.file.attribute.PosixFilePermissions;
import java.nio.file.attribute.UserPrincipal;
import java.util.EnumSet;
import java.util.List;

/**
 * The devlab data directory ({@code ~/.devlab}, project.md 8.10). Override with the system property
 * {@code devlab.home} (used by tests and portable installs).
 */
public record DevlabHome(Path root) {

  public static final String PROPERTY = "devlab.home";

  public DevlabHome {
    root = root.toAbsolutePath().normalize();
  }

  public static DevlabHome resolveDefault() {
    String override = System.getProperty(PROPERTY);
    if (override != null && !override.isBlank()) {
      return new DevlabHome(Path.of(override));
    }
    return new DevlabHome(Path.of(System.getProperty("user.home"), ".devlab"));
  }

  public Path configFile() {
    return root.resolve("config.yaml");
  }

  public Path progressFile() {
    return root.resolve("progress.json");
  }

  public Path sessionFile() {
    return root.resolve("session.json");
  }

  public Path sshDir() {
    return root.resolve("ssh");
  }

  public Path knownHostsDir() {
    return sshDir().resolve("known_hosts");
  }

  public Path logsDir() {
    return root.resolve("logs");
  }

  public Path cloudInitDir() {
    return root.resolve("cloud-init");
  }

  /** Creates the directory tree. Safe to call repeatedly. */
  public DevlabHome ensureDirs() {
    try {
      Files.createDirectories(root);
      Files.createDirectories(knownHostsDir());
      Files.createDirectories(logsDir());
      Files.createDirectories(cloudInitDir());
      // Owner-only: logs may hold details of the learner's work, session.json the API token.
      restrictToOwner(root);
      restrictToOwner(logsDir());
      restrictToOwner(sshDir());
      return this;
    } catch (IOException e) {
      throw new UncheckedIOException("Cannot create devlab data folder " + root, e);
    }
  }

  /**
   * Makes a file or directory readable only by the current user: POSIX {@code 600}/{@code 700}, or
   * a Windows ACL with a single entry for the owner. Used for the SSH private key and the session
   * token.
   */
  public static void restrictToOwner(Path path) throws IOException {
    PosixFileAttributeView posix = Files.getFileAttributeView(path, PosixFileAttributeView.class);
    if (posix != null) {
      posix.setPermissions(
          PosixFilePermissions.fromString(Files.isDirectory(path) ? "rwx------" : "rw-------"));
      return;
    }
    AclFileAttributeView acl = Files.getFileAttributeView(path, AclFileAttributeView.class);
    if (acl != null) {
      UserPrincipal owner = acl.getOwner();
      AclEntry ownerOnly =
          AclEntry.newBuilder()
              .setType(AclEntryType.ALLOW)
              .setPrincipal(owner)
              .setPermissions(EnumSet.allOf(AclEntryPermission.class))
              .build();
      acl.setAcl(List.of(ownerOnly));
    }
  }
}
