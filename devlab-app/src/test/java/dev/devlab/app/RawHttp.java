package dev.devlab.app;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Minimal HTTP/1.1 client over a raw socket. Java's HttpClient refuses to set {@code Host}, which
 * security tests need to forge.
 */
public final class RawHttp {

  public record Response(int status, List<String> headers, String body) {
    public String header(String name) {
      String prefix = name.toLowerCase(Locale.ROOT) + ":";
      return headers.stream()
          .filter(h -> h.toLowerCase(Locale.ROOT).startsWith(prefix))
          .map(h -> h.substring(prefix.length()).trim())
          .findFirst()
          .orElse(null);
    }
  }

  private RawHttp() {}

  /** {@code extraHeaders} like "Cookie: a=b"; pass a Host header to override the default. */
  public static Response send(int port, String method, String path, String... extraHeaders)
      throws IOException {
    StringBuilder req = new StringBuilder(method + " " + path + " HTTP/1.1\r\n");
    boolean hasHost = false;
    for (String h : extraHeaders) {
      hasHost |= h.toLowerCase(Locale.ROOT).startsWith("host:");
      req.append(h).append("\r\n");
    }
    if (!hasHost) {
      req.append("Host: 127.0.0.1:").append(port).append("\r\n");
    }
    if (!method.equals("GET")) {
      req.append("Content-Length: 0\r\n");
    }
    req.append("Connection: close\r\n\r\n");
    try (Socket s = new Socket("127.0.0.1", port)) {
      s.setSoTimeout(10_000);
      OutputStream out = s.getOutputStream();
      out.write(req.toString().getBytes(StandardCharsets.US_ASCII));
      out.flush();
      InputStream in = s.getInputStream();
      ByteArrayOutputStream all = new ByteArrayOutputStream();
      in.transferTo(all);
      String text = all.toString(StandardCharsets.UTF_8);
      int split = text.indexOf("\r\n\r\n");
      String[] head = text.substring(0, split).split("\r\n");
      List<String> headers = new ArrayList<>(List.of(head).subList(1, head.length));
      String body = text.substring(split + 4);
      boolean chunked =
          headers.stream()
              .anyMatch(h -> h.toLowerCase(Locale.ROOT).equals("transfer-encoding: chunked"));
      return new Response(
          Integer.parseInt(head[0].split(" ")[1]), headers, chunked ? dechunk(body) : body);
    }
  }

  /** Decodes a chunked body (sizes are hex lines; the chunk data may contain CRLF). */
  static String dechunk(String body) {
    StringBuilder out = new StringBuilder();
    int pos = 0;
    while (pos < body.length()) {
      int eol = body.indexOf("\r\n", pos);
      if (eol < 0) {
        break;
      }
      int size = Integer.parseInt(body.substring(pos, eol).split(";")[0].trim(), 16);
      if (size == 0) {
        break;
      }
      // Sizes count bytes; bodies here are ASCII/UTF-8 text, so convert through bytes.
      byte[] rest = body.substring(eol + 2).getBytes(StandardCharsets.UTF_8);
      String chunk = new String(rest, 0, size, StandardCharsets.UTF_8);
      out.append(chunk);
      pos = eol + 2 + chunk.length() + 2;
    }
    return out.toString();
  }
}
