package dev.devlab.app.web;

import static dev.devlab.app.web.MissingRequiresTest.lab;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.when;

import dev.devlab.app.RawHttp;
import dev.devlab.app.TestHome;
import dev.devlab.app.security.SessionToken;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.model.Course;
import dev.devlab.core.model.Course.CourseModule;
import dev.devlab.core.model.LabStatus;
import dev.devlab.core.model.LocalizedText;
import dev.devlab.core.model.ModuleInfo;
import dev.devlab.core.vm.VmProvider;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/** Renders the course map for each state of the course, with the engine mocked. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class MapPageTest {

  @DynamicPropertySource
  static void home(DynamicPropertyRegistry registry) {
    TestHome.register(registry);
  }

  @Value("${local.server.port}")
  int port;

  @Autowired SessionToken token;
  @MockitoBean LabEngine engine;
  @MockitoBean VmProvider vms;

  static CourseModule module(int id, List<Course.LabSummary> labs) {
    return new CourseModule(
        new ModuleInfo(id, "0" + id + "-m", LocalizedText.en("Module " + id)), labs);
  }

  String map(CourseModule... modules) throws Exception {
    when(engine.course()).thenReturn(new Course(List.of(modules)));
    var r =
        RawHttp.send(
            port,
            "GET",
            "/?skipSetup=true",
            "Cookie: " + SessionToken.COOKIE + "=" + token.cookieValue());
    assertThat(r.status()).isEqualTo(200);
    return r.body();
  }

  @Test
  void labInProgress_getsContinue_andIsTheCurrentStep() throws Exception {
    String body =
        map(
            module(
                1,
                List.of(
                    lab("1.1-a", LabStatus.COMPLETED),
                    lab("1.2-b", LabStatus.IN_PROGRESS),
                    lab("1.3-c", LabStatus.NOT_STARTED))));

    assertThat(body)
        .contains("Continue where you left off")
        .contains("<span>Continue</span>")
        .contains("href=\"/labs/1.2-b\" aria-current=\"step\"")
        .doesNotContain("href=\"/labs/1.1-a\" aria-current")
        .doesNotContain("href=\"/labs/1.3-c\" aria-current")
        .contains("1 of 3 done")
        .contains("aria-labelledby=\"module-1\"")
        .contains("aria-valuetext=\"1 of 3 done\"")
        .doesNotContain("You finished every lab");
  }

  @Test
  void everyLabCompleted_showsAllDone() throws Exception {
    String body = map(module(1, List.of(lab("1.1-a", LabStatus.COMPLETED))));

    assertThat(body)
        .contains("hero-card all-done")
        .contains("You finished every lab")
        .doesNotContain("aria-current=\"step\"");
  }

  @Test
  void emptyModules_sayNoLabsYet_notAllDone() throws Exception {
    String body = map(module(1, List.of()));

    assertThat(body)
        .contains("No labs yet.")
        .doesNotContain("You finished every lab")
        .doesNotContain("role=\"progressbar\"")
        .doesNotContain("class=\"path\"");
  }

  @Test
  void emptyModule_nextToARealOne_rendersBoth() throws Exception {
    String body =
        map(module(1, List.of(lab("1.1-a", LabStatus.NOT_STARTED))), module(2, List.of()));

    assertThat(body).contains("Start here").contains("Start lab").contains("No labs yet.");
  }
}
