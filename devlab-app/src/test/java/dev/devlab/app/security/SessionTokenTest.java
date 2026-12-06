package dev.devlab.app.security;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.Test;

class SessionTokenTest {

  /** A clock the test moves forward by hand. */
  static final class TestClock extends Clock {
    Instant now = Instant.parse("2026-12-07T10:00:00Z");

    @Override
    public ZoneId getZone() {
      return ZoneOffset.UTC;
    }

    @Override
    public Clock withZone(ZoneId zone) {
      return this;
    }

    @Override
    public Instant instant() {
      return now;
    }
  }

  final TestClock clock = new TestClock();
  final SessionToken token = new SessionToken(clock);

  @Test
  void threeSecrets_areDifferent_andUrlSafe() {
    String code = token.issueLoginCode();

    assertThat(List.of(token.value(), token.cookieValue(), code))
        .doesNotHaveDuplicates()
        .allMatch(s -> s.matches("[A-Za-z0-9_-]{43}"));
    assertThat(token.matches(token.cookieValue())).isFalse();
    assertThat(token.matchesCookie(token.value())).isFalse();
  }

  @Test
  void loginCode_isSingleUse() {
    String code = token.issueLoginCode();

    assertThat(token.redeemLoginCode(code)).isTrue();
    assertThat(token.redeemLoginCode(code)).isFalse();
    assertThat(token.redeemLoginCode(null)).isFalse();
    assertThat(token.redeemLoginCode(token.value())).isFalse();
  }

  @Test
  void loginCode_expires() {
    String code = token.issueLoginCode();

    clock.now = clock.now.plus(SessionToken.LOGIN_CODE_TTL).plus(Duration.ofSeconds(1));

    assertThat(token.redeemLoginCode(code)).isFalse();
  }

  @Test
  void openCodes_areCapped_oldestDropped() {
    List<String> codes = new ArrayList<>();
    for (int i = 0; i < SessionToken.MAX_OPEN_LOGIN_CODES + 5; i++) {
      codes.add(token.issueLoginCode());
    }

    assertThat(token.redeemLoginCode(codes.getFirst())).isFalse();
    assertThat(token.redeemLoginCode(codes.getLast())).isTrue();
  }
}
