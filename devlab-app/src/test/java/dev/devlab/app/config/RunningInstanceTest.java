package dev.devlab.app.config;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.InetAddress;
import java.net.ServerSocket;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class RunningInstanceTest {

  static final String TOKEN = "abcdefghijklmnopqrstuvwxyz012345";

  @TempDir Path dir;

  Path session(int port, long pid, String token) throws Exception {
    Path f = dir.resolve("session.json");
    Files.writeString(f, "{\"port\":" + port + ",\"token\":\"" + token + "\",\"pid\":" + pid + "}");
    return f;
  }

  /** A live process that isn't this JVM. */
  static long otherLivePid() {
    return ProcessHandle.current().parent().orElseThrow().pid();
  }

  @Test
  void liveInstance_isFound() throws Exception {
    try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
      Path f = session(server.getLocalPort(), otherLivePid(), TOKEN);

      assertThat(RunningInstance.find(f))
          .hasValueSatisfying(uri ->
              assertThat(uri.toString())
                  .isEqualTo("http://127.0.0.1:" + server.getLocalPort() + "/?token=" + TOKEN));
    }
  }

  @Test
  void nothingListening_isStale() throws Exception {
    int port;
    try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
      port = server.getLocalPort();
    }

    assertThat(RunningInstance.find(session(port, otherLivePid(), TOKEN))).isEmpty();
  }

  @Test
  void deadPid_isStale() throws Exception {
    try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
      assertThat(RunningInstance.find(session(server.getLocalPort(), Long.MAX_VALUE - 7, TOKEN)))
          .isEmpty();
    }
  }

  @Test
  void missingOrDamagedOrOddFile_isIgnored() throws Exception {
    assertThat(RunningInstance.find(dir.resolve("nope.json"))).isEmpty();
    Files.writeString(dir.resolve("bad.json"), "{not json");
    assertThat(RunningInstance.find(dir.resolve("bad.json"))).isEmpty();
    try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getLoopbackAddress())) {
      assertThat(
              RunningInstance.find(session(server.getLocalPort(), otherLivePid(), "x\"><script>")))
          .isEmpty();
    }
  }
}
