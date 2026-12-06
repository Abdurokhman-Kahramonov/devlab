package dev.devlab.app.terminal;

import dev.devlab.core.Ids;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.engine.LearnerFacingException;
import dev.devlab.core.ssh.ShellListener;
import dev.devlab.core.ssh.ShellSession;
import dev.devlab.core.ssh.ShellSize;
import dev.devlab.core.ssh.SshException;
import java.io.IOException;
import java.net.URI;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.BinaryMessage;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.AbstractWebSocketHandler;
import org.springframework.web.socket.handler.ConcurrentWebSocketSessionDecorator;
import org.springframework.web.util.UriComponentsBuilder;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * Browser terminal ↔ SSH PTY (project.md 9.3). Binary frames from the browser are keystrokes; text
 * frames are JSON control messages ({@code {"type":"resize","cols":..,"rows":..}}). Shell output
 * goes back as binary frames.
 */
@Component
public class TerminalWebSocketHandler extends AbstractWebSocketHandler {

  static final String SHELL = "devlab.shell";
  static final CloseStatus SESSION_ENDED = new CloseStatus(4000, "Session ended");
  static final CloseStatus CANNOT_OPEN = new CloseStatus(4001, "Cannot open terminal");
  private static final Logger log = LoggerFactory.getLogger(TerminalWebSocketHandler.class);

  private final LabEngine engine;
  private final JsonMapper json = JsonMapper.builder().build();

  public TerminalWebSocketHandler(LabEngine engine) {
    this.engine = engine;
  }

  @Override
  public void afterConnectionEstablished(WebSocketSession raw) throws IOException {
    WebSocketSession ws = new ConcurrentWebSocketSessionDecorator(raw, 10_000, 1024 * 1024);
    Map<String, String> q = query(raw.getUri());
    String vm = q.get("vm");
    if (!Ids.isVmName(vm)) {
      raw.close(CloseStatus.POLICY_VIOLATION);
      return;
    }
    ShellSize size = new ShellSize(intOr(q.get("cols"), 120), intOr(q.get("rows"), 32));
    try {
      ShellSession shell =
          engine.openShell(
              vm,
              size,
              new ShellListener() {
                @Override
                public void output(byte[] data) {
                  try {
                    ws.sendMessage(new BinaryMessage(data));
                  } catch (IOException | IllegalStateException e) {
                    // browser is gone; afterConnectionClosed closes the shell
                  }
                }

                @Override
                public void closed(String reason) {
                  try {
                    ws.close(SESSION_ENDED);
                  } catch (IOException ignored) {
                    // already closed
                  }
                }
              });
      raw.getAttributes().put(SHELL, shell);
    } catch (RuntimeException e) {
      String message =
          e instanceof LearnerFacingException || e instanceof SshException
              ? e.getMessage()
              : "Could not open the terminal.";
      log.warn("Terminal for {} failed: {}", vm, e.toString());
      ws.sendMessage(
          new BinaryMessage(("\r\n[devlab] " + message + "\r\n").getBytes(StandardCharsets.UTF_8)));
      raw.close(CANNOT_OPEN);
    }
  }

  @Override
  protected void handleBinaryMessage(WebSocketSession session, BinaryMessage message) {
    ShellSession shell = shell(session);
    if (shell != null) {
      ByteBuffer buf = message.getPayload();
      byte[] bytes = new byte[buf.remaining()];
      buf.get(bytes);
      shell.write(bytes);
    }
  }

  @Override
  protected void handleTextMessage(WebSocketSession session, TextMessage message) {
    ShellSession shell = shell(session);
    if (shell == null) {
      return;
    }
    try {
      JsonNode node = json.readTree(message.getPayload());
      if ("resize".equals(node.path("type").asString(""))) {
        shell.resize(new ShellSize(node.path("cols").asInt(120), node.path("rows").asInt(32)));
      }
    } catch (RuntimeException ignored) {
      // not a control message we understand
    }
  }

  @Override
  public void afterConnectionClosed(WebSocketSession session, CloseStatus status) {
    ShellSession shell = (ShellSession) session.getAttributes().remove(SHELL);
    if (shell != null) {
      shell.close();
    }
  }

  private static ShellSession shell(WebSocketSession session) {
    return (ShellSession) session.getAttributes().get(SHELL);
  }

  static Map<String, String> query(URI uri) {
    if (uri == null) {
      return Map.of();
    }
    return UriComponentsBuilder.fromUri(uri).build().getQueryParams().toSingleValueMap();
  }

  static int intOr(String s, int fallback) {
    try {
      return s == null ? fallback : Integer.parseInt(s);
    } catch (NumberFormatException e) {
      return fallback;
    }
  }
}
