package dev.devlab.app.security;

import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

/** Small fixed responses written directly by the filters (no request data is echoed back). */
final class Responses {

  private Responses() {}

  static void reject(HttpServletResponse response, int status, String title, String text)
      throws IOException {
    response.setStatus(status);
    response.setContentType("text/html;charset=UTF-8");
    response.setHeader("Cache-Control", "no-store");
    byte[] body =
        ("<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"UTF-8\"><title>devlab</title></head>"
                + "<body style=\"font-family:system-ui,sans-serif;max-width:40rem;margin:4rem auto;padding:0 1rem\">"
                + "<h1>"
                + title
                + "</h1><p>"
                + text
                + "</p></body></html>")
            .getBytes(StandardCharsets.UTF_8);
    response.setContentLength(body.length);
    response.getOutputStream().write(body);
  }
}
