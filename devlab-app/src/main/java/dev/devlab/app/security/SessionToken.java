package dev.devlab.app.security;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Base64;
import org.springframework.stereotype.Component;

/**
 * The per-run access token (project.md 9.4): 32 random bytes, new on every start. Whoever holds it
 * can drive the learner's VMs, so it is never logged and only leaves the process via the owner-only
 * {@code session.json} and the URL the app opens in the browser.
 */
@Component
public class SessionToken {

  public static final String COOKIE = "devlab_session";
  public static final String QUERY_PARAM = "token";

  private final String value;

  public SessionToken() {
    byte[] bytes = new byte[32];
    new SecureRandom().nextBytes(bytes);
    this.value = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
  }

  public String value() {
    return value;
  }

  /** Constant-time comparison, so response timing reveals nothing about the token. */
  public boolean matches(String candidate) {
    if (candidate == null) {
      return false;
    }
    return MessageDigest.isEqual(
        value.getBytes(StandardCharsets.US_ASCII), candidate.getBytes(StandardCharsets.US_ASCII));
  }

  @Override
  public String toString() {
    return "SessionToken[hidden]";
  }
}
