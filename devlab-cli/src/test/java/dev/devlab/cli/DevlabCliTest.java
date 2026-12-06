package dev.devlab.cli;

import static org.assertj.core.api.Assertions.assertThat;

import java.io.PrintWriter;
import java.io.StringWriter;
import org.junit.jupiter.api.Test;
import picocli.CommandLine;

class DevlabCliTest {

  @Test
  void version_printsNameAndVersion_andExitsZero() {
    StringWriter out = new StringWriter();
    CommandLine cmd = new CommandLine(new DevlabCli());
    cmd.setOut(new PrintWriter(out));

    int exit = cmd.execute("--version");

    assertThat(exit).isZero();
    assertThat(out.toString()).startsWith("devlab ");
  }

  @Test
  void unknownOption_exitsNonZero() {
    CommandLine cmd = new CommandLine(new DevlabCli());
    cmd.setErr(new PrintWriter(new StringWriter()));

    assertThat(cmd.execute("--nope")).isNotZero();
  }
}
