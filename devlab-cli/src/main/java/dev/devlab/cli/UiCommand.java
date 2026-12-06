package dev.devlab.cli;

import java.io.PrintWriter;
import java.util.concurrent.Callable;
import picocli.CommandLine.Command;
import picocli.CommandLine.Model.CommandSpec;
import picocli.CommandLine.ParentCommand;
import picocli.CommandLine.Spec;

/** {@code devlab ui} (also {@code devlab} with no arguments): open devlab in the browser. */
@Command(name = "ui", description = "Open devlab in your browser (starts it if needed).")
class UiCommand implements Callable<Integer> {

  @ParentCommand DevlabCli root;
  @Spec CommandSpec spec;

  @Override
  public Integer call() {
    PrintWriter out = spec.commandLine().getOut();
    PrintWriter err = spec.commandLine().getErr();
    try {
      root.backend().openUi(out, err);
      return ExitCodes.OK;
    } catch (CliException e) {
      err.println(e.getMessage());
      return e.exitCode();
    } finally {
      out.flush();
      err.flush();
    }
  }
}
