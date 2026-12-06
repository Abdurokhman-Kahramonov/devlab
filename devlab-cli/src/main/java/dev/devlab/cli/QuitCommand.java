package dev.devlab.cli;

import java.io.PrintWriter;
import java.util.Optional;
import java.util.concurrent.Callable;
import picocli.CommandLine.Command;
import picocli.CommandLine.Model.CommandSpec;
import picocli.CommandLine.ParentCommand;
import picocli.CommandLine.Spec;

/** {@code devlab quit}: stop the devlab app (VMs keep running). Never starts the app. */
@Command(name = "quit", description = "Stop the devlab app. Lab VMs keep running (see stop-all).")
class QuitCommand implements Callable<Integer> {

  @ParentCommand DevlabCli root;
  @Spec CommandSpec spec;

  @Override
  public Integer call() {
    PrintWriter out = spec.commandLine().getOut();
    PrintWriter err = spec.commandLine().getErr();
    try {
      Optional<ApiClient> api = root.backend().ifRunning();
      if (api.isEmpty()) {
        out.println("devlab is not running.");
        return ExitCodes.OK;
      }
      out.println(TerminalText.safe(api.get().post("/api/quit").path("message").asString()));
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
