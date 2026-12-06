package dev.devlab.cli;

import static org.assertj.core.api.Assertions.assertThat;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import picocli.CommandLine;

/** The CLI commands against a fake devlab API (JDK HttpServer on loopback). */
class LabCommandsTest {

  record Reply(int status, String contentType, String body) {}

  static final String COURSE =
      """
      {"modules":[{"id":1,"title":"Foundation","labs":[
        {"id":"1.1-shell-basics","title":"Shell","difficulty":"EASY","minutes":15,"status":"COMPLETED"},
        {"id":"1.4-processes","title":"Processes","difficulty":"MEDIUM","minutes":20,"status":"NOT_STARTED"}
      ]}]}
      """;

  HttpServer server;
  final Map<String, Reply> replies = new ConcurrentHashMap<>();
  final List<String> requests = new CopyOnWriteArrayList<>();
  final StringWriter out = new StringWriter();
  final StringWriter err = new StringWriter();

  @BeforeEach
  void start() throws IOException {
    server = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
    server.createContext("/", this::handle);
    server.start();
    json("GET /api/course", COURSE);
  }

  @AfterEach
  void stop() {
    server.stop(0);
  }

  void handle(HttpExchange ex) throws IOException {
    String key = ex.getRequestMethod() + " " + ex.getRequestURI();
    requests.add(key + " auth=" + ex.getRequestHeaders().getFirst("Authorization"));
    Reply r =
        replies.getOrDefault(
            key, new Reply(404, "application/problem+json", "{\"detail\":\"No such resource.\"}"));
    byte[] body = r.body().getBytes(StandardCharsets.UTF_8);
    ex.getResponseHeaders().add("Content-Type", r.contentType());
    ex.sendResponseHeaders(r.status(), body.length);
    ex.getResponseBody().write(body);
    ex.close();
  }

  void json(String key, String body) {
    replies.put(key, new Reply(200, "application/json", body));
  }

  int run(String... args) {
    Backend fake =
        new Backend() {
          @Override
          public ApiClient connect(PrintWriter e) {
            return new ApiClient(
                URI.create("http://127.0.0.1:" + server.getAddress().getPort()), "tok");
          }

          @Override
          public void openUi(PrintWriter o, PrintWriter e) {
            o.println("opened");
          }

          @Override
          public java.util.Optional<ApiClient> ifRunning() {
            return java.util.Optional.of(connect(null));
          }
        };
    CommandLine cmd = new CommandLine(new DevlabCli(() -> fake));
    cmd.setOut(new PrintWriter(out, true));
    cmd.setErr(new PrintWriter(err, true));
    return cmd.execute(args);
  }

  @Test
  void list_showsModulesLabsAndProgress_withTheBearerToken() {
    assertThat(run("list")).isZero();

    assertThat(out.toString())
        .contains("Module 1: Foundation")
        .containsPattern("1\\.1-shell-basics +Shell +easy +15 min  done")
        .contains("1.4-processes");
    assertThat(requests).allMatch(r -> r.endsWith("auth=Bearer tok"));
  }

  @Test
  void check_passed_isExitZero() {
    replies.put(
        "POST /api/labs/1.4-processes/check",
        new Reply(
            200,
            "application/json",
            """
            {"passed":true,"items":[{"status":"PASS","message":"cruncher stopped"},
             {"status":"INFO","message":"note"}]}
            """));

    assertThat(run("check", "1.4")).isZero();
    assertThat(out.toString()).contains("PASS  cruncher stopped").contains("Lab solved");
  }

  @Test
  void check_notPassed_isExitOne_withCount() {
    json(
        "POST /api/labs/1.4-processes/check",
        """
        {"passed":false,"items":[{"status":"PASS","message":"a"},{"status":"FAIL","message":"b"}]}
        """);

    assertThat(run("check", "1.4-processes")).isEqualTo(ExitCodes.NOT_PASSED);
    assertThat(out.toString()).contains("FAIL  b").contains("Not yet: 1 of 2 checks pass.");
  }

  @Test
  void start_followsTheJobLog_untilDone() {
    replies.put(
        "POST /api/labs/1.4-processes/start",
        new Reply(202, "application/json", "{\"id\":\"abc\",\"status\":\"RUNNING\"}"));
    json(
        "GET /api/jobs/abc?from=0",
        "{\"job\":{\"status\":\"RUNNING\"},\"lines\":[\"Creating VM lab1...\"],\"next\":1}");
    json(
        "GET /api/jobs/abc?from=1",
        "{\"job\":{\"status\":\"SUCCEEDED\",\"message\":\"Lab ready.\"},\"lines\":[\"Setup done\"],\"next\":2}");

    assertThat(run("start", "1.4")).isZero();
    assertThat(out.toString())
        .containsSubsequence("Creating VM lab1...", "Setup done", "Lab ready.", "devlab check 1.4");
  }

