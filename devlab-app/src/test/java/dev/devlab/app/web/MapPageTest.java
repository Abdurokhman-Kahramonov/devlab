package dev.devlab.app.web;

import static dev.devlab.app.web.MissingRequiresTest.lab;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.when;

import dev.devlab.app.RawHttp;
import dev.devlab.app.TestHome;
import dev.devlab.app.security.SessionToken;
import dev.devlab.core.engine.LabDetail;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.model.Course;
import dev.devlab.core.model.Course.CourseModule;
import dev.devlab.core.model.Difficulty;
import dev.devlab.core.model.Lab;
import dev.devlab.core.model.LabDefinition;
import dev.devlab.core.model.LabProgress;
import dev.devlab.core.model.LabStatus;
import dev.devlab.core.model.LocalizedText;
import dev.devlab.core.model.ModuleInfo;
import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import dev.devlab.core.vm.VmProvider;
import java.nio.file.Path;
import java.util.List;
import java.util.Locale;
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

  /** A lab on lab1 whose tutorial has the given number of steps (0: no tutorial). */
  static LabDetail detail(String id, List<String> vms, int steps) {
    var def =
        new LabDefinition(
            id,
            1,
            1,
            LocalizedText.en(id),
            Difficulty.EASY,
            10,
            List.of(),
            "standard",
            vms,
            List.of(),
            List.of(),
            List.of(),
            List.of(),
            List.of());
    String tutorial = steps == 0 ? null : "Intro\n" + "\n## A step\n\nText\n".repeat(steps);
    return new LabDetail(
        new Lab(def, Path.of(id)), "# " + id, tutorial, 0, LabProgress.notStarted());
  }

  String map(CourseModule... modules) throws Exception {
    when(engine.course()).thenReturn(new Course(List.of(modules)));
    when(engine.lab(anyString(), any(Locale.class)))
        .thenAnswer(a -> detail(a.getArgument(0), List.of("lab1"), 3));
    return get("/?skipSetup=true");
  }

  String get(String path) throws Exception {
    var r =
        RawHttp.send(
            port, "GET", path, "Cookie: " + SessionToken.COOKIE + "=" + token.cookieValue());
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
        .contains("<h1 id=\"hero-h\">1.2-b</h1>")
        .contains("Lab 1.2 in Module 1.")
        .contains(">Continue the lesson</span>")
        .contains("aria-keyshortcuts=\"p\" href=\"/labs/1.2-b?tab=learn\"")
        .contains("href=\"/labs/1.2-b?tab=learn\">Review lesson</a>")
        .contains("hx-get=\"/course/hero-machine?lab=1.2-b\"")
        .contains("data-steps=\"3\"")
        .contains("data-on-step=\"You&#39;re on step {n} of 3 of the lesson.\"")
        .contains("data-btn-practice=\"Open lab1 and practice\"")
        .contains("href=\"/labs/1.2-b\" aria-current=\"step\"")
        .doesNotContain("href=\"/labs/1.1-a\" aria-current")
        .doesNotContain("href=\"/labs/1.3-c\" aria-current")
        .contains("1 of 3 done")
        .contains("<h2 id=\"module-1\">Module 1</h2>") // the lesson breadcrumb links to /#module-1
        .contains(
            "<details class=\"track\" data-module=\"1\" aria-labelledby=\"module-1\" open=\"open\">")
        .contains("Easy, 10 min")
        .contains("<span class=\"sr-only\">, In progress</span>")
        .doesNotContain("data-more-labs")
        .doesNotContain("You finished every lab");
  }

  @Test
  void everyLabCompleted_showsAllDone() throws Exception {
    String body = map(module(1, List.of(lab("1.1-a", LabStatus.COMPLETED))));

    assertThat(body)
        .contains("hero-state all-done")
        .contains("You finished every lab")
        .doesNotContain("data-hero")
        .doesNotContain("aria-current=\"step\"");
  }

  @Test
  void onlyTheModuleOfTheNextLab_startsOpen() throws Exception {
    String body =
        map(
            module(1, List.of(lab("1.1-a", LabStatus.COMPLETED))),
            module(2, List.of(lab("2.1-b", LabStatus.NOT_STARTED))));

    assertThat(body)
        .contains("<details class=\"track\" data-module=\"1\" aria-labelledby=\"module-1\">")
        .contains(
            "<details class=\"track\" data-module=\"2\" aria-labelledby=\"module-2\" open=\"open\">");
  }

  @Test
  void everyLabCompleted_opensEveryModule() throws Exception {
    String body =
        map(
            module(1, List.of(lab("1.1-a", LabStatus.COMPLETED))),
            module(2, List.of(lab("2.1-b", LabStatus.COMPLETED))));

    assertThat(body)
        .contains(
            "<details class=\"track\" data-module=\"1\" aria-labelledby=\"module-1\" open=\"open\">")
        .contains(
            "<details class=\"track\" data-module=\"2\" aria-labelledby=\"module-2\" open=\"open\">");
  }

  @Test
  void emptyModules_sayNoLabsYet_notAllDone() throws Exception {
    String body = map(module(1, List.of()));

    assertThat(body)
        .contains("No labs yet.")
        .doesNotContain("You finished every lab")
        .doesNotContain("done</p>")
        .doesNotContain("class=\"labs\"");
  }

  @Test
  void emptyModule_nextToARealOne_rendersBoth() throws Exception {
    String body =
        map(module(1, List.of(lab("1.1-a", LabStatus.NOT_STARTED))), module(2, List.of()));

    assertThat(body)
        .contains(">Start with the lesson</span>")
        .contains("The lesson has 3 short steps")
        .contains("No labs yet.");
  }

  @Test
  void labWithoutTutorial_goesStraightToPractice() throws Exception {
    when(engine.course())
        .thenReturn(new Course(List.of(module(1, List.of(lab("1.1-a", LabStatus.NOT_STARTED))))));
    when(engine.lab(anyString(), any(Locale.class)))
        .thenReturn(detail("1.1-a", List.of("lab1", "lab2"), 0));

    assertThat(get("/?skipSetup=true"))
        .contains("aria-keyshortcuts=\"p\" href=\"/labs/1.1-a\"")
        .contains(">Open lab1 and lab2 and practice</span>")
        .contains("data-steps=\"0\"")
        .doesNotContain("Review lesson");
  }

  @Test
  void longTrack_offersTheRestBehindAButton() throws Exception {
    var labs =
        java.util.stream.IntStream.rangeClosed(1, 7)
            .mapToObj(n -> lab("1." + n + "-x", LabStatus.NOT_STARTED))
            .toList();
    assertThat(map(module(1, labs)))
        .contains("data-more-labs hidden>2 more labs</button>")
        .contains("href=\"/labs/1.7-x\"");
  }

  @Test
  void heroMachine_saysWhetherTheLabsVmsRun() throws Exception {
    when(engine.lab(anyString(), any(Locale.class)))
        .thenReturn(detail("1.1-a", List.of("lab1"), 0));
    when(engine.vms()).thenReturn(List.of(new VmStatus("lab1", VmState.RUNNING, "10.0.0.2")));
    assertThat(get("/course/hero-machine?lab=1.1-a")).contains("lab1 is up and waiting.");

    when(engine.vms()).thenReturn(List.of(new VmStatus("lab1", VmState.STOPPED, null)));
    assertThat(get("/course/hero-machine?lab=1.1-a"))
        .contains("lab1 isn&#39;t running; you start it from the lab.");

    // No Multipass: no sentence, and no error for the page to log.
    when(engine.vms()).thenThrow(new dev.devlab.core.vm.VmException("multipass not found"));
    assertThat(get("/course/hero-machine?lab=1.1-a").strip()).isEmpty();
  }
}
