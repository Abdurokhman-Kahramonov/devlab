package dev.devlab.app.web;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.model.VmState;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.text.MessageFormat;
import java.util.Properties;
import java.util.regex.Pattern;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

/**
 * Every UI message goes through MessageFormat ({@code always-use-message-format}), so a lone
 * apostrophe would vanish and a broken pattern would fail the page. Write {@code ''} for one.
 */
class MessagesTest {

  private static final Pattern LONE_APOSTROPHE = Pattern.compile("(?<!')'(?!')");

  @ParameterizedTest
  @ValueSource(strings = {"/messages.properties", "/messages_uz.properties"})
  void everyMessageIsAValidPattern_withDoubledApostrophes(String file) throws IOException {
    Properties messages = new Properties();
    try (InputStream in = getClass().getResourceAsStream(file)) {
      messages.load(new InputStreamReader(in, StandardCharsets.UTF_8));
    }

    assertThat(messages).isNotEmpty();
    messages.forEach((key, value) -> {
      String text = (String) value;
      assertThat(LONE_APOSTROPHE.matcher(text).find())
          .as("%s in %s has a single ' (write '')", key, file)
          .isFalse();
      assertThat(new MessageFormat(text).format(new Object[] {1, 2})).isNotBlank();
    });
  }

  /** The VMs page shows #{vmstate.STATE}; a missing key would render as ??vmstate.X??. */
  @ParameterizedTest
  @ValueSource(strings = {"/messages.properties", "/messages_uz.properties"})
  void everyVmStateHasALabel(String file) throws IOException {
    Properties messages = new Properties();
    try (InputStream in = getClass().getResourceAsStream(file)) {
      messages.load(new InputStreamReader(in, StandardCharsets.UTF_8));
    }

    for (VmState state : VmState.values()) {
      assertThat(messages).as("%s in %s", state, file).containsKey("vmstate." + state);
    }
  }
}
