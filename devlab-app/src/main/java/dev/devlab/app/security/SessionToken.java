package dev.devlab.app.security;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;
import org.springframework.stereotype.Component;

/**
 * The per-run secrets (project.md 9.4), all new on every start and never logged:
 *
 * <ul>
 *   <li><b>master token</b>: in the owner-only {@code session.json}; the CLI sends it as {@code
 *       Authorization: Bearer} on {@code /api/**}.
 *   <li><b>cookie secret</b>: the value of the {@code HttpOnly} session cookie. Separate from the
 *       master token, so a leaked cookie can't be used on the API, and vice versa.
 *   <li><b>login codes</b>: what the browser is opened with ({@code /?token=<code>}). Single use,
 *       valid for {@link #LOGIN_CODE_TTL}. A browser's command line is readable by other local
 *       users on Linux and the URL stays in its history, so the opened URL must be worthless once
 *       used.
 * </ul>
 */
@Component
public class SessionToken {

  public static final String COOKIE = "devlab_session";
  public static final String QUERY_PARAM = "token";
  static final Duration LOGIN_CODE_TTL = Duration.ofMinutes(5);
  static final int MAX_OPEN_LOGIN_CODES = 20;

  private final SecureRandom random = new SecureRandom();
  private final Clock clock;
  private final String value;
  private final String cookieValue;
  private final Map<String, Instant> loginCodes = new LinkedHashMap<>();

  public SessionToken() {
    this(Clock.systemUTC());
  }

  SessionToken(Clock clock) {
    this.clock = clock;
    this.value = randomString();
    this.cookieValue = randomString();
  }

  /** The master token (session.json, CLI Bearer). */
  public String value() {
    return value;
  }

  /** Constant-time check of the master token. */
  public boolean matches(String candidate) {
    return equal(value, candidate);
  }

  public String cookieValue() {
    return cookieValue;
  }

  /** Constant-time check of the session cookie. */
  public boolean matchesCookie(String candidate) {
    return equal(cookieValue, candidate);
  }

  /** A new single-use login code for opening the browser. */
  public synchronized String issueLoginCode() {
    dropExpired();
    while (loginCodes.size() >= MAX_OPEN_LOGIN_CODES) {
      Iterator<String> oldest = loginCodes.keySet().iterator();
      oldest.next();
      oldest.remove();
    }
    String code = randomString();
    loginCodes.put(code, clock.instant().plus(LOGIN_CODE_TTL));
    return code;
  }

  /** True once per issued, unexpired code; the code is used up either way. */
  public synchronized boolean redeemLoginCode(String code) {
    if (code == null) {
      return false;
    }
    Instant expires = loginCodes.remove(code);
    return expires != null && clock.instant().isBefore(expires);
  }

  private void dropExpired() {
    Instant now = clock.instant();
    loginCodes.values().removeIf(expires -> !now.isBefore(expires));
  }

  private String randomString() {
    byte[] bytes = new byte[32];
    random.nextBytes(bytes);
    return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
  }

  private static boolean equal(String expected, String candidate) {
    if (candidate == null) {
      return false;
    }
    return MessageDigest.isEqual(
        expected.getBytes(StandardCharsets.US_ASCII),
        candidate.getBytes(StandardCharsets.US_ASCII));
  }

  @Override
  public String toString() {
    return "SessionToken[hidden]";
  }
}
