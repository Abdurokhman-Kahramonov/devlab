package dev.devlab.core.ssh;

import dev.devlab.core.engine.LogSink;
import java.io.ByteArrayOutputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

/** Splits a byte stream into UTF-8 lines for a {@link LogSink} and keeps a bounded copy. */
final class LineOutputStream extends OutputStream {

  static final int MAX_KEPT = 1024 * 1024;

  private final LogSink log;
  private final ByteArrayOutputStream line = new ByteArrayOutputStream();
  private final StringBuilder kept;

  LineOutputStream(LogSink log, StringBuilder kept) {
    this.log = log;
    this.kept = kept;
  }

  @Override
  public synchronized void write(int b) {
    if (b == '\n') {
      flushLine();
    } else {
      line.write(b);
    }
  }

  @Override
  public synchronized void close() {
    if (line.size() > 0) {
      flushLine();
    }
  }

  private void flushLine() {
    String s = line.toString(StandardCharsets.UTF_8);
    if (s.endsWith("\r")) {
      s = s.substring(0, s.length() - 1);
    }
    line.reset();
    synchronized (kept) {
      if (kept.length() < MAX_KEPT) {
        kept.append(s).append('\n');
      }
    }
    log.line(s);
  }
}
