package dev.devlab.shop.chaos;

import dev.devlab.shop.web.ShopException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ThreadLocalRandom;
import java.util.concurrent.atomic.AtomicInteger;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * The faults the chaos endpoints switch on. All limits are fixed here so a typo in a lab can't take
 * down the learner's VM for longer than intended.
 */
public class ChaosState {

  static final int MAX_SLOW_MS = 30_000;
  static final int MAX_LEAK_MB_PER_CALL = 256;
  static final int MAX_LEAK_MB_TOTAL = 1024;
  static final int MAX_CPU_SECONDS = 600;

  private static final Logger log = LoggerFactory.getLogger(ChaosState.class);
  private static final int PAGE = 4096;

  private volatile int slowMs;
  private volatile int errorPercent;
  private final List<byte[]> leaked = new ArrayList<>();
  private final AtomicInteger cpuGeneration = new AtomicInteger();

  public int slowMs() {
    return slowMs;
  }

  public int errorPercent() {
    return errorPercent;
  }

  public synchronized int leakedMb() {
    return leaked.size();
  }

  void slow(int ms) {
    require(ms >= 0 && ms <= MAX_SLOW_MS, "ms must be between 0 and " + MAX_SLOW_MS);
    slowMs = ms;
    log.warn("chaos: every request is delayed by {} ms", ms);
  }

  void errors(int percent) {
    require(percent >= 0 && percent <= 100, "percent must be between 0 and 100");
    errorPercent = percent;
    log.warn("chaos: {}% of requests fail with HTTP 500", percent);
  }

  synchronized void leak(int mb) {
    require(
        mb >= 1 && mb <= MAX_LEAK_MB_PER_CALL, "mb must be between 1 and " + MAX_LEAK_MB_PER_CALL);
    require(
        leaked.size() + mb <= MAX_LEAK_MB_TOTAL,
        "at most " + MAX_LEAK_MB_TOTAL + " MB can be leaked in total; POST /chaos/reset first");
    for (int i = 0; i < mb; i++) {
      byte[] block = new byte[1024 * 1024];
      for (int j = 0; j < block.length; j += PAGE) {
        block[j] = 1; // touch every page so the memory is really used, not just reserved
      }
      leaked.add(block);
    }
    log.warn("chaos: leaked {} MB (total {} MB)", mb, leaked.size());
  }

  void cpu(int seconds) {
    require(seconds >= 1 && seconds <= MAX_CPU_SECONDS, "seconds must be between 1 and 600");
    int generation = cpuGeneration.incrementAndGet();
    long until = System.nanoTime() + seconds * 1_000_000_000L;
    int threads = Runtime.getRuntime().availableProcessors();
    for (int i = 0; i < threads; i++) {
      Thread t =
          new Thread(
              () -> {
                long x = 0;
                while (System.nanoTime() < until && cpuGeneration.get() == generation) {
                  x += ThreadLocalRandom.current().nextInt();
                }
                if (x == 42) {
                  log.trace("unlikely"); // keeps the loop from being optimised away
                }
              },
              "chaos-cpu-" + i);
      t.setDaemon(true);
      t.start();
    }
    log.warn("chaos: burning CPU on {} threads for {} s", threads, seconds);
  }

  synchronized void reset() {
    slowMs = 0;
    errorPercent = 0;
    leaked.clear();
    cpuGeneration.incrementAndGet();
    log.warn("chaos: reset, all faults off");
  }

  /** True for the share of requests that should fail right now. */
  boolean shouldFail() {
    int p = errorPercent;
    return p > 0 && ThreadLocalRandom.current().nextInt(100) < p;
  }

  private static void require(boolean ok, String message) {
    if (!ok) {
      throw ShopException.badRequest(message);
    }
  }
}
