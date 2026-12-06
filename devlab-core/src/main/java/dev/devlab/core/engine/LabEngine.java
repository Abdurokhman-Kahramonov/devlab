package dev.devlab.core.engine;

import dev.devlab.core.doctor.DoctorReport;
import dev.devlab.core.model.CheckReport;
import dev.devlab.core.model.Course;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.VmStatus;
import dev.devlab.core.ssh.ShellListener;
import dev.devlab.core.ssh.ShellSession;
import dev.devlab.core.ssh.ShellSize;
import java.util.List;
import java.util.Locale;

/**
 * The one engine behind both the web UI and the CLI (project.md design rule 6). Long operations
 * return a {@link Job} immediately; follow it through {@link JobManager}.
 */
public interface LabEngine {

  Course course();

  LabDetail lab(String labId, Locale locale);

  Job start(String labId);

  Job reset(String labId);

  /** Synchronous, bounded by the lab's check timeout. */
  CheckReport check(String labId);

  /** Hint number {@code index} (1-based) as Markdown. */
  String hint(String labId, int index, Locale locale);

  ShellSession openShell(String vmName, ShellSize size, ShellListener listener);

  DoctorReport doctor();

  List<VmStatus> vms();

  Job stopAll();

  /** Deletes every devlab VM (Settings → "delete all devlab VMs"). Progress is kept. */
  Job deleteAllVms();

  JobManager jobs();
}
