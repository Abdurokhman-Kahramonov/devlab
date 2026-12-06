package dev.devlab.cli;

import java.io.PrintWriter;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Callable;
import picocli.CommandLine.Model.CommandSpec;
import picocli.CommandLine.ParentCommand;
import picocli.CommandLine.Spec;
import tools.jackson.databind.JsonNode;

/** A command that needs the running app. Failures become one line on stderr and an exit code. */
abstract class ApiCommand implements Callable<Integer> {

  static final Duration POLL = Duration.ofMillis(500);

  @ParentCommand DevlabCli root;
  @Spec CommandSpec spec;

  abstract int run(ApiClient api, PrintWriter out);

  @Override
  public final Integer call() {
    PrintWriter out = spec.commandLine().getOut();
    PrintWriter err = spec.commandLine().getErr();
    try {
      int code = run(root.backend().connect(err), out);
      out.flush();
      return code;
    } catch (CliException e) {
      out.flush();
      err.println(e.getMessage());
      err.flush();
      return e.exitCode();
    }
  }

  /**
   * A lab id from the command line: the full id ({@code 1.4-processes}) or its number ({@code 1.4})
   * when exactly one lab has it.
   */
  static String labId(ApiClient api, String arg) {
    List<String> ids = new ArrayList<>();
    for (JsonNode module : api.get("/api/course").path("modules")) {
      for (JsonNode lab : module.path("labs")) {
        ids.add(lab.path("id").asString());
      }
    }
    if (ids.contains(arg)) {
      return arg;
    }
    List<String> matches = ids.stream().filter(id -> id.startsWith(arg + "-")).toList();
    if (matches.size() == 1) {
      return matches.getFirst();
    }
    throw new CliException("No lab '" + arg + "'. See the list with: devlab list", ExitCodes.USAGE);
  }

  /** Prints the job's log as it grows; returns when the job ends. */
  static int follow(ApiClient api, String jobId, PrintWriter out) {
    long from = 0;
    while (true) {
      JsonNode r = api.get("/api/jobs/" + jobId + "?from=" + from);
      for (JsonNode line : r.path("lines")) {
        out.println(TerminalText.safe(line.asString()));
      }
      out.flush();
      from = r.path("next").asLong(from);
      JsonNode job = r.path("job");
      String status = job.path("status").asString();
      if (!"RUNNING".equals(status)) {
        String message = TerminalText.safe(job.path("message").asString(""));
        if (!message.isBlank()) {
          out.println(message);
        }
        return "SUCCEEDED".equals(status) ? ExitCodes.OK : ExitCodes.APP_ERROR;
      }
      try {
        Thread.sleep(POLL);
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
        throw new CliException("Stopped following. The job goes on in devlab.");
      }
    }
  }

  /** Starts a job and follows it; a busy app is reported with the job that holds it. */
  static int runJob(ApiClient api, String path, PrintWriter out) {
    String jobId;
    try {
      jobId = api.post(path).path("id").asString();
    } catch (ApiClient.ApiException e) {
      if (e.status() == 409) {
        throw new CliException(
            e.getMessage() + " Wait for it to finish, then try again.", ExitCodes.APP_ERROR);
      }
      throw e;
    }
    return follow(api, jobId, out);
  }
}
