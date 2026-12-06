package dev.devlab.cli;

import java.io.PrintWriter;
import java.util.Locale;
import picocli.CommandLine.Command;
import picocli.CommandLine.Parameters;
import tools.jackson.databind.JsonNode;

/** The commands that talk to the running app (project.md 10). */
final class LabCommands {

  private LabCommands() {}

  @Command(name = "list", description = "List the course: modules, labs and your progress.")
  static class ListCommand extends ApiCommand {
    @Override
    int run(ApiClient api, PrintWriter out) {
      for (JsonNode module : api.get("/api/course").path("modules")) {
        out.printf(
            "Module %d: %s%n",
            module.path("id").asInt(), TerminalText.safe(module.path("title").asString()));
        for (JsonNode lab : module.path("labs")) {
          out.printf(
              "  %-28s %-46s %-6s %3d min  %s%n",
              lab.path("id").asString(),
              TerminalText.safe(lab.path("title").asString()),
              lab.path("difficulty").asString().toLowerCase(Locale.ROOT),
              lab.path("minutes").asInt(),
              status(lab.path("status").asString()));
        }
      }
      return ExitCodes.OK;
    }

    private static String status(String s) {
      return switch (s) {
        case "COMPLETED" -> "done";
        case "IN_PROGRESS" -> "started";
        default -> "";
      };
    }
  }

  @Command(name = "start", description = "Start a lab: prepare its VMs (shows the progress).")
  static class StartCommand extends ApiCommand {
    @Parameters(paramLabel = "LAB", description = "Lab id or number, e.g. 1.4")
    String lab;

    @Override
    int run(ApiClient api, PrintWriter out) {
      String id = labId(api, lab);
      int code = runJob(api, "/api/labs/" + id + "/start", out);
      if (code == ExitCodes.OK) {
        out.println(
            "Open the terminal and the task with: devlab ui    Check with: devlab check " + lab);
      }
      return code;
    }
  }

  @Command(name = "reset", description = "Reset a lab: clean VMs and set the lab up again.")
  static class ResetCommand extends ApiCommand {
    @Parameters(paramLabel = "LAB", description = "Lab id or number, e.g. 1.4")
    String lab;

    @Override
    int run(ApiClient api, PrintWriter out) {
      return runJob(api, "/api/labs/" + labId(api, lab) + "/reset", out);
    }
  }

  @Command(
      name = "check",
      description = "Check your work. Exit code 0 when the lab is solved, 1 when not yet.")
  static class CheckCommand extends ApiCommand {
    @Parameters(paramLabel = "LAB", description = "Lab id or number, e.g. 1.4")
    String lab;

    @Override
    int run(ApiClient api, PrintWriter out) {
      JsonNode report =
          api.post("/api/labs/" + labId(api, lab) + "/check", ApiClient.CHECK_TIMEOUT);
      int pass = 0;
      int total = 0;
      for (JsonNode item : report.path("items")) {
        String status = item.path("status").asString();
        out.printf("%-4s  %s%n", status, TerminalText.safe(item.path("message").asString()));
        if (!"INFO".equals(status)) {
          total++;
          pass += "PASS".equals(status) ? 1 : 0;
        }
      }
      if (report.path("passed").asBoolean()) {
        out.println("Lab solved. Well done!");
        return ExitCodes.OK;
      }
      out.printf("Not yet: %d of %d checks pass.%n", pass, total);
      return ExitCodes.NOT_PASSED;
    }
  }

  @Command(
      name = "hint",
      description = "Show a hint (1 is a nudge, the last is almost the answer).")
  static class HintCommand extends ApiCommand {
    @Parameters(index = "0", paramLabel = "LAB", description = "Lab id or number, e.g. 1.4")
    String lab;

    @Parameters(
        index = "1",
        arity = "0..1",
        paramLabel = "N",
        description = "Hint number (default 1)")
    int n = 1;

    @Override
    int run(ApiClient api, PrintWriter out) {
      out.println(
          TerminalText.safe(api.getText("/api/labs/" + labId(api, lab) + "/hints/" + n)).strip());
      return ExitCodes.OK;
    }
  }

  @Command(name = "vms", description = "List devlab VMs with their state and address.")
  static class VmsCommand extends ApiCommand {
    @Override
    int run(ApiClient api, PrintWriter out) {
      JsonNode vms = api.get("/api/vms");
      if (vms.isEmpty()) {
        out.println("No devlab VMs yet. They are created when you start a lab.");
      }
      for (JsonNode vm : vms) {
        out.printf(
            "%-10s %-10s %s%n",
            vm.path("name").asString(),
            vm.path("state").asString().toLowerCase(Locale.ROOT),
            TerminalText.safe(vm.path("ipv4").asString("")));
      }
      return ExitCodes.OK;
    }
  }

  @Command(name = "stop-all", description = "Stop every devlab VM (frees memory; work is kept).")
  static class StopAllCommand extends ApiCommand {
    @Override
    int run(ApiClient api, PrintWriter out) {
      return runJob(api, "/api/vms/stop-all", out);
    }
  }

  @Command(
      name = "doctor",
      description = "Check this computer can run devlab. Exit code 1 if something blocks it.")
  static class DoctorCommand extends ApiCommand {
    @Override
    int run(ApiClient api, PrintWriter out) {
      boolean blocked = false;
      for (JsonNode c : api.get("/api/doctor").path("checks")) {
        String level = c.path("level").asString();
        blocked |= "FAIL".equals(level);
        String detail = TerminalText.safe(c.path("detail").asString(""));
        out.printf(
            "[%-4s] %s%s%n",
            level,
            TerminalText.safe(c.path("title").asString()),
            detail.isBlank() ? "" : ": " + detail);
        String fix = TerminalText.safe(c.path("fix").asString(""));
        if (!"OK".equals(level) && !fix.isBlank()) {
          out.println("       Fix: " + fix);
        }
      }
      return blocked ? ExitCodes.NOT_PASSED : ExitCodes.OK;
    }
  }
}
