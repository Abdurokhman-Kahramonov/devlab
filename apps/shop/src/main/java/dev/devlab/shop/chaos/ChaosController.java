package dev.devlab.shop.chaos;

import java.util.Map;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.autoconfigure.condition.ConditionalOnBooleanProperty;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/** project.md 11: the chaos endpoints, only with {@code CHAOS_ENABLED=true}. */
@RestController
@RequestMapping("/chaos")
@ConditionalOnBooleanProperty("chaos.enabled")
class ChaosController {

  private static final Logger log = LoggerFactory.getLogger(ChaosController.class);

  private final ChaosState state;
  private final Exiter exiter;

  ChaosController(ChaosState state, Exiter exiter) {
    this.state = state;
    this.exiter = exiter;
  }

  @GetMapping
  Map<String, Object> status() {
    return Map.of(
        "slowMs", state.slowMs(),
        "errorPercent", state.errorPercent(),
        "leakedMb", state.leakedMb());
  }

  @PostMapping("/slow")
  Map<String, Object> slow(@RequestParam int ms) {
    state.slow(ms);
    return status();
  }

  @PostMapping("/errors")
  Map<String, Object> errors(@RequestParam int percent) {
    state.errors(percent);
    return status();
  }

  @PostMapping("/leak")
  Map<String, Object> leak(@RequestParam int mb) {
    state.leak(mb);
    return status();
  }

  @PostMapping("/cpu")
  Map<String, Object> cpu(@RequestParam int seconds) {
    state.cpu(seconds);
    return status();
  }

  @PostMapping("/reset")
  Map<String, Object> reset() {
    state.reset();
    return status();
  }

  /** Exits with code 1 shortly after answering, so the client still sees the response. */
  @PostMapping("/crash")
  Map<String, String> crash() {
    log.error("chaos: crashing on purpose (exit code 1)");
    Thread t =
        new Thread(
            () -> {
              try {
                Thread.sleep(200);
              } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
              }
              exiter.exit(1);
            },
            "chaos-crash");
    t.start();
    return Map.of("status", "crashing");
  }
}
