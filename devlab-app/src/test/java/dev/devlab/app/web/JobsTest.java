package dev.devlab.app.web;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.app.RawHttp;
import dev.devlab.app.RawHttp.Response;
import dev.devlab.app.TestHome;
import dev.devlab.app.TestVms;
import dev.devlab.app.security.SessionToken;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.JobStatus;
import dev.devlab.core.model.JobType;
import dev.devlab.core.vm.VmProvider;
import java.time.Duration;
import java.time.Instant;
import java.util.concurrent.CountDownLatch;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class JobsTest {

  @DynamicPropertySource
  static void home(DynamicPropertyRegistry registry) {
    TestHome.register(registry);
  }

  @Value("${local.server.port}")
  int port;

  @Autowired SessionToken token;
  @Autowired LabEngine engine;
  @MockitoBean VmProvider vms;

  @BeforeEach
  void healthy() {
    TestVms.healthy(vms);
  }

  @AfterEach
  void noJobLeftRunning() {
    awaitIdle();
  }

  Response get(String path) throws Exception {
    return RawHttp.send(
        port, "GET", path, "Cookie: " + SessionToken.COOKIE + "=" + token.cookieValue());
  }

  Response post(String path) throws Exception {
    return RawHttp.send(
        port,
        "POST",
        path,
        "Cookie: " + SessionToken.COOKIE + "=" + token.cookieValue(),
        "Origin: http://127.0.0.1:" + port,
        "HX-Request: true");
  }

  void awaitIdle() {
    Instant until = Instant.now().plus(Duration.ofSeconds(20));
    while (engine.jobs().running().isPresent()) {
      assertThat(Instant.now()).as("job still running").isBefore(until);
      Thread.onSpinWait();
    }
  }

  @Test
  void start_returnsLogPanel_forTheNewJob() throws Exception {
    Response r = post("/labs/1.1-demo/start");

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body())
        .contains("log-panel")
        .contains("data-job-id=")
        .contains("data-job-type=\"START\"");
  }

  @Test
  void secondJob_whileOneRuns_is409_withTheRunningJobsPanel() throws Exception {
    CountDownLatch release = new CountDownLatch(1);
    Job running =
        engine
            .jobs()
            .submit(
                JobType.STOP_ALL,
                null,
                log -> {
                  release.await();
                  return "ok";
                });
    try {
      Response r = post("/labs/1.1-demo/reset");

      assertThat(r.status()).isEqualTo(409);
      assertThat(r.body()).contains("data-job-id=\"" + running.id() + "\"");
    } finally {
      release.countDown();
    }
  }

  @Test
  void events_streamLogLines_thenDone() throws Exception {
    Job job =
        engine
            .jobs()
            .submit(
                JobType.STOP_ALL,
                null,
                log -> {
                  log.line("line one");
                  log.line("<b>line two</b>");
                  return "All stopped.";
                });
    awaitIdle();

    Response r = get("/jobs/" + job.id() + "/events");

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.header("Content-Type")).startsWith("text/event-stream");
    assertThat(r.body())
        .contains("event:log")
        .contains("line one")
        .contains("<b>line two</b>")
        .contains("event:done")
        .contains("SUCCEEDED")
        .contains("All stopped.");
    assertThat(engine.jobs().job(job.id()).orElseThrow().status()).isEqualTo(JobStatus.SUCCEEDED);
  }

  @Test
  void events_unknownJob_is404() throws Exception {
    assertThat(get("/jobs/0123456789abcdef/events").status()).isEqualTo(404);
  }

  @Test
  void stopAll_returnsPanel() throws Exception {
    Response r = post("/vms/stop-all");

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body()).contains("data-job-type=\"STOP_ALL\"");
  }

  @Test
  void check_whenVmIsNotRunning_explainsWhatToDo() throws Exception {
    Response r = post("/labs/1.1-demo/check");

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body()).contains("check-results").contains("failed");
  }

  @Test
  void post_withoutOrigin_isRejected() throws Exception {
    Response r =
        RawHttp.send(
            port,
            "POST",
            "/labs/1.1-demo/start",
            "Cookie: " + SessionToken.COOKIE + "=" + token.cookieValue());

    assertThat(r.status()).isEqualTo(403);
    assertThat(engine.jobs().running()).isEmpty();
  }
}
