package dev.devlab.app;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.InetAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import org.apache.catalina.connector.Connector;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.tomcat.TomcatWebServer;
import org.springframework.boot.web.server.context.WebServerApplicationContext;

// server.address=0.0.0.0 simulates a user (or a bad config) trying to expose devlab on the network.
@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = "server.address=0.0.0.0")
class DevlabApplicationTest {

  @Value("${local.server.port}")
  int port;

  @Autowired WebServerApplicationContext context;

  @Test
  void home_servesHelloPage_onLoopback() throws Exception {
    HttpResponse<String> response;
    try (HttpClient client = HttpClient.newHttpClient()) {
      response =
          client.send(
              HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/")).build(),
              HttpResponse.BodyHandlers.ofString());
    }

    assertThat(response.statusCode()).isEqualTo(200);
    assertThat(response.body()).contains("Hello devlab");
  }

  @Test
  void server_isBoundToLoopback_evenWhenConfiguredForAllInterfaces() {
    Connector connector = ((TomcatWebServer) context.getWebServer()).getTomcat().getConnector();

    InetAddress bound = (InetAddress) connector.getProperty("address");

    assertThat(bound.getHostAddress()).isEqualTo("127.0.0.1");
  }
}
