package dev.devlab.cli;

import dev.devlab.core.Devlab;
import java.util.function.Supplier;
import picocli.CommandLine;
import picocli.CommandLine.Command;

/**
 * Entry point of the {@code devlab} command (project.md 10). With no arguments it opens the UI, so
 * the desktop shortcut and the terminal behave the same (D16).
 */
@Command(
    name = Devlab.NAME,
    mixinStandardHelpOptions = true,
    versionProvider = DevlabCli.Version.class,
    subcommands = {
      UiCommand.class,
      LabCommands.DoctorCommand.class,
      LabCommands.ListCommand.class,
      LabCommands.StartCommand.class,
      LabCommands.CheckCommand.class,
      LabCommands.ResetCommand.class,
      LabCommands.HintCommand.class,
      LabCommands.VmsCommand.class,
      LabCommands.StopAllCommand.class,
      QuitCommand.class,
      LintCommand.class
    },
    description = "devlab, the local DevOps lab. With no command: open it in your browser.",
    exitCodeListHeading = "%nExit codes:%n",
    exitCodeList = {
      "0:OK (check: the lab is solved)",
      "1:check: not solved yet; doctor/lint: problems found",
      "2:Bad command line or unknown lab",
      "3:devlab could not be reached or started, or a job failed"
    })
public class DevlabCli implements Runnable {

  private final Supplier<Backend> backend;
  private Backend resolved;

  public DevlabCli() {
    this(Backend::real);
  }

  DevlabCli(Supplier<Backend> backend) {
    this.backend = backend;
  }

  public static void main(String[] args) {
    System.exit(new CommandLine(new DevlabCli()).execute(args));
  }

  synchronized Backend backend() {
    if (resolved == null) {
      resolved = backend.get();
    }
    return resolved;
  }

  @Override
  public void run() {
    CommandLine self = new CommandLine(this);
    UiCommand ui = new UiCommand();
    ui.root = this;
    CommandLine uiLine = new CommandLine(ui);
    uiLine.setOut(new java.io.PrintWriter(System.out, true));
    uiLine.setErr(new java.io.PrintWriter(System.err, true));
    int code = uiLine.execute();
    if (code != ExitCodes.OK) {
      self.usage(System.out);
    }
  }

  static class Version implements CommandLine.IVersionProvider {
    @Override
    public String[] getVersion() {
      return new String[] {Devlab.NAME + " " + Devlab.version()};
    }
  }
}
