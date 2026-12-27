package dev.devlab.core.ssh;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.security.PublicKey;
import java.util.List;
import org.apache.sshd.common.config.keys.KeyUtils;
import org.apache.sshd.common.file.virtualfs.VirtualFileSystemFactory;
import org.apache.sshd.server.Environment;
import org.apache.sshd.server.ExitCallback;
import org.apache.sshd.server.SshServer;
import org.apache.sshd.server.channel.ChannelSession;
import org.apache.sshd.server.command.Command;
import org.apache.sshd.server.keyprovider.SimpleGeneratorHostKeyProvider;
import org.apache.sshd.sftp.server.SftpSubsystemFactory;

/**
 * In-process SSH server on 127.0.0.1 standing in for a VM. Understands a few commands: {@code echo
 * <text>}, {@code exit <n>}, {@code quiet <ms>} (says nothing, then ends with 7), {@code sleep}
 * (never returns); the shell echoes input until "exit". SFTP is rooted at a temp folder.
 */
final class TestSshServer implements AutoCloseable {

  final SshServer sshd;

  TestSshServer(Path hostKey, Path sftpRoot, PublicKey allowedKey) throws IOException {
    sshd = SshServer.setUpDefaultServer();
    sshd.setHost("127.0.0.1");
    sshd.setPort(0);
    sshd.setKeyPairProvider(new SimpleGeneratorHostKeyProvider(hostKey));
    sshd.setPublickeyAuthenticator((user, key, session) -> KeyUtils.compareKeys(key, allowedKey));
    sshd.setCommandFactory((channel, command) -> new Scripted(command));
    sshd.setShellFactory(channel -> new EchoShell());
    sshd.setSubsystemFactories(List.of(new SftpSubsystemFactory()));
    sshd.setFileSystemFactory(new VirtualFileSystemFactory(sftpRoot));
    sshd.start();
  }

  int port() {
    return sshd.getPort();
  }

  @Override
  public void close() throws IOException {
    sshd.stop(true);
  }

  private abstract static class Base implements Command {
    InputStream in;
    OutputStream out;
    ExitCallback exit;
    Thread thread;

    @Override
    public void setInputStream(InputStream in) {
      this.in = in;
    }

    @Override
    public void setOutputStream(OutputStream out) {
      this.out = out;
    }

    @Override
    public void setErrorStream(OutputStream err) {}

    @Override
    public void setExitCallback(ExitCallback callback) {
      this.exit = callback;
    }

    @Override
    public void start(ChannelSession channel, Environment env) {
      thread = Thread.ofVirtual().start(this::runSafely);
    }

    private void runSafely() {
      try {
        exit.onExit(run());
      } catch (Exception e) {
        exit.onExit(255);
      }
    }

    abstract int run() throws Exception;

    @Override
    public void destroy(ChannelSession channel) {
      if (thread != null) {
        thread.interrupt();
      }
    }
  }

  private static final class Scripted extends Base {
    private final String command;

    Scripted(String command) {
      this.command = command;
    }

    @Override
    int run() throws Exception {
      if (command.startsWith("echo ")) {
        for (String line : command.substring(5).split("\\\\n")) {
          out.write((line + "\n").getBytes(StandardCharsets.UTF_8));
        }
        out.flush();
        return 0;
      }
      if (command.startsWith("exit ")) {
        return Integer.parseInt(command.substring(5).trim());
      }
      if (command.startsWith("quiet ")) {
        Thread.sleep(Long.parseLong(command.substring(6).trim()));
        return 7;
      }
      if (command.equals("sleep")) {
        Thread.sleep(60_000);
      }
      return 127;
    }
  }

  private static final class EchoShell extends Base {
    @Override
    int run() throws Exception {
      byte[] buf = new byte[256];
      StringBuilder line = new StringBuilder();
      int n;
      while ((n = in.read(buf)) > 0) {
        out.write(buf, 0, n);
        out.flush();
        line.append(new String(buf, 0, n, StandardCharsets.UTF_8));
        if (line.toString().contains("exit\n")) {
          return 0;
        }
      }
      return 0;
    }
  }
}
