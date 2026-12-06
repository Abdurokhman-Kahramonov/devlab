package dev.devlab.shop;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.cache.CacheManager;
import org.springframework.data.redis.cache.RedisCacheManager;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.GenericContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

/** The production setup: PostgreSQL + Redis, configured only through env-style properties. */
@Testcontainers(disabledWithoutDocker = true)
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class PostgresRedisTest {

  @Container static PostgreSQLContainer postgres = new PostgreSQLContainer("postgres:18-alpine");

  @Container
  static GenericContainer<?> redis =
      new GenericContainer<>("redis:8-alpine").withExposedPorts(6379);

  @DynamicPropertySource
  static void env(DynamicPropertyRegistry env) {
    env.add("DB_URL", postgres::getJdbcUrl);
    env.add("DB_USER", postgres::getUsername);
    env.add("DB_PASSWORD", postgres::getPassword);
    env.add("REDIS_HOST", redis::getHost);
    env.add("REDIS_PORT", () -> redis.getMappedPort(6379));
  }

  @Value("${local.server.port}")
  int port;

  @Autowired CacheManager cacheManager;

  @Test
  void ordersAndCache_workOnPostgresAndRedis() throws Exception {
    Http http = new Http(port);

    assertThat(cacheManager).isInstanceOf(RedisCacheManager.class);
    assertThat(http.get("/api/products/1").body()).contains("\"stock\":50");
    assertThat(http.post("/api/orders", "{\"productId\":1,\"quantity\":2}").status())
        .isEqualTo(201);
    assertThat(http.get("/api/products/1").body()).contains("\"stock\":48");

    Http.Response health = http.get("/actuator/health");
    assertThat(health.status()).isEqualTo(200);
    assertThat(health.body()).contains("UP");
  }
}
