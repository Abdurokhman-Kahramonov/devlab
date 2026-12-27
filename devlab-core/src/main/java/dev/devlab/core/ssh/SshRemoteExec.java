package dev.devlab.core.ssh;

import dev.devlab.core.engine.LogSink;
import java.io.IOException;
import java.io.OutputStream;
import java.time.Duration;
import java.util.EnumSet;
import java.util.Set;
import org.apache.sshd.client.channel.ChannelExec;
import org.apache.sshd.client.channel.ClientChannelEvent;
import org.apache.sshd.client.session.ClientSession;
import org.apache.sshd.core.CoreModuleProperties;
import org.apache.sshd.sftp.client.SftpClient;
import org.apache.sshd.sftp.client.SftpClientFactory;

/** {@link RemoteExec} over SSH as root, with SFTP for uploads. One session per call. */
public final class SshRemoteExec implements RemoteExec {

  static final String USER = "root";

  private final SshClientService ssh;

  public SshRemoteExec(SshClientService ssh) {
    this.ssh = ssh;
  }

  @Override
  public ExecResult exec(String vm, String command, Duration timeout, LogSink log) {
    StringBuilder output = new StringBuilder();
    try (ClientSession session = ssh.connect(vm, USER);
        LineOutputStream out = new LineOutputStream(log, output);
        ChannelExec channel = session.createExecChannel(command)) {
      // MINA closes a session after 10 minutes without a message from the VM, but a command may be
      // quiet for longer (one big download): its own timeout is the limit.
      CoreModuleProperties.IDLE_TIMEOUT.set(session, timeout.plusMinutes(1));
      channel.setOut(out);
      channel.setErr(out);
      channel.open().verify(Duration.ofSeconds(30));
      Set<ClientChannelEvent> events =
          channel.waitFor(EnumSet.of(ClientChannelEvent.CLOSED), timeout);
      if (events.contains(ClientChannelEvent.TIMEOUT)) {
        channel.close(true);
        out.close();
        return new ExecResult(-1, output.toString(), true);
      }
      out.close();
      Integer status = channel.getExitStatus();
      return new ExecResult(status == null ? -1 : status, output.toString(), false);
    } catch (IOException e) {
      throw new SshException(
          "Lost the SSH connection to VM '" + vm + "' while running a command.", e);
    }
  }

  @Override
  public void upload(String vm, String remotePath, byte[] content, int permissions) {
    if (!remotePath.startsWith("/") || remotePath.contains("..")) {
      throw new IllegalArgumentException(
          "Remote path must be absolute without '..': " + remotePath);
    }
    try (ClientSession session = ssh.connect(vm, USER);
        SftpClient sftp = SftpClientFactory.instance().createSftpClient(session)) {
      mkdirs(sftp, remotePath.substring(0, remotePath.lastIndexOf('/')));
      try (OutputStream out = sftp.write(remotePath)) {
        out.write(content);
      }
      SftpClient.Attributes attrs = new SftpClient.Attributes();
      attrs.setPermissions(permissions);
      sftp.setStat(remotePath, attrs);
    } catch (IOException e) {
      throw new SshException("Cannot copy " + remotePath + " into VM '" + vm + "'.", e);
    }
  }

  private static void mkdirs(SftpClient sftp, String dir) throws IOException {
    if (dir.isEmpty()) {
      return;
    }
    StringBuilder current = new StringBuilder();
    for (String part : dir.substring(1).split("/")) {
      current.append('/').append(part);
      try {
        sftp.stat(current.toString());
      } catch (IOException missing) {
        sftp.mkdir(current.toString());
      }
    }
  }
}