  @Test
  void start_whileBusy_explainsAndExitsThree() {
    replies.put(
        "POST /api/labs/1.4-processes/start",
        new Reply(
            409,
            "application/problem+json",
            "{\"detail\":\"Another job is running (reset of 1.1).\",\"jobId\":\"x\"}"));

    assertThat(run("start", "1.4")).isEqualTo(ExitCodes.APP_ERROR);
    assertThat(err.toString()).contains("Another job is running").contains("Wait for it");
  }

  @Test
  void escapeSequencesFromTheVm_neverReachTheTerminal() {
    // OSC 52 (set clipboard) and a colour code, as JSON escapes in a check message.
    json(
        "POST /api/labs/1.4-processes/check",
        "{\"passed\":false,\"items\":[{\"status\":\"FAIL\",\"message\":"
            + "\"bad\\u001b]52;c;cm0gLXJmIH4=\\u0007 \\u001b[31mred\\u009b\"}]}");

    run("check", "1.4");

    assertThat(out.toString()).contains("bad]52;c;cm0gLXJmIH4= [31mred");
    assertThat(out.toString()).doesNotContain("\u001b").doesNotContain("\u0007");
    assertThat(out.toString()).doesNotContain("\u009b");
  }

  @Test
  void failedJob_isExitThree() {
    replies.put(
        "POST /api/labs/1.1-shell-basics/reset",
        new Reply(202, "application/json", "{\"id\":\"j\"}"));
    json(
        "GET /api/jobs/j?from=0",
        "{\"job\":{\"status\":\"FAILED\",\"message\":\"Lab setup on lab1 failed.\"},\"lines\":[],\"next\":0}");

    assertThat(run("reset", "1.1")).isEqualTo(ExitCodes.APP_ERROR);
    assertThat(out.toString()).contains("Lab setup on lab1 failed.");
  }

  @Test
  void unknownOrAmbiguousLab_isUsageError() {
    assertThat(run("check", "9.9")).isEqualTo(ExitCodes.USAGE);
    assertThat(err.toString()).contains("No lab '9.9'").contains("devlab list");
    assertThat(run("check", "1")).isEqualTo(ExitCodes.USAGE);
  }

  @Test
  void hint_printsMarkdown_andErrorsShowTheAppsMessage() {
    replies.put(
        "GET /api/labs/1.4-processes/hints/2", new Reply(200, "text/markdown", "Use `top`.\n"));
    replies.put(
        "GET /api/labs/1.4-processes/hints/9",
        new Reply(400, "application/problem+json", "{\"detail\":\"This lab has 3 hints.\"}"));

    assertThat(run("hint", "1.4", "2")).isZero();
    assertThat(out.toString()).contains("Use `top`.");
    assertThat(run("hint", "1.4", "9")).isEqualTo(ExitCodes.APP_ERROR);
    assertThat(err.toString()).contains("This lab has 3 hints.").doesNotContain("Exception");
  }

  @Test
  void vmsAndDoctor() {
    json("GET /api/vms", "[{\"name\":\"lab1\",\"state\":\"RUNNING\",\"ipv4\":\"10.0.0.5\"}]");
    json(
        "GET /api/doctor",
        """
        {"checks":[{"title":"Multipass installed","level":"OK","detail":"1.17"},
         {"title":"Free memory","level":"FAIL","detail":"1 GB","fix":"Close other apps."}]}
        """);

    assertThat(run("vms")).isZero();
    assertThat(out.toString()).containsPattern("lab1 +running +10\\.0\\.0\\.5");
    assertThat(run("doctor")).isEqualTo(ExitCodes.NOT_PASSED);
    assertThat(out.toString())
        .contains("[FAIL] Free memory: 1 GB")
        .contains("Fix: Close other apps.");
  }

  @Test
  void appGone_isOneFriendlyLine() {
    server.stop(0);

    assertThat(run("list")).isEqualTo(ExitCodes.APP_ERROR);
    assertThat(err.toString()).contains("devlab stopped answering").doesNotContain("\tat ");
  }

  @Test
  void quit_printsTheAppsMessage() {
    replies.put(
        "POST /api/quit",
        new Reply(202, "application/json", "{\"message\":\"devlab is stopping.\"}"));

    assertThat(run("quit")).isZero();
    assertThat(out.toString()).contains("devlab is stopping.");
  }

  @Test
  void ui_opensTheBrowser() {
    assertThat(run("ui")).isZero();
    assertThat(out.toString()).contains("opened");
  }
}
