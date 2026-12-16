package dev.devlab.shop;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;

/** The request log as text: the line says what happened without the JSON fields. */
@ExtendWith(OutputCaptureExtension.class)
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = {"LOG_REQUESTS=true", "LOG_FORMAT=plain"})
class PlainLogTest {

  @Value("${local.server.port}")
  int port;

  @Test
  void aRequest_isReadable_andCannotForgeALine(CapturedOutput output) throws Exception {
    new Http(port).get("/api/products/x%0Aforged");

    for (int i = 0; i < 40 && !output.getOut().contains(" 400 "); i++) {
      Thread.sleep(50);
    }
    assertThat(output.getOut().lines())
        .noneMatch(l -> l.startsWith("{") || l.startsWith("forged"))
        .anyMatch(l -> l.contains("refused: ") && l.contains("x forged"))
        .anyMatch(l -> l.matches(".*GET /api/products/x%0Aforged 400 \\d+ ms"));
  }
}
