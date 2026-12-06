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
    return "Cookie: " + SessionToken.COOKIE + "=" + token.value();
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
  void tokenInUrl_becomesStrictHttpOnlyCookie_andIsRemovedByRedirect() throws Exception {
    Response r = RawHttp.send(port, "GET", "/labs?x=1&token=" + token.value());

    assertThat(r.status()).isEqualTo(303);
    assertThat(r.header("Location")).isEqualTo("/labs?x=1").doesNotContain(token.value());
    assertThat(r.header("Set-Cookie"))
        .startsWith(SessionToken.COOKIE + "=" + token.value())
        .contains("HttpOnly")
        .contains("SameSite=Strict")
        .contains("Path=/");
    assertThat(r.header("Referrer-Policy")).isEqualTo("no-referrer");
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
