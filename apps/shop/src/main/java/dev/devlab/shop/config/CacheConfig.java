package dev.devlab.shop.config;

import dev.devlab.shop.catalog.ProductService;
import java.time.Duration;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.boot.data.redis.health.DataRedisHealthIndicator;
import org.springframework.boot.health.contributor.HealthIndicator;
import org.springframework.cache.CacheManager;
import org.springframework.cache.concurrent.ConcurrentMapCacheManager;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.env.Environment;
import org.springframework.data.redis.cache.RedisCacheConfiguration;
import org.springframework.data.redis.cache.RedisCacheManager;
import org.springframework.data.redis.connection.RedisConnectionFactory;
import org.springframework.util.StringUtils;

/**
 * Decision D11: the shop needs no external services by default. With {@code REDIS_HOST} set, the
 * product cache lives in Redis and Redis shows up in {@code /actuator/health}; without it, the
 * cache is an in-process map and Redis is never contacted ({@code
 * management.health.redis.enabled=false} switches off Boot's own Redis health check, which would
 * otherwise report DOWN).
 */
@Configuration(proxyBeanMethods = false)
class CacheConfig {

  static final Duration TTL = Duration.ofSeconds(60);

  @Bean
  CacheManager cacheManager(Environment env, ObjectProvider<RedisConnectionFactory> redis) {
    if (StringUtils.hasText(env.getProperty("REDIS_HOST"))) {
      return RedisCacheManager.builder(redis.getObject())
          .cacheDefaults(RedisCacheConfiguration.defaultCacheConfig().entryTtl(TTL))
          .initialCacheNames(java.util.Set.of(ProductService.CACHE))
          .build();
    }
    return new ConcurrentMapCacheManager(ProductService.CACHE);
  }

  @Bean
  @ConditionalOnProperty("REDIS_HOST")
  HealthIndicator redisHealthIndicator(RedisConnectionFactory redis) {
    return new DataRedisHealthIndicator(redis);
  }
}
