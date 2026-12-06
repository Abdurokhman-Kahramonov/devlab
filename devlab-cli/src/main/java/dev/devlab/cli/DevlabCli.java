package dev.devlab.cli;

import dev.devlab.core.Devlab;
import picocli.CommandLine;
import picocli.CommandLine.Command;

/** Entry point of the {@code devlab} command. Subcommands are added in later milestones. */
@Command(
    name = Devlab.NAME,
    mixinStandardHelpOptions = true,
    versionProvider = DevlabCli.Version.class,
    subcommands = {LintCommand.class},
    description = "Command-line client for devlab, the local DevOps lab.")
public class DevlabCli implements Runnable {

  public static void main(String[] args) {
    System.exit(new CommandLine(new DevlabCli()).execute(args));
  }

  @Override
  public void run() {
    new CommandLine(this).usage(System.out);
  }

  static class Version implements CommandLine.IVersionProvider {
    @Override
    public String[] getVersion() {
      return new String[] {Devlab.NAME + " " + Devlab.version()};
    }
  }
}
