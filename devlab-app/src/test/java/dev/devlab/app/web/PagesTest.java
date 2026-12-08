package dev.devlab.app.web;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.when;

import dev.devlab.app.RawHttp;
import dev.devlab.app.RawHttp.Response;
import dev.devlab.app.TestHome;
import dev.devlab.app.TestVms;
import dev.devlab.app.security.SessionToken;
import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import dev.devlab.core.vm.VmProvider;
import java.net.URI;
import java.util.List;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class PagesTest {

  @DynamicPropertySource
  static void home(DynamicPropertyRegistry registry) {
    TestHome.register(registry);
  }

  @Value("${local.server.port}")
  int port;

  @Autowired SessionToken token;
  @Autowired DoctorCache doctor;
  @MockitoBean VmProvider vms;

  @BeforeEach
  void healthy() {
    TestVms.healthy(vms);
    doctor.refresh();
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
        "Origin: http://127.0.0.1:" + port);
  }

  @Test
  void courseMap_listsModulesAndLabs() throws Exception {
    Response r = get("/?skipSetup=true");

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body()).contains("Basics").contains("Demo lab").contains("/labs/1.1-demo");
  }

  @Test
  void courseMap_pointsToTheNextLab_andCountsDoneLabs() throws Exception {
    String body = get("/?skipSetup=true").body();

    assertThat(body)
        .contains("<section class=\"hero\"")
        .contains(
            "class=\"hero-btn\" data-hero-link aria-keyshortcuts=\"p\" href=\"/labs/1.1-demo?tab=learn\"")
        .contains("0 of 1 done")
        .contains("href=\"/labs/1.1-demo\" aria-current=\"step\"");
  }

  @Test
  void courseMap_modulesOpenAndClose_withTheNextLabsModuleOpen() throws Exception {
    String body = get("/?skipSetup=true").body();

    // A details/summary per module (works without JS); the module of the lab to do now is open.
    assertThat(body)
        .contains(
            "<details class=\"track\" data-module=\"1\" aria-labelledby=\"module-1\" open=\"open\">")
        .contains("<summary class=\"track-head\">")
        .doesNotContain("<section class=\"track\"");
  }

  @Test
  void header_isAWordmark_andMarksTheCurrentPage() throws Exception {
    assertThat(get("/?skipSetup=true").body())
        .contains("<a class=\"brand\" href=\"/\">devlab</a>")
        .contains("href=\"/\" aria-current=\"page\"")
        .doesNotContain("brand-mark");
    assertThat(get("/vms").body())
        .contains("href=\"/vms\" aria-current=\"page\"")
        .doesNotContain("href=\"/\" aria-current")
        .doesNotContain("aria-current=\"\"");
    // Error pages have the header and mark nothing.
    var missing = get("/labs/9.9-nope");
    assertThat(missing.body()).contains("class=\"topbar\"").doesNotContain("aria-current");
    // A lab is not the course page; step 4 gives the lab view its own top bar.
    assertThat(get("/labs/1.1-demo").body()).doesNotContain("aria-current=\"page\"");
  }

  @Test
  void courseMap_redirectsToSetup_whenMultipassIsMissing() throws Exception {
    TestVms.missing(vms);
    doctor.refresh();

    Response r = get("/");

    assertThat(r.status()).isEqualTo(302);
    assertThat(r.header("Location")).endsWith("/setup");
    Response setup = get("/setup");
    assertThat(setup.status()).isEqualTo(200);
    // The install hint is per OS (Linux: snap, others: the download page), so check the common
    // part.
    assertThat(setup.body()).contains("Multipass installed").contains("<p class=\"fix\">");
  }

  @Test
  void lesson_rendersReadme_withRawHtmlEscaped() throws Exception {
    Response r = get("/labs/1.1-demo");

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body())
        .contains("Demo task")
        .contains("<strong>hello.txt</strong>")
        .contains("&lt;script&gt;")
        .doesNotContain("<script>alert")
        .doesNotContain("javascript:alert")
        .contains("<table>");
  }

  @Test
  void lesson_newLabOpensOnLearn_withRunButtonsAndQuizzes() throws Exception {
    String body = get("/labs/1.1-demo").body();

    assertThat(body)
        .contains("<span>Learn</span>")
        .contains("<span>Practice</span>")
        .contains("class=\"lab-num\">1.1</span>")
        .contains("Demo lab")
        .contains("data-quiz-label=\"Quick check\"")
        .contains("<div class=\"terminal-hint\">")
        .contains("Your lab machine is off")
        .contains("class=\"machine-state down\" data-vm=\"lab1\" data-running=\"false\"")
        .contains("<span class=\"machine-text\">lab1 stopped</span>")
        .contains(">Start machine</button>")
        .contains("Press Start machine at the top")
        // Terminal first: one top bar with a breadcrumb; no site header, divider or action bar.
        .contains("<a class=\"crumb-home\" href=\"/\">devlab</a>")
        .contains("<a class=\"crumb\" href=\"/#module-1\">Basics</a>")
        .contains("<aside id=\"lesson-panel\" class=\"lesson-panel\" aria-label=\"Lesson\">")
        .contains("aria-selected=\"true\"><span>Learn</span>")
        .doesNotContain("class=\"topbar\"")
        // The resize handle between terminal and lesson panel (back by the owner's request).
        .contains(
            "<div class=\"lab-resize\" role=\"separator\" aria-orientation=\"vertical\""
                + " tabindex=\"0\" aria-controls=\"lesson-panel\"")
        .contains("aria-label=\"Lesson panel width\"")
        .doesNotContain("actionbar")
        .contains("<section id=\"learn\" class=\"learn\" role=\"tabpanel\"")
        .contains("<div id=\"practice\" role=\"tabpanel\" hidden=\"hidden\">")
        .contains("Step 1 of 2")
        .contains("<p>Welcome to the demo.</p>")
        .contains("data-run=\"echo hello\">Run it</button>")
        .contains("data-correct=\"true\">hello</button>")
        .contains("data-start-first=\"Click Start machine at the top first");
  }

  @Test
  void scriptsAndStyles_haveContentHashedUrls_thatLoadWithoutLogin() throws Exception {
    String body = get("/labs/1.1-demo").body();
    Matcher js = Pattern.compile("src=\"(/js/app-[0-9a-f]{32}\\.js)\"").matcher(body);

    assertThat(js.find()).as("hashed app.js in %s", body).isTrue();
    assertThat(body).containsPattern("href=\"/css/app-[0-9a-f]{32}\\.css\"");
    assertThat(RawHttp.send(port, "GET", js.group(1)).status()).isEqualTo(200);
  }

  @Test
  void fonts_areSelfHosted_andLoadWithoutLogin() throws Exception {
    String body = get("/labs/1.1-demo").body();
    Matcher css = Pattern.compile("href=\"(/css/app-[0-9a-f]{32}\\.css)\"").matcher(body);
    assertThat(css.find()).isTrue();
    String stylesheet = RawHttp.send(port, "GET", css.group(1)).body();
    Matcher font =
        Pattern.compile("url\\(\"([^\"]*Geist-Regular[^\"]*\\.woff2)\"\\)").matcher(stylesheet);

    assertThat(font.find()).as("Geist @font-face in the stylesheet").isTrue();
    assertThat(stylesheet).doesNotContain("fonts.googleapis.com");
    String fontPath = URI.create(css.group(1)).resolve(font.group(1)).getPath();
    assertThat(RawHttp.send(port, "GET", fontPath).status()).isEqualTo(200);
  }

  @Test
  void lesson_showsLinks_onlyWhenTheirVmRuns() throws Exception {
    assertThat(get("/labs/1.1-demo").body()).doesNotContain("Open site");

    when(vms.list()).thenReturn(List.of(new VmStatus("lab1", VmState.RUNNING, "10.1.2.3")));
    when(vms.ipv4("lab1")).thenReturn(Optional.of("10.1.2.3"));

    assertThat(get("/labs/1.1-demo").body())
        .contains("Open site")
        .contains("http://10.1.2.3:8080/health")
        // Running: the top bar shows the VM and its address.
        .contains("class=\"machine-state up\"")
        .contains("<span class=\"machine-text\">lab1 10.1.2.3</span>")
        .contains("class=\"text-link machine-link\" href=\"http://10.1.2.3:8080/health\"")
        .contains("data-running=\"true\"")
        // The off hint stays in the page (two-VM labs show it again for a stopped VM), hidden.
        .contains("<div class=\"terminal-hint\" hidden=\"hidden\">");
  }

  @Test
  void lesson_runningVmWithoutAnAddressYet_showsJustItsName() throws Exception {
    when(vms.list()).thenReturn(List.of(new VmStatus("lab1", VmState.RUNNING, null)));

    assertThat(get("/labs/1.1-demo").body())
        .contains("<span class=\"machine-text\">lab1 </span>")
        .doesNotContain("lab1 null");
  }

  @Test
  void hints_comeOneAtATime() throws Exception {
    Response first = get("/labs/1.1-demo/hints/1");
    Response second = get("/labs/1.1-demo/hints/2");

    assertThat(first.body()).contains("First hint").contains("/labs/1.1-demo/hints/2");
    assertThat(second.body()).contains("Second hint").doesNotContain("hints/3");
  }

  @Test
  void unknownLab_is404_withoutStackTrace() throws Exception {
    Response r = get("/labs/9.9-nope");

    assertThat(r.status()).isEqualTo(404);
    assertThat(r.body()).doesNotContain("Exception").doesNotContain("at dev.devlab");
  }

  @Test
  void hintOutOfRange_isFriendly() throws Exception {
    Response r = get("/labs/1.1-demo/hints/7");

    assertThat(r.status()).isBetween(400, 404);
    assertThat(r.body()).doesNotContain("Exception");
  }

  @Test
  void uzbek_translatesUi_andLabContent_withEnglishFallback() throws Exception {
    try {
      assertThat(post("/settings?profile=lite&language=uz").status()).isEqualTo(302);

      assertThat(get("/?skipSetup=true").body()).contains("Kurs").contains("Namuna mashq");
      // Messages without arguments too: '' in the .properties file must show as one apostrophe.
      assertThat(get("/labs/1.1-demo").body())
          .contains("Namuna vazifa")
          .contains("<span>O&#39;rganish</span>")
          .contains("Mashq mashinangiz o&#39;chiq")
          .doesNotContain("&#39;&#39;");
      // No hints/1.uz.md: the English hint is shown.
      assertThat(get("/labs/1.1-demo/hints/1").body()).contains("First hint");
    } finally {
      post("/settings?profile=standard&language=en");
    }
  }

  @Test
  void theme_isSaved_andAppliedToEveryPage() throws Exception {
    try {
      assertThat(post("/settings?profile=standard&language=en&theme=forest&mode=light").status())
          .isEqualTo(302);

      assertThat(get("/?skipSetup=true").body())
          .contains("data-theme=\"forest\" data-mode=\"light\"");
      assertThat(get("/settings").body())
          .contains("value=\"forest\" checked")
          .contains("class=\"swatch\" data-theme=\"ocean\"")
          // Saves on click (app.js); the Save button stays for browsers without JavaScript.
          .contains("data-autosave")
          .contains("data-save-status");
      // Error pages come from an exception handler, not a controller: they keep the theme too.
      assertThat(get("/labs/9.9-nope").body())
          .contains("data-theme=\"forest\" data-mode=\"light\"");
      // A save without theme and mode (e.g. an older form) keeps them.
      post("/settings?profile=standard&language=en");
      assertThat(get("/vms").body()).contains("data-theme=\"forest\" data-mode=\"light\"");
      // Unknown values fall back to the defaults.
      post("/settings?profile=standard&language=en&theme=neon&mode=dim");
      assertThat(get("/vms").body()).contains("data-theme=\"plum\" data-mode=\"auto\"");
    } finally {
      post("/settings?profile=standard&language=en&theme=plum&mode=auto");
    }
  }

  @Test
  void settings_invalidValues_fallBackToDefaults() throws Exception {
    post("/settings?profile=huge&language=xx");

    Response r = get("/settings");

    assertThat(r.body()).contains("value=\"en\" checked");
  }

  @Test
  void vmsPage_listsVms() throws Exception {
    when(vms.list())
        .thenReturn(
            List.of(
                new VmStatus("lab1", VmState.STOPPED, null),
                new VmStatus("lab2", VmState.RUNNING, "10.0.0.2")));

    // A status dot (hollow when stopped, ok when running) with the state as text, not a pill.
    assertThat(get("/vms").body())
        .contains("<span class=\"vm-state vm-STOPPED\"><span")
        .contains("<span class=\"vm-state vm-RUNNING\"><span")
        .contains(">Stopped</span>")
        .contains(">Running</span>")
        .doesNotContain("chip");
  }

  @Test
  void vmsPage_withoutVms_showsTheEmptyCard_andNoStopAll() throws Exception {
    when(vms.list()).thenReturn(List.of());

    assertThat(get("/vms").body()).contains("No devlab VMs yet").doesNotContain("/vms/stop-all");
  }

  @Test
  void setupPage_whenReady_pointsToTheCourse() throws Exception {
    assertThat(get("/setup").body())
        .contains("Your computer is ready for devlab.")
        .contains("hero-card all-done")
        .contains("class=\"button primary large\" href=\"/?skipSetup=false\"")
        .doesNotContain("→"); // no arrow on the button (terminal-first step 5)
  }

  @Test
  void setupPage_whenBlocked_makesCheckAgainTheMainAction() throws Exception {
    TestVms.missing(vms);
    doctor.refresh();

    assertThat(get("/setup").body())
        .contains("hero-card blocked")
        .contains("class=\"button primary\" href=\"/setup\"")
        .contains("class=\"button secondary\" href=\"/?skipSetup=true\"");
  }
}
