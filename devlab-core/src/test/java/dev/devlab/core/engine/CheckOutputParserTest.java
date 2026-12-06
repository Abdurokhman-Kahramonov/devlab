package dev.devlab.core.engine;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.model.CheckItem;
import dev.devlab.core.model.CheckStatus;
import java.util.List;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.Arguments;
import org.junit.jupiter.params.provider.MethodSource;

class CheckOutputParserTest {

  final CheckOutputParser parser = new CheckOutputParser();

  static Stream<Arguments> cases() {
    return Stream.of(
        Arguments.of(
            "PASS a\nFAIL b\nINFO c",
            List.of(
                item(CheckStatus.PASS, "a"),
                item(CheckStatus.FAIL, "b"),
                item(CheckStatus.INFO, "c"))),
        Arguments.of(
            "PASS a\r\nFAIL b\r\n",
            List.of(item(CheckStatus.PASS, "a"), item(CheckStatus.FAIL, "b"))),
        Arguments.of("apt noise\n+ set -x line\nPASS ok", List.of(item(CheckStatus.PASS, "ok"))),
        Arguments.of("PASSWORD changed\nPASSED\nFAILURE", List.of()),
        Arguments.of("PASS", List.of(item(CheckStatus.PASS, "(no description)"))),
        Arguments.of(
            "  FAIL   indented and spaced  ",
            List.of(item(CheckStatus.FAIL, "indented and spaced"))),
        Arguments.of("PASS\tTabbed", List.of(item(CheckStatus.PASS, "Tabbed"))),
        Arguments.of("", List.of()),
        Arguments.of("pass lower case", List.of()),
        Arguments.of(
            "PASS has \u001b[31mcolor\u001b[0m codes",
            List.of(item(CheckStatus.PASS, "has [31mcolor[0m codes"))));
  }

  static CheckItem item(CheckStatus s, String m) {
    return new CheckItem(s, m);
  }

  @ParameterizedTest
  @MethodSource("cases")
  void parses(String output, List<CheckItem> expected) {
    assertThat(parser.parse(output)).isEqualTo(expected);
  }

  @Test
  void null_isEmpty() {
    assertThat(parser.parse(null)).isEmpty();
  }

  @Test
  void limits_itemsAndMessageLength() {
    String many = "PASS x\n".repeat(500);
    String longMsg = "FAIL " + "y".repeat(2000);

    assertThat(parser.parse(many)).hasSize(CheckOutputParser.MAX_ITEMS);
    assertThat(parser.parse(longMsg).getFirst().message())
        .hasSize(CheckOutputParser.MAX_MESSAGE + 3);
  }
}
