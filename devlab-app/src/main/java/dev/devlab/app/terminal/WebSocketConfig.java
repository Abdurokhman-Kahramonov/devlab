package dev.devlab.app.terminal;

import dev.devlab.app.security.SessionToken;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;
import org.springframework.web.socket.server.standard.ServletServerContainerFactoryBean;

@Configuration(proxyBeanMethods = false)
@EnableWebSocket
public class WebSocketConfig implements WebSocketConfigurer {

  private final TerminalWebSocketHandler handler;
  private final SessionToken token;

  public WebSocketConfig(TerminalWebSocketHandler handler, SessionToken token) {
    this.handler = handler;
    this.token = token;
  }

  @Override
  public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
    registry
        .addHandler(handler, "/ws/terminal")
        .addInterceptors(new TerminalHandshakeInterceptor(token));
  }

  /** Large pastes arrive as one frame. */
  @Bean
  ServletServerContainerFactoryBean webSocketContainer() {
    ServletServerContainerFactoryBean c = new ServletServerContainerFactoryBean();
    c.setMaxBinaryMessageBufferSize(256 * 1024);
    c.setMaxTextMessageBufferSize(64 * 1024);
    c.setMaxSessionIdleTimeout(0L);
    return c;
  }
}
