package dev.devlab.app.web;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import dev.devlab.app.RawHttp;
import dev.devlab.app.RawHttp.Response;
import dev.devlab.app.TestHome;
import dev.devlab.app.TestVms;
import dev.devlab.app.config.AppShutdown;
import dev.devlab.app.security.SessionToken;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.JobType;
import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import dev.devlab.core.vm.VmProvider;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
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
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

/** The JSON API the CLI uses: master token as Bearer, problem details on errors. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class ApiTest {

  @DynamicPropertySource
  static void home(DynamicPropertyRegistry registry) {
    TestHome.register(registry);
  }

  static final ObjectMapper JSON = JsonMapper.builder().build();

  @Value("${local.server.port}")
  int port;

  @Autowired SessionToken token;
  @Autowired LabEngine engine;
  @MockitoBean VmProvider vms;
  @MockitoBean AppShutdown shutdown;

  @BeforeEach
  void healthy() {
    TestVms.healthy(vms);
  }

  @AfterEach
  void noJobLeftRunning() {
    Instant until = Instant.now().plus(Duration.ofSeconds(20));
    while (engine.jobs().running().isPresent()) {
      assertThat(Instant.now()).as("job still running").isBefore(until);
      Thread.onSpinWait();
    }
  }

  Response call(String method, String path) throws Exception {
    return RawHttp.send(port, method, path, "Authorization: Bearer " + token.value());
  }

  JsonNode json(Response r) {
    assertThat(r.header("Content-Type")).contains("json");
    return JSON.readTree(r.body());
  }

  @Test
  void course_listsModulesAndLabs() throws Exception {
    Response r = call("GET", "/api/course");

    assertThat(r.status()).isEqualTo(200);
    JsonNode lab = json(r).get("modules").get(0).get("labs").get(0);
    assertThat(lab.get("id").asString()).isEqualTo("1.1-demo");
    assertThat(lab.get("title").asString()).isEqualTo("Demo lab");
    assertThat(lab.get("status").asString()).isEqualTo("NOT_STARTED");
  }

  @Test
  void lab_detail_withVmsAndLinks() throws Exception {
    when(vms.list()).thenReturn(List.of(new VmStatus("lab1", VmState.RUNNING, "10.1.2.3")));
    when(vms.ipv4("lab1")).thenReturn(Optional.of("10.1.2.3"));

    JsonNode lab = json(call("GET", "/api/labs/1.1-demo"));

    assertThat(lab.get("hintCount").asInt()).isEqualTo(2);
    assertThat(lab.get("vms").get(0).get("running").asBoolean()).isTrue();
    assertThat(lab.get("links").get(0).get("url").asString())
        .isEqualTo("http://10.1.2.3:8080/health");
    assertThat(lab.get("readme").asString()).isNotBlank();
  }

  @Test
  void hint_isMarkdown() throws Exception {
    Response r = call("GET", "/api/labs/1.1-demo/hints/1");

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.header("Content-Type")).startsWith("text/markdown");
    assertThat(r.body()).contains("First hint");
  }

  @Test
  void unknownLab_is404Problem_withoutStackTrace() throws Exception {
    Response r = call("GET", "/api/labs/9.9-nope");

    assertThat(r.status()).isEqualTo(404);
    assertThat(r.header("Content-Type")).contains("problem+json");
    assertThat(JSON.readTree(r.body()).get("detail").asString()).isNotBlank();
    assertThat(r.body()).doesNotContain("Exception").doesNotContain("at dev.devlab");
  }

  @Test
  void check_withVmNotRunning_isAFailingReport() throws Exception {
    JsonNode report = json(call("POST", "/api/labs/1.1-demo/check"));

    assertThat(report.get("passed").asBoolean()).isFalse();
    assertThat(report.get("items").get(0).get("status").asString()).isEqualTo("FAIL");
  }

  @Test
  void job_pollsLogFromAnOffset() throws Exception {
    Job job =
        engine
            .jobs()
            .submit(
                JobType.STOP_ALL,
                null,
                log -> {
                  log.line("one");
                  log.line("two");
                  return "All stopped.";
                });
    noJobLeftRunning();

    JsonNode all = json(call("GET", "/api/jobs/" + job.id()));
    assertThat(all.get("job").get("status").asString()).isEqualTo("SUCCEEDED");
    assertThat(all.get("job").get("message").asString()).isEqualTo("All stopped.");
    assertThat(all.get("lines").get(0).asString()).isEqualTo("one");

    JsonNode rest = json(call("GET", "/api/jobs/" + job.id() + "?from=1"));
    assertThat(rest.get("lines").get(0).asString()).isEqualTo("two");
    assertThat(rest.get("next").asLong()).isEqualTo(all.get("next").asLong());
  }

  @Test
  void start_whileAnotherJobRuns_is409_withItsId() throws Exception {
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
      Response r = call("POST", "/api/labs/1.1-demo/start");

      assertThat(r.status()).isEqualTo(409);
      assertThat(JSON.readTree(r.body()).get("jobId").asString()).isEqualTo(running.id());
    } finally {
      release.countDown();
    }
  }

  @Test
  void stopAll_is202_withAJob() throws Exception {
    Response r = call("POST", "/api/vms/stop-all");

    assertThat(r.status()).isEqualTo(202);
    assertThat(json(r).get("id").asString()).matches("[0-9a-f]{16}");
  }

  @Test
  void quit_stopsTheApp() throws Exception {
    Response r = call("POST", "/api/quit");

    assertThat(r.status()).isEqualTo(202);
    assertThat(json(r).get("message").asString()).contains("stopping");
    verify(shutdown).shutdownSoon();
  }

  @Test
  void vmsAndDoctor() throws Exception {
    when(vms.list()).thenReturn(List.of(new VmStatus("lab1", VmState.STOPPED, null)));

    assertThat(json(call("GET", "/api/vms")).get(0).get("state").asString()).isEqualTo("STOPPED");
    assertThat(json(call("GET", "/api/doctor")).get("checks").size()).isPositive();
  }
}
