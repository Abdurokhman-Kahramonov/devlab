package dev.devlab.core.ssh;

import java.io.IOException;
import java.io.OutputStream;
import java.time.Duration;
import java.util.concurrent.atomic.AtomicBoolean;
import org.apache.sshd.client.channel.ChannelShell;
import org.apache.sshd.client.session.ClientSession;
import org.apache.sshd.common.channel.PtyChannelConfiguration;

/** Opens a PTY shell ({@code xterm-256color}) on a VM as user {@code learner}. */
public final class SshShellOpener implements ShellOpener {

  public static final String USER = "learner";

  private final SshClientService ssh;
  private final String user;

  public SshShellOpener(SshClientService ssh) {
    this(ssh, USER);
  }

  SshShellOpener(SshClientService ssh, String user) {
    this.ssh = ssh;
    this.user = user;
  }

  @Override
  public ShellSession open(String vm, ShellSize size, ShellListener listener) {
    ClientSession session = ssh.connect(vm, user);
    try {
      PtyChannelConfiguration pty = new PtyChannelConfiguration();
      pty.setPtyType("xterm-256color");
      pty.setPtyColumns(size.cols());
      pty.setPtyLines(size.rows());
      ChannelShell channel = session.createShellChannel(pty, java.util.Map.of());
      OutputStream toListener =
          new OutputStream() {
            @Override
            public void write(int b) {
              listener.output(new byte[] {(byte) b});
            }

            @Override
            public void write(byte[] b, int off, int len) {
              byte[] copy = new byte[len];
              System.arraycopy(b, off, copy, 0, len);
              listener.output(copy);
            }
          };
      channel.setOut(toListener);
      channel.setErr(toListener);
      channel.open().verify(Duration.ofSeconds(30));
      return new Session(session, channel, listener);
    } catch (IOException | RuntimeException e) {
      session.close(true);
      throw new SshException("Cannot open a terminal on VM '" + vm + "'.", e);
    }
  }

  private static final class Session implements ShellSession {
    private final ClientSession session;
    private final ChannelShell channel;
    private final OutputStream in;
    private final AtomicBoolean closed = new AtomicBoolean();

    Session(ClientSession session, ChannelShell channel, ShellListener listener) {
      this.session = session;
      this.channel = channel;
      this.in = channel.getInvertedIn();
      channel.addCloseFutureListener(f -> {
        if (closed.compareAndSet(false, true)) {
          session.close(true);
          listener.closed("Session ended");
        }
      });
    }

    @Override
    public void write(byte[] data) {
      try {
        in.write(data);
        in.flush();
      } catch (IOException e) {
        close();
      }
    }

    @Override
    public void resize(ShellSize size) {
      try {
        channel.sendWindowChange(size.cols(), size.rows());
      } catch (IOException e) {
        close();
      }
    }

    @Override
    public boolean isOpen() {
      return !closed.get() && channel.isOpen();
    }

    @Override
    public void close() {
      channel.close(true);
      session.close(true);
    }
  }
}
