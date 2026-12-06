package dev.devlab.core;

import dev.devlab.core.doctor.DoctorService;
import dev.devlab.core.doctor.SystemInfo;
import dev.devlab.core.engine.CloudInitRenderer;
import dev.devlab.core.engine.DefaultLabEngine;
import dev.devlab.core.engine.HostsFileSync;
import dev.devlab.core.engine.JobManager;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.labs.LabRepository;
import dev.devlab.core.labs.VmCatalog;
import dev.devlab.core.labs.Yaml;
import dev.devlab.core.progress.ProgressStore;
import dev.devlab.core.ssh.RemoteExec;
import dev.devlab.core.ssh.SshClientService;
import dev.devlab.core.ssh.SshKeyManager;
import dev.devlab.core.ssh.SshRemoteExec;
import dev.devlab.core.ssh.SshShellOpener;
import dev.devlab.core.vm.MultipassProvider;
import dev.devlab.core.vm.VmProvider;
import java.time.Clock;
import java.util.function.Supplier;

/**
 * Wires the real core components together (Multipass, SSH, files under {@code ~/.devlab}). The
 * Spring app and the CLI both start from here so they share one engine setup.
 */
public final class DevlabCore implements AutoCloseable {

  private final DevlabHome home;
  private final LabRepository labs;
  private final VmProvider vms;
  private final SshClientService ssh;
  private final RemoteExec remote;
  private final JobManager jobs;
  private final LabEngine engine;

  private DevlabCore(
      DevlabHome home, ContentDirs content, VmProvider vms, Supplier<String> profile) {
    Clock clock = Clock.systemUTC();
    Yaml yaml = new Yaml();
    this.home = home.ensureDirs();
    this.labs = new LabRepository(content, yaml);
    this.vms = vms;
    VmCatalog catalog = new VmCatalog(content, yaml);
    SshKeyManager keys = new SshKeyManager(home);
    this.ssh = new SshClientService(home, keys, vms::ipv4);
    this.remote = new SshRemoteExec(ssh);
    this.jobs = new JobManager(home, clock);
    this.engine =
        new DefaultLabEngine(
            new DefaultLabEngine.Deps(
                labs,
                catalog,
                vms,
                remote,
                new SshShellOpener(ssh),
                new CloudInitRenderer(content, catalog, yaml, home),
                keys,
                ssh::forget,
                new HostsFileSync(vms, remote),
                jobs,
                new ProgressStore(home.progressFile(), clock),
                new DoctorService(vms, SystemInfo.host(), home.root(), keys::exists),
                profile,
                clock));
  }

  public static DevlabCore create(DevlabHome home, ContentDirs content, Supplier<String> profile) {
    return create(home, content, MultipassProvider.createDefault(), profile);
  }

  /** With a given VM provider (the app passes its bean, so tests can replace it). */
  public static DevlabCore create(
      DevlabHome home, ContentDirs content, VmProvider vms, Supplier<String> profile) {
    return new DevlabCore(home, content, vms, profile);
  }

  public LabEngine engine() {
    return engine;
  }

  public LabRepository labs() {
    return labs;
  }

  public VmProvider vms() {
    return vms;
  }

  /** For tooling and tests only (e.g. running a lab's solution in CI); not exposed in the UI. */
  public RemoteExec remote() {
    return remote;
  }

  public DevlabHome home() {
    return home;
  }

  @Override
  public void close() {
    jobs.close();
    ssh.close();
  }
}
