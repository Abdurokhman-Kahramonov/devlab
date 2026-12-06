package dev.devlab.app.config;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;

import java.net.InetAddress;
import org.junit.jupiter.api.Test;
import org.springframework.boot.web.server.ConfigurableWebServerFactory;
import org.springframework.core.Ordered;

class LoopbackOnlyCustomizerTest {

  private final LoopbackOnlyCustomizer customizer = new LoopbackOnlyCustomizer();

  @Test
  void customize_setsIpv4Loopback() throws Exception {
    ConfigurableWebServerFactory factory = mock(ConfigurableWebServerFactory.class);

    customizer.customize(factory);

    verify(factory).setAddress(InetAddress.getByName("127.0.0.1"));
  }

  @Test
  void runsAfterBootsOwnCustomizers() {
    assertThat(customizer.getOrder()).isEqualTo(Ordered.LOWEST_PRECEDENCE);
  }
}
