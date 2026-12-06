package dev.devlab.app.terminal;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.when;

import dev.devlab.app.TestHome;
import dev.devlab.app.TestVms;
import dev.devlab.app.security.SessionToken;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.ssh.ShellListener;
import dev.devlab.core.ssh.ShellSession;
import dev.devlab.core.ssh.ShellSize;
import dev.devlab.core.vm.VmProvider;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/** WebSocket ↔ shell bridge, end to end through the real server with a fake shell. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class TerminalTest {

  @DynamicPropertySource
  static void home(DynamicPropertyRegistry registry) {
    TestHome.register(registry);
  }

  @Value("${local.server.port}")
  int port;

  @Autowired SessionToken token;
  @MockitoBean LabEngine engine;
  @MockitoBean VmProvider vms;

  final FakeShell shell = new FakeShell();
  final AtomicReference<ShellListener> listener = new AtomicReference<>();
  final AtomicReference<ShellSize> openedWith = new AtomicReference<>();

  @BeforeEach
  void fakeShell() {
    TestVms.healthy(vms);
    when(engine.openShell(eq("lab1"), any(), any()))
        .thenAnswer(inv -> {
          openedWith.set(inv.getArgument(1));
          listener.set(inv.getArgument(2));
          return shell;
        });
  }

  static final class FakeShell implements ShellSession {
    final BlockingQueue<String> written = new LinkedBlockingQueue<>();
    final List<ShellSize> sizes = new CopyOnWriteArrayList<>();
    volatile boolean closed;

    @Override
    public void write(byte[] data) {
      written.add(new String(data, StandardCharsets.UTF_8));
    }

    @Override
    public void resize(ShellSize size) {
      sizes.add(size);
    }

    @Override
    public boolean isOpen() {
      return !closed;
    }

    @Override
    public void close() {
      closed = true;
    }
  }

  static final class Client implements WebSocket.Listener {
    final BlockingQueue<String> received = new LinkedBlockingQueue<>();
    final CompletableFuture<Integer> closeCode = new CompletableFuture<>();

    @Override
    public CompletionStage<?> onBinary(WebSocket ws, ByteBuffer data, boolean last) {
      byte[] b = new byte[data.remaining()];
      data.get(b);
      received.add(new String(b, StandardCharsets.UTF_8));
      ws.request(1);
      return null;
    }

    @Override
    public CompletionStage<?> onClose(WebSocket ws, int statusCode, String reason) {
      closeCode.complete(statusCode);
      return null;
    }
  }

  WebSocket connect(String query, String origin, boolean withCookie, Client client) {
    WebSocket.Builder b =
        HttpClient.newHttpClient().newWebSocketBuilder().connectTimeout(Duration.ofSeconds(5));
    if (origin != null) {
      b.header("Origin", origin);
    }
    if (withCookie) {
      b.header("Cookie", SessionToken.COOKIE + "=" + token.cookieValue());
    }
    return b.buildAsync(URI.create("ws://127.0.0.1:" + port + "/ws/terminal?" + query), client)
        .orTimeout(10, TimeUnit.SECONDS)
        .join();
  }

  String self() {
    return "http://127.0.0.1:" + port;
  }

  @Test
  void keystrokesOutputAndResize_flowBothWays() throws Exception {
    Client client = new Client();
    WebSocket ws = connect("vm=lab1&cols=100&rows=30", self(), true, client);
    awaitTrue(() -> listener.get() != null);

    assertThat(openedWith.get()).isEqualTo(new ShellSize(100, 30));
    ws.sendBinary(ByteBuffer.wrap("ls\r".getBytes(StandardCharsets.UTF_8)), true).join();
    assertThat(shell.written.poll(5, TimeUnit.SECONDS)).isEqualTo("ls\r");

    listener.get().output("file.txt\r\n".getBytes(StandardCharsets.UTF_8));
    assertThat(client.received.poll(5, TimeUnit.SECONDS)).isEqualTo("file.txt\r\n");

    ws.sendText("{\"type\":\"resize\",\"cols\":80,\"rows\":24}", true).join();
    awaitTrue(() -> shell.sizes.contains(new ShellSize(80, 24)));
  }

  @Test
  void shellEnding_closesSocketWith4000() throws Exception {
    Client client = new Client();
    connect("vm=lab1", self(), true, client);
    awaitTrue(() -> listener.get() != null);

    listener.get().closed("exit");

    assertThat(client.closeCode.get(5, TimeUnit.SECONDS)).isEqualTo(4000);
  }

  @Test
  void browserClosing_closesShell() throws Exception {
    Client client = new Client();
    WebSocket ws = connect("vm=lab1", self(), true, client);
    awaitTrue(() -> listener.get() != null);

    ws.sendClose(WebSocket.NORMAL_CLOSURE, "bye").join();

    awaitTrue(() -> shell.closed);
  }

  @Test
  void invalidVmName_isRefused() throws Exception {
    Client client = new Client();
    connect("vm=..%2Fetc", self(), true, client);

    assertThat(client.closeCode.get(5, TimeUnit.SECONDS)).isEqualTo(1008);
  }

  @Test
  void handshake_withoutCookie_isRejected() {
    assertThat(handshakeStatus(() -> connect("vm=lab1", self(), false, new Client())))
        .isIn(401, 403);
    assertThat(listener.get()).isNull();
  }

  @Test
  void handshake_fromForeignOrigin_isRejected() {
    assertThat(handshakeStatus(() -> connect("vm=lab1", "http://evil.example", true, new Client())))
        .isIn(401, 403);
    assertThat(listener.get()).isNull();
  }

  @Test
  void handshake_withoutOrigin_isRejected() {
    assertThat(handshakeStatus(() -> connect("vm=lab1", null, true, new Client()))).isIn(401, 403);
    assertThat(listener.get()).isNull();
  }

  /** The HTTP status of a refused WebSocket handshake. */
  static int handshakeStatus(Runnable connect) {
    try {
      connect.run();
    } catch (RuntimeException e) {
      for (Throwable t = e; t != null; t = t.getCause()) {
        if (t instanceof java.net.http.WebSocketHandshakeException h) {
          return h.getResponse().statusCode();
        }
      }
      throw e;
    }
    throw new AssertionError("handshake was accepted");
  }

  static void awaitTrue(java.util.function.BooleanSupplier condition) throws InterruptedException {
    long until = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
    while (!condition.getAsBoolean()) {
      assertThat(System.nanoTime()).as("condition not met in time").isLessThan(until);
      Thread.sleep(20);
    }
  }
}
