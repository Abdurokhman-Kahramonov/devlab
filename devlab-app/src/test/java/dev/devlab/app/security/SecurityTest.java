package dev.devlab.app.security;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.app.RawHttp;
import dev.devlab.app.RawHttp.Response;
import dev.devlab.app.TestHome;
import dev.devlab.core.vm.VmProvider;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/** project.md 9.4, end to end against the real embedded server. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class SecurityTest {

  static Path home;

  @DynamicPropertySource
  static void home(DynamicPropertyRegistry registry) {
    home = TestHome.register(registry);
  }

  @Value("${local.server.port}")
  int port;

  @Autowired SessionToken token;
  @MockitoBean VmProvider vms;

  @org.junit.jupiter.api.BeforeEach
  void stubVms() {
    dev.devlab.app.TestVms.healthy(vms);
  }

  String cookie() {
    return "Cookie: " + SessionToken.COOKIE + "=" + token.cookieValue();
  }

  @Test
  void noCookie_isRejected() throws Exception {
    Response r = RawHttp.send(port, "GET", "/");

    assertThat(r.status()).isEqualTo(401);
    assertThat(r.body()).contains("open devlab from its app").doesNotContain(token.value());
  }

  @Test
  void wrongCookie_isRejected() throws Exception {
    assertThat(
            RawHttp.send(
                    port, "GET", "/?skipSetup=true", "Cookie: " + SessionToken.COOKIE + "=nope")
                .status())
        .isEqualTo(401);
  }

  @Test
  void staticAssets_arePublic() throws Exception {
    assertThat(RawHttp.send(port, "GET", "/css/app.css").status()).isEqualTo(200);
  }

  @Test
  void loginCodeInUrl_becomesStrictHttpOnlyCookie_andIsRemovedByRedirect() throws Exception {
    String code = token.issueLoginCode();
    Response r = RawHttp.send(port, "GET", "/labs?x=1&token=" + code);

    assertThat(r.status()).isEqualTo(303);
    assertThat(r.header("Location")).isEqualTo("/labs?x=1").doesNotContain(code);
    assertThat(r.header("Set-Cookie"))
        .startsWith(SessionToken.COOKIE + "=" + token.cookieValue())
        .doesNotContain(token.value())
        .contains("HttpOnly")
        .contains("SameSite=Strict")
        .contains("Path=/");
    assertThat(r.header("Referrer-Policy")).isEqualTo("no-referrer");
  }

  @Test
  void loginCode_worksOnlyOnce() throws Exception {
    String code = token.issueLoginCode();

    assertThat(RawHttp.send(port, "GET", "/?token=" + code).status()).isEqualTo(303);
    Response again = RawHttp.send(port, "GET", "/?token=" + code);
    assertThat(again.status()).isEqualTo(401);
    assertThat(again.header("Set-Cookie")).isNull();
  }

  @Test
  void masterTokenOrCookieSecret_inUrl_areNotLoginCodes() throws Exception {
    assertThat(RawHttp.send(port, "GET", "/?token=" + token.value()).status()).isEqualTo(401);
    assertThat(RawHttp.send(port, "GET", "/?token=" + token.cookieValue()).status()).isEqualTo(401);
  }

  @Test
  void masterToken_isNotAValidCookie() throws Exception {
    assertThat(
            RawHttp.send(port, "GET", "/", "Cookie: " + SessionToken.COOKIE + "=" + token.value())
                .status())
        .isEqualTo(401);
  }

  @Test
  void loginCodeEndpoint_needsBearer_andGivesAWorkingCode() throws Exception {
    assertThat(RawHttp.send(port, "POST", "/api/login-code").status()).isEqualTo(401);
    assertThat(
            RawHttp.send(
                    port, "POST", "/api/login-code", cookie(), "Origin: http://127.0.0.1:" + port)
                .status())
        .as("the cookie is not accepted on /api/")
        .isEqualTo(401);

    Response r =
        RawHttp.send(port, "POST", "/api/login-code", "Authorization: Bearer " + token.value());
    assertThat(r.status()).isEqualTo(200);
    String code = r.body().strip();
    assertThat(code).matches("[A-Za-z0-9_-]{43}");
    assertThat(RawHttp.send(port, "GET", "/?token=" + code).status()).isEqualTo(303);
  }

  @Test
  void runningInstance_getsLoginUriFromTheApp() {
    var login =
        new dev.devlab.core.instance.RunningInstance.Instance(port, token.value()).loginUri();

    assertThat(login).isPresent();
    assertThat(login.get().toString())
        .startsWith("http://127.0.0.1:" + port + "/?token=")
        .doesNotContain(token.value());
    assertThat(
            new dev.devlab.core.instance.RunningInstance.Instance(port, "x".repeat(43)).loginUri())
        .isEmpty();
  }

  @Test
  void encodedDotSegments_doNotBypassTheCookieCheck() throws Exception {
    assertThat(RawHttp.send(port, "GET", "/css/%2e%2e/settings").status()).isIn(400, 401);
    assertThat(RawHttp.send(port, "GET", "/css/%2E%2E/vms").status()).isIn(400, 401);
  }

  @Test
  void redirect_neverPointsToAnotherHost() throws Exception {
    Response r = RawHttp.send(port, "GET", "//evil.example/?token=" + token.issueLoginCode());

    if (r.status() == 303) {
      assertThat(r.header("Location")).startsWith("/").doesNotStartWith("//");
    } else {
      assertThat(r.status()).isIn(400, 404);
    }
  }

  @Test
  void securityHeaders_onPagesAndRejections() throws Exception {
    for (Response r :
        new Response[] {
          RawHttp.send(port, "GET", "/?skipSetup=true", cookie()),
          RawHttp.send(port, "GET", "/"),
          RawHttp.send(port, "GET", "/", "Host: evil.example")
        }) {
      assertThat(r.header("Content-Security-Policy"))
          .contains("frame-ancestors 'none'")
          .contains("script-src 'self'")
          .doesNotContain("unsafe-eval");
      assertThat(r.header("X-Frame-Options")).isEqualTo("DENY");
      assertThat(r.header("X-Content-Type-Options")).isEqualTo("nosniff");
    }
  }

  @Test
  void wrongTokenInUrl_isRejected_withoutCookie() throws Exception {
    Response r = RawHttp.send(port, "GET", "/?token=guess");

    assertThat(r.status()).isEqualTo(401);
    assertThat(r.header("Set-Cookie")).isNull();
  }

  @Test
  void foreignHost_isRejected_evenWithCookie() throws Exception {
    // DNS rebinding: evil.example resolves to 127.0.0.1, the browser sends its own Host.
    Response r = RawHttp.send(port, "GET", "/", "Host: evil.example:" + port, cookie());

    assertThat(r.status()).isEqualTo(421);
  }

  @Test
  void localhostHost_isAccepted() throws Exception {
    assertThat(RawHttp.send(port, "GET", "/", "Host: localhost:" + port, cookie()).status())
        .isEqualTo(200);
  }

  @Test
  void wrongPortInHost_isRejected() throws Exception {
    assertThat(RawHttp.send(port, "GET", "/", "Host: 127.0.0.1:1", cookie()).status())
        .isEqualTo(421);
  }

  @Test
  void post_fromForeignOrigin_isBlocked() throws Exception {
    Response r =
        RawHttp.send(
            port, "POST", "/labs/0.1-hello/start", cookie(), "Origin: http://evil.example");

    assertThat(r.status()).isEqualTo(403);
  }

  @Test
  void post_fromOwnOrigin_passesSecurity() throws Exception {
    Response r =
        RawHttp.send(port, "POST", "/nothing-here", cookie(), "Origin: http://127.0.0.1:" + port);

    assertThat(r.status()).isNotIn(401, 403, 421);
  }

  @Test
  void post_withoutOriginOrReferer_needsBearerOnApi() throws Exception {
    assertThat(RawHttp.send(port, "POST", "/labs/x/start", cookie()).status()).isEqualTo(403);
    assertThat(
            RawHttp.send(port, "POST", "/api/nothing", "Authorization: Bearer " + token.value())
                .status())
        .isNotIn(401, 403);
    assertThat(RawHttp.send(port, "POST", "/api/nothing", "Authorization: Bearer wrong").status())
        .isEqualTo(401);
  }

  @Test
  void bearer_isNotAcceptedOutsideApi() throws Exception {
    assertThat(RawHttp.send(port, "GET", "/", "Authorization: Bearer " + token.value()).status())
        .isEqualTo(401);
  }

  @Test
  void sessionFile_hasPortAndToken() throws Exception {
    String json = Files.readString(home.resolve("session.json"));

    assertThat(json).contains("\"port\":" + port).contains("\"token\":\"" + token.value() + "\"");
  }

  @Test
  void tokenToString_isHidden() {
    assertThat(token.toString()).doesNotContain(token.value());
  }
}
