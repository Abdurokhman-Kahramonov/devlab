package dev.devlab.app;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.app.security.SessionToken;
import dev.devlab.core.vm.VmProvider;
import java.net.InetAddress;
import org.apache.catalina.connector.Connector;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.tomcat.TomcatWebServer;
import org.springframework.boot.web.server.context.WebServerApplicationContext;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

// server.address=0.0.0.0 simulates a user (or a bad config) trying to expose devlab on the network.
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = "server.address=0.0.0.0")
class DevlabApplicationTest {

  @DynamicPropertySource
  static void home(DynamicPropertyRegistry registry) {
    TestHome.register(registry);
  }

  @Value("${local.server.port}")
  int port;

  @Autowired WebServerApplicationContext context;
  @Autowired SessionToken token;
  @MockitoBean VmProvider vms;

  @org.junit.jupiter.api.BeforeEach
  void stubVms() {
    dev.devlab.app.TestVms.healthy(vms);
  }

  @Test
  void home_servesCourseMap_withSessionCookie() throws Exception {
    RawHttp.Response r =
        RawHttp.send(
            port,
            "GET",
            "/?skipSetup=true",
            "Cookie: " + SessionToken.COOKIE + "=" + token.cookieValue());

    assertThat(r.status()).isEqualTo(200);
    assertThat(r.body()).contains("Demo lab");
  }

  @Test
  void server_isBoundToLoopback_evenWhenConfiguredForAllInterfaces() {
    Connector connector = ((TomcatWebServer) context.getWebServer()).getTomcat().getConnector();

    InetAddress bound = (InetAddress) connector.getProperty("address");

    assertThat(bound.getHostAddress()).isEqualTo("127.0.0.1");
  }
}
