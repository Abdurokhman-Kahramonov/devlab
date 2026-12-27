package dev.devlab.core.engine;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.devlab.core.DevlabHome;
import dev.devlab.core.doctor.DoctorService;
import dev.devlab.core.doctor.SystemInfo;
import dev.devlab.core.labs.ContentFixture;
import dev.devlab.core.labs.LabRepository;
import dev.devlab.core.labs.VmCatalog;
import dev.devlab.core.labs.Yaml;
import dev.devlab.core.model.CheckReport;
import dev.devlab.core.model.CheckStatus;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.JobStatus;
import dev.devlab.core.model.LabStatus;
import dev.devlab.core.model.VmState;
import dev.devlab.core.progress.ProgressStore;
import dev.devlab.core.ssh.ExecResult;
import dev.devlab.core.ssh.ShellSize;
import dev.devlab.core.ssh.SshException;
import dev.devlab.core.ssh.SshKeyManager;
import dev.devlab.core.vm.VmException;
import java.nio.file.Path;
import java.time.Clock;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class DefaultLabEngineTest {

  static final String LAB = ContentFixture.LAB_ID;

  @TempDir Path dir;
  ContentFixture content;
  FakeVmProvider vms;
  FakeRemoteExec remote;
  JobManager jobs;
  ProgressStore progress;
  List<String> forgotten;
  DefaultLabEngine engine;
  DevlabHome home;

  @BeforeEach
  void setUp() {
    content = ContentFixture.create(dir.resolve("content"));
    content.write("labs/01-foundation/1.1-hello/README.uz.md", "# Salom\n");
    content.write("labs/01-foundation/1.1-hello/files/app.conf", "port=80\n");
    vms = new FakeVmProvider();
    remote = new FakeRemoteExec();
    vms.onWipe = name -> remote.uploads.remove(name + ":" + DefaultLabEngine.LAB_MARKER);
    home = new DevlabHome(dir.resolve("home")).ensureDirs();
    jobs = new JobManager(home, Clock.systemUTC());
    progress = new ProgressStore(home.progressFile(), Clock.systemUTC());
    forgotten = new ArrayList<>();
    engine = newEngine();
    engine.firstBootPause = Duration.ZERO;
  }

  DefaultLabEngine newEngine() {
    Yaml yaml = new Yaml();
    VmCatalog catalog = new VmCatalog(content.dirs(), yaml);
    return new DefaultLabEngine(
        new DefaultLabEngine.Deps(
            new LabRepository(content.dirs(), yaml),
            catalog,
            vms,
            remote,
            (vm, size, listener) -> {
              throw new UnsupportedOperationException();
            },
            new CloudInitRenderer(content.dirs(), catalog, yaml, home),
            new SshKeyManager(home),
            forgotten::add,
            new HostsFileSync(vms, remote),
            jobs,
            progress,
            new DoctorService(vms, SystemInfo.host(), home.root(), () -> true),
            () -> "lite",
            Clock.systemUTC()));
  }

  @AfterEach
  void tearDown() {
    jobs.close();
  }

  Job run(Job job) {
    return JobManagerTest.await(jobs, job.id());
  }

  @Test
  void start_missingVm_launches_snapshots_syncsHosts_runsSetup() {
    Job done = run(engine.start(LAB));

    assertThat(done.status()).as(done.message()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(vms.ops).containsExactly("launch lab1", "stop lab1", "snapshot lab1", "start lab1");
    assertThat(forgotten).containsExactly("lab1");
    assertThat(remote.commands)
        .anySatisfy(c -> assertThat(c).isEqualTo("lab1: cloud-init status --wait"));
    assertThat(remote.commands).anySatisfy(c -> assertThat(c).contains(HostsFileSync.BLOCK_FILE));
    assertThat(remote.uploads.get("lab1:" + HostsFileSync.BLOCK_FILE))
        .contains("lab1")
        .startsWith("# BEGIN devlab");
    assertThat(remote.uploads)
        .containsKeys(
            "lab1:/opt/devlab/run/1.1-hello/setup.sh",
            "lab1:/opt/devlab/run/1.1-hello/files/app.conf",
            "lab1:/opt/devlab/lib/check.sh");
    assertThat(remote.commands.getLast())
        .isEqualTo(
            "lab1: cd /opt/devlab/run/1.1-hello && timeout -k 10 60 bash /opt/devlab/run/1.1-hello/setup.sh");
    assertThat(progress.get(LAB).status()).isEqualTo(LabStatus.IN_PROGRESS);
    assertThat(done.message()).startsWith("Lab ready");
  }

  void markLab(String vm, String labId) {
    remote.uploads.put(vm + ":" + DefaultLabEngine.LAB_MARKER, labId + "\n");
  }

  boolean setupRan() {
    return remote.commands.stream().anyMatch(c -> c.contains("setup.sh"));
  }

  @Test
  void start_writesLabMarker_onEveryLabVm() {
    run(engine.start(LAB));

    assertThat(remote.uploads.get("lab1:" + DefaultLabEngine.LAB_MARKER)).isEqualTo(LAB + "\n");
  }

  @Test
  void start_sameLabAgain_resumes_withoutSetupOrRestore() {
    vms.with("lab1", VmState.STOPPED);
    markLab("lab1", LAB);

    Job done = run(engine.start(LAB));

    assertThat(done.status()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(vms.ops).containsExactly("start lab1");
    assertThat(setupRan()).isFalse();
    assertThat(done.message()).contains("Continuing where you left off");
    assertThat(progress.get(LAB).status()).isEqualTo(LabStatus.IN_PROGRESS);
  }

  @Test
  void start_twice_secondStartKeepsTheLearnersWork() {
    run(engine.start(LAB));
    remote.commands.clear();
    vms.ops.clear();

    Job again = run(engine.start(LAB));

    assertThat(again.message()).contains("Continuing");
    assertThat(vms.ops).isEmpty();
    assertThat(setupRan()).isFalse();
  }

  @Test
  void start_vmUsedByAnotherLab_isRestoredToClean_thenSetUp() {
    vms.with("lab1", VmState.STOPPED);
    vms.snapshots.add("lab1." + DefaultLabEngine.CLEAN_SNAPSHOT);
    markLab("lab1", "1.2-other");

    Job done = run(engine.start(LAB));

    assertThat(done.status()).as(done.message()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(vms.ops).containsExactly("start lab1", "stop lab1", "restore lab1", "start lab1");
    assertThat(setupRan()).isTrue();
    assertThat(remote.uploads.get("lab1:" + DefaultLabEngine.LAB_MARKER)).isEqualTo(LAB + "\n");
    assertThat(done.message()).doesNotContain("Continuing");
  }

  @Test
  void start_vmWithoutMarker_isRestoredToClean_thenSetUp() {
    vms.with("lab1", VmState.RUNNING);
    vms.snapshots.add("lab1." + DefaultLabEngine.CLEAN_SNAPSHOT);

    run(engine.start(LAB));

    assertThat(vms.ops).containsExactly("stop lab1", "restore lab1", "start lab1");
    assertThat(setupRan()).isTrue();
  }

  @Test
  void start_stopsOtherDevlabVms() {
    vms.with("lab1", VmState.RUNNING).with("web1", VmState.RUNNING);
    markLab("lab1", LAB);

    run(engine.start(LAB));

    assertThat(vms.ops).containsExactly("stop web1");
  }

  @Test
  void reset_restoresCleanSnapshot() {
    run(engine.start(LAB));
    vms.ops.clear();

    Job done = run(engine.reset(LAB));

    assertThat(done.status()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(vms.ops).containsExactly("stop lab1", "restore lab1", "start lab1");
  }

  @Test
  void snapshotsUnsupported_startWorks_andResetRecreates() {
    vms.snapshotsSupported = false;
    assertThat(run(engine.start(LAB)).status()).isEqualTo(JobStatus.SUCCEEDED);
    vms.ops.clear();
    forgotten.clear();

    Job done = run(engine.reset(LAB));

    assertThat(done.status()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(vms.ops).containsExactly("delete lab1", "launch lab1");
    assertThat(forgotten).containsExactly("lab1");
  }

  @Test
  void reset_missingSnapshot_fallsBackToRecreate() {
    vms.with("lab1", VmState.RUNNING);

    Job done = run(engine.reset(LAB));

    assertThat(done.status()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(vms.ops).startsWith("stop lab1", "restore lab1", "delete lab1", "launch lab1");
  }

  @Test
  void setupFailure_failsJob_withReadableMessage() {
    remote.respond("setup.sh", 3, "apt failed");

    Job done = run(engine.start(LAB));

    assertThat(done.status()).isEqualTo(JobStatus.FAILED);
    assertThat(done.message()).contains("Lab setup on lab1 failed (exit code 3)");
    assertThat(jobs.lines(done.id())).contains("  apt failed");
    assertThat(progress.get(LAB).status()).isEqualTo(LabStatus.NOT_STARTED);
  }

  @Test
  void setupTimeout_failsJob() {
    remote.respond("setup.sh", new ExecResult(-1, "", true));

    assertThat(run(engine.start(LAB)).message()).contains("did not finish within 60 seconds");
  }

  @Test
  void cloudInitFailure_failsJob_andShowsWhy() {
    remote.respond("cloud-init status --wait", 1, "status: error");
    remote.respond("cloud-init-output.log", 0, "curl: (28) timed out");

    Job done = run(engine.start(LAB));

    assertThat(done.message()).contains("did not finish its first-boot setup");
    assertThat(jobs.lines(done.id())).contains("  curl: (28) timed out");
  }

  @Test
  void cloudInitTimeout_showsTheLogToo() {
    remote.respond("cloud-init status --wait", new ExecResult(-1, "", true));
    remote.respond("cloud-init-output.log", 0, "Downloading k3d...");

    Job done = run(engine.start(LAB));

    assertThat(done.message()).contains("did not finish its first-boot setup");
    assertThat(jobs.lines(done.id())).contains("  Downloading k3d...");
  }

  @Test
  void unreadableFirstBootLog_doesNotHideTheFailure() {
    for (RuntimeException e :
        List.of(new SshException("no route"), new VmException("Multipass hangs", "x"))) {
      remote.respond("cloud-init status --wait", 1, "status: error");
      remote.failures.put("cloud-init-output.log", e);

      Job done = run(engine.reset(LAB));

      assertThat(done.message()).contains("did not finish its first-boot setup");
      assertThat(jobs.lines(done.id())).contains("  (its log can't be read)");
    }
  }

  /** What the engine asks a VM whose first boot takes longer than Multipass waits (D93). */
  private static final String PROGRESS = "grep -E '^(Downloading|devlab:) '";

  private void launchTimesOut() {
    vms.launchFailure = new VmException("Multipass failed to launch: timed out.", "socket");
    vms.launchFailureLeavesVm = true;
  }

  @Test
  void launchTimeout_whileTheVmStillInstalls_goesOnWaiting_andShowsEachLineOnce() {
    launchTimesOut();
    remote.respondInTurn(
        PROGRESS,
        "status: running\nDownloading k3d...",
        "status: running\nDownloading k3d...",
        "status: running\nDownloading k3d...\ndevlab: images ready",
        "status: done\nDownloading k3d...\ndevlab: images ready\ndevlab: lab1 ready");

    Job done = run(engine.start(LAB));

    assertThat(done.status()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(vms.ops).containsExactly("launch lab1", "stop lab1", "snapshot lab1", "start lab1");
    assertThat(jobs.lines(done.id()))
        .anyMatch(l -> l.contains("The first boot of lab1 goes on"))
        .filteredOn(l -> l.startsWith("  "))
        .containsExactly("  Downloading k3d...", "  devlab: images ready", "  devlab: lab1 ready");
  }

  @Test
  void launchTimeout_someQuestionsWithoutAnswer_doNotEndTheWait() {
    launchTimesOut();
    SshException lost = new SshException("Lost the SSH connection");
    // 9 in all, more than devlab accepts in a row.
    remote.respondInTurn(
        PROGRESS,
        lost,
        "",
        "status: running",
        lost,
        lost,
        lost,
        lost,
        lost,
        lost,
        lost,
        "status: done");

    assertThat(run(engine.start(LAB)).status()).isEqualTo(JobStatus.SUCCEEDED);
    // Given up too early, the job would succeed too, with cloud-init's own wait.
    assertThat(remote.commands).filteredOn(c -> c.contains(PROGRESS)).hasSize(11);
  }

  @Test
  void launchTimeout_longQuiet_saysThatItGoesOn_butNewsStartsTheCountAgain() {
    launchTimesOut();
    int quiet = DefaultLabEngine.FIRST_BOOT_QUIET;
    List<Object> answers = new ArrayList<>(Collections.nCopies(quiet, "status: running"));
    answers.addAll(Collections.nCopies(quiet, "status: running\nDownloading k3d..."));
    answers.add("status: done");
    remote.respondInTurn(PROGRESS, answers.toArray());

    Job done = run(engine.start(LAB));

    assertThat(jobs.lines(done.id())).containsOnlyOnce("  still at work...");
  }

  @Test
  void launchTimeout_multipassBusyOrVmStarting_isAskedAgain() {
    launchTimesOut();
    remote.respondInTurn(PROGRESS, "status: running", "status: done");
    for (VmState first : List.of(VmState.STARTING, VmState.UNKNOWN)) {
      vms.vms.clear();
      vms.snapshots.clear();
      vms.stateAfterFailedLaunch = first;

      Job done = run(engine.reset(LAB));

      assertThat(done.status()).as(first.name()).isEqualTo(JobStatus.SUCCEEDED);
    }
  }

  @Test
  void launchTimeout_andTheFirstBootFailsLater_showsWhy() {
    launchTimesOut();
    remote.respondInTurn(PROGRESS, "status: running", "status: error");
    remote.respond("cloud-init status --wait", 1, "");
    remote.respond("cloud-init status --long", 0, "curl: (28) timed out");

    Job done = run(engine.start(LAB));

    assertThat(done.message()).contains("did not finish its first-boot setup");
    assertThat(jobs.lines(done.id())).contains("  curl: (28) timed out");
    assertThat(vms.ops).containsExactly("launch lab1");
  }

  @Test
  void launchTimeout_neverReady_endsAfterAllQuestions() {
    launchTimesOut();
    remote.respondInTurn(PROGRESS, "status: running");
    remote.respond("cloud-init status --wait", new ExecResult(-1, "", true));

    assertThat(run(engine.start(LAB)).message()).contains("did not finish its first-boot setup");
    assertThat(remote.commands)
        .filteredOn(c -> c.contains(PROGRESS))
        .hasSize(DefaultLabEngine.FIRST_BOOT_QUESTIONS);
  }

  @Test
  void launchTimeout_andTheVmNeverAnswers_showsProviderMessage() {
    launchTimesOut();
    remote.respondInTurn(PROGRESS, new SshException("no route"));

    assertThat(run(engine.start(LAB)).message())
        .isEqualTo("Multipass failed to launch: timed out.");
    assertThat(remote.commands)
        .filteredOn(c -> c.contains(PROGRESS))
        .hasSize(DefaultLabEngine.FIRST_BOOT_NO_ANSWERS);
  }

  @Test
  void launchTimeout_afterTheFirstBootFailed_showsTheLogOfTheVmThatIsThere() {
    launchTimesOut();
    remote.respondInTurn(PROGRESS, "status: error");
    remote.respond("cloud-init-output.log", 0, "Downloading k3d...");

    Job done = run(engine.start(LAB));

    assertThat(done.message()).isEqualTo("Multipass failed to launch: timed out.");
    assertThat(jobs.lines(done.id())).contains("  Downloading k3d...");
  }

  @Test
  void launchFailure_showsProviderMessage() {
    vms.launchFailure = new VmException("Multipass is not running. Start it.", "socket");

    Job done = run(engine.start(LAB));

    assertThat(done.status()).isEqualTo(JobStatus.FAILED);
    assertThat(done.message()).isEqualTo("Multipass is not running. Start it.");
    assertThat(remote.commands).isEmpty();
  }

  @Test
  void secondJob_whileFirstRuns_isBusy_andCheckIsRefused() throws Exception {
    CountDownLatch inSetup = new CountDownLatch(1);
    CountDownLatch release = new CountDownLatch(1);
    remote.block("setup.sh", inSetup, release);
    Job first = engine.start(LAB);
    assertThat(inSetup.await(10, TimeUnit.SECONDS)).isTrue();

    assertThatThrownBy(() -> engine.reset(LAB)).isInstanceOf(JobBusyException.class);
    assertThatThrownBy(() -> engine.stopAll()).isInstanceOf(JobBusyException.class);
    assertThatThrownBy(() -> engine.check(LAB)).isInstanceOf(JobBusyException.class);

    release.countDown();
    assertThat(run(first).status()).isEqualTo(JobStatus.SUCCEEDED);
  }

  @Test
  void check_allPass_completesLab() {
    run(engine.start(LAB));
    remote.respond("check.sh", 0, "PASS file exists\nINFO took 2s\nnoise line\n");

    CheckReport report = engine.check(LAB);

    assertThat(report.passed()).isTrue();
    assertThat(report.items())
        .extracting(i -> i.status())
        .containsExactly(CheckStatus.PASS, CheckStatus.INFO);
    assertThat(remote.uploads).containsKey("lab1:/opt/devlab/run/1.1-hello/check.sh");
    assertThat(progress.get(LAB).status()).isEqualTo(LabStatus.COMPLETED);
  }

  @Test
  void check_withFail_isNotPassed() {
    run(engine.start(LAB));
    remote.respond("check.sh", 1, "PASS a\nFAIL b\n");

    CheckReport report = engine.check(LAB);

    assertThat(report.passed()).isFalse();
    assertThat(progress.get(LAB).status()).isEqualTo(LabStatus.IN_PROGRESS);
    assertThat(progress.get(LAB).checks()).isEqualTo(1);
  }

  @Test
  void check_exitZeroButFailLine_isNotPassed() {
    run(engine.start(LAB));
    remote.respond("check.sh", 0, "PASS a\nFAIL b\n");

    assertThat(engine.check(LAB).passed()).isFalse();
  }

  @Test
  void check_timeout_addsFailItem() {
    run(engine.start(LAB));
    remote.respond("check.sh", 124, "PASS a\n");

    CheckReport report = engine.check(LAB);

    assertThat(report.passed()).isFalse();
    assertThat(report.items().getLast().message()).contains("did not finish within 30 seconds");
  }

  @Test
  void check_noOutput_isReportedAsLabBug() {
    run(engine.start(LAB));
    remote.respond("check.sh", 0, "");

    assertThat(engine.check(LAB).items())
        .singleElement()
        .satisfies(i -> assertThat(i.message()).contains("no results"));
  }

  @Test
  void check_sshLockedOutOfTheOnlyVm_isAFailItem_notAnError() {
    run(engine.start(LAB));
    remote.unreachable.add("lab1");

    CheckReport report = engine.check(LAB);

    assertThat(report.passed()).isFalse();
    assertThat(report.exitCode()).isEqualTo(DefaultLabEngine.SSH_FAILED);
    assertThat(report.items())
        .singleElement()
        .satisfies(i -> {
          assertThat(i.status()).isEqualTo(CheckStatus.FAIL);
          assertThat(i.message()).contains("could not reach lab1").contains("Reset");
        });
    // Recorded as a failed check: the lab stays in progress.
    assertThat(progress.get(LAB).checks()).isEqualTo(1);
    assertThat(progress.get(LAB).status()).isEqualTo(LabStatus.IN_PROGRESS);
  }

  @Test
  void check_sshConnectionLostWhileTheScriptRuns_isTheSameFailItem() {
    run(engine.start(LAB));
    remote.dropsOnExec.add("lab1"); // the upload works, running the script loses the connection

    CheckReport report = engine.check(LAB);

    assertThat(remote.uploads).containsKey("lab1:/opt/devlab/run/1.1-hello/check.sh");
    assertThat(report.passed()).isFalse();
    assertThat(report.items())
        .extracting(i -> i.status() + " " + i.message())
        .containsExactly("FAIL " + DefaultLabEngine.lockedOut("lab1"));
    assertThat(progress.get(LAB).status()).isEqualTo(LabStatus.IN_PROGRESS);
  }

  @Test
  void check_sshLockedOutOfOneVm_keepsTheOtherVmsResults() {
    twoVmLab();
    run(engine.start(LAB));
    remote.respond("check.sh", 0, "PASS one\n");
    remote.unreachable.add("lab2");

    CheckReport report = engine.check(LAB);

    assertThat(report.passed()).isFalse();
    assertThat(report.exitCode()).isEqualTo(DefaultLabEngine.SSH_FAILED);
    assertThat(report.items())
        .extracting(i -> i.status() + " " + i.message())
        .containsExactly("PASS one", "FAIL " + DefaultLabEngine.lockedOut("lab2"));
  }

  @Test
  void start_saysWhichVmsTheLabUses_andHowMuchMemory() {
    Job done = run(engine.start(LAB));

    // Profile lite: 1 GB per VM.
    assertThat(jobs.lines(done.id()))
        .first()
        .isEqualTo("This lab uses 1 VM: lab1 (about 1 GB of memory).");
    assertThat(jobs.lines(done.id())).noneMatch(l -> l.startsWith("Creating VM 1 of"));
  }

  @Test
  void start_warnsAboutTheSlowFirstStart_onlyWhenAVmIsCreated() {
    Job first = run(engine.start(LAB));
    Job second = run(engine.start(LAB));

    assertThat(jobs.lines(first.id())).containsOnlyOnce(DefaultLabEngine.firstStart("lab1"));
    assertThat(jobs.lines(second.id())).noneMatch(l -> l.startsWith("First start of"));
  }

  @Test
  void start_multiVm_countsTheVms_whileCreatingThem() {
    twoVmLab();

    Job done = run(engine.start(LAB));

    List<String> lines = jobs.lines(done.id());
    assertThat(lines).first().isEqualTo("This lab uses 2 VMs: lab1, lab2 (about 2 GB of memory).");
    assertThat(lines).contains("Creating VM 1 of 2: lab1", "Creating VM 2 of 2: lab2");
    assertThat(lines.indexOf("Creating VM 1 of 2: lab1"))
        .isLessThan(lines.indexOf("Creating VM 2 of 2: lab2"));
  }

  @Test
  void start_multiVm_onlyOneMissing_isNotCounted() {
    twoVmLab();
    run(engine.start(LAB));
    vms.vms.remove("lab2"); // e.g. deleted on the VMs page

    Job done = run(engine.start(LAB));

    assertThat(jobs.lines(done.id())).noneMatch(l -> l.startsWith("Creating VM "));
    assertThat(vms.ops).contains("launch lab2");
  }

  @Test
  void start_mixedVmSizes_addUp() {
    twoVmLab();
    content.write(
        "vms/lab2.yaml",
        """
        name: lab2
        image: "24.04"
        size: { cpus: 1, memory: 512M, disk: 5G }
        cloudInit: [base-cloud-init.yaml]
        """);
    engine = newEngine();

    Job done = run(engine.start(LAB));

    assertThat(jobs.lines(done.id()))
        .first()
        .isEqualTo("This lab uses 2 VMs: lab1, lab2 (about 1.5 GB of memory).");
  }

  @Test
  void start_vmSizeThatCantBeRead_leavesTheMemoryOut_andStillStarts() {
    twoVmLab();
    content.write(
        "vms/lab2.yaml",
        """
        name: lab2
        image: "24.04"
        size: { cpus: 1, memory: lots, disk: 5G }
        cloudInit: [base-cloud-init.yaml]
        """);
    engine = newEngine();

    Job done = run(engine.start(LAB));

    assertThat(jobs.lines(done.id())).first().isEqualTo("This lab uses 2 VMs: lab1, lab2.");
  }

  @Test
  void setupList_sameVmTwice_runsInListOrder_andCopiesFilesOncePerVm() {
    twoVmLab();
    content.write("labs/01-foundation/1.1-hello/break.sh", "#!/usr/bin/env bash\necho broken\n");
    content.labYaml(
        content
            .read("labs/01-foundation/1.1-hello/lab.yaml")
            .replace(
                "  - { on: lab2, script: setup-lab2.sh, timeoutSeconds: 60 }\n",
                "  - { on: lab2, script: setup-lab2.sh, timeoutSeconds: 60 }\n"
                    + "  - { on: lab1, script: break.sh, timeoutSeconds: 60 }\n"));
    engine = newEngine();

    Job done = run(engine.start(LAB));

    assertThat(done.status()).as(done.message()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(remote.commands.stream().filter(c -> c.contains("bash /opt")))
        .extracting(c -> c.substring(0, c.indexOf(':')) + " " + c.substring(c.lastIndexOf('/') + 1))
        .containsExactly("lab1 setup.sh", "lab2 setup-lab2.sh", "lab1 break.sh");
    String appConf = "/opt/devlab/run/1.1-hello/files/app.conf";
    assertThat(remote.uploadLog.stream().filter(u -> u.endsWith(appConf)))
        .containsExactly("lab1:" + appConf, "lab2:" + appConf);
  }

  @Test
  void setupList_sameScriptOnTwoVms_isUploadedToBoth() {
    twoVmLab();
    content.labYaml(
        content
            .read("labs/01-foundation/1.1-hello/lab.yaml")
            .replace("on: lab2, script: setup-lab2.sh", "on: lab2, script: setup.sh"));
    engine = newEngine();

    Job done = run(engine.start(LAB));

    assertThat(done.status()).as(done.message()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(remote.uploads)
        .containsKeys(
            "lab1:/opt/devlab/run/1.1-hello/setup.sh", "lab2:/opt/devlab/run/1.1-hello/setup.sh");
    assertThat(remote.commands.stream().filter(c -> c.endsWith("/setup.sh")))
        .extracting(c -> c.substring(0, c.indexOf(':')))
        .containsExactly("lab1", "lab2");
  }

  @Test
  void reset_alsoSaysWhichVmsTheLabUses() {
    run(engine.start(LAB));

    Job done = run(engine.reset(LAB));

    assertThat(jobs.lines(done.id())).first().asString().startsWith("This lab uses 1 VM: lab1");
  }

  @Test
  void memorySizes_areReadInMultipassNotation() {
    assertThat(DefaultLabEngine.megabytes("1G")).isEqualTo(1024);
    assertThat(DefaultLabEngine.megabytes("512M")).isEqualTo(512);
    assertThat(DefaultLabEngine.megabytes("2GiB")).isEqualTo(2048);
    assertThat(DefaultLabEngine.megabytes("1.5G")).isEqualTo(1536);
    assertThat(DefaultLabEngine.megabytes("nonsense")).isZero();
    assertThat(DefaultLabEngine.megabytes(null)).isZero();
    assertThat(DefaultLabEngine.gigabytes(3072)).isEqualTo("3 GB");
    assertThat(DefaultLabEngine.gigabytes(1536)).isEqualTo("1.5 GB");
  }

  /** A lab on lab1 + lab2 with list-form setup and check (D14). */
  void twoVmLab() {
    content.write(
        "vms/lab2.yaml",
        """
        name: lab2
        image: "24.04"
        size: standard
        cloudInit: [base-cloud-init.yaml]
        """);
    content.write("labs/01-foundation/1.1-hello/setup-lab2.sh", "#!/usr/bin/env bash\necho two\n");
    content.write(
        "labs/01-foundation/1.1-hello/check-lab2.sh", "#!/usr/bin/env bash\necho PASS two\n");
    content.labYaml(
        ContentFixture.LAB_YAML
            .replace("vms: [lab1]", "vms: [lab1, lab2]")
            .replace(
                """
                setup:
                  on: lab1
                  script: setup.sh
                  timeoutSeconds: 60
                check:
                  on: lab1
                  script: check.sh
                  timeoutSeconds: 30
                """,
                """
                setup:
                  - { on: lab1, script: setup.sh, timeoutSeconds: 60 }
                  - { on: lab2, script: setup-lab2.sh, timeoutSeconds: 60 }
                check:
                  - { on: lab1, script: check.sh, timeoutSeconds: 30 }
                  - { on: lab2, script: check-lab2.sh, timeoutSeconds: 30 }
                """));
    engine = newEngine(); // the lab repository reads lab.yaml once
  }

  @Test
  void multiVm_setupRunsInOrder_onEachVm_andMarksBoth() {
    twoVmLab();

    Job done = run(engine.start(LAB));

    assertThat(done.status()).as(done.message()).isEqualTo(JobStatus.SUCCEEDED);
    List<String> setups = remote.commands.stream().filter(c -> c.contains("bash /opt")).toList();
    assertThat(setups).hasSize(2);
    assertThat(setups.get(0)).startsWith("lab1: ").endsWith("/setup.sh");
    assertThat(setups.get(1)).startsWith("lab2: ").endsWith("/setup-lab2.sh");
    assertThat(remote.uploads)
        .containsKeys(
            "lab1:" + DefaultLabEngine.LAB_MARKER,
            "lab2:" + DefaultLabEngine.LAB_MARKER,
            "lab2:/opt/devlab/lib/check.sh");
  }

  @Test
  void multiVm_oneVmFromAnotherLab_resetsBoth() {
    twoVmLab();
    vms.with("lab1", VmState.RUNNING).with("lab2", VmState.RUNNING);
    vms.snapshots.add("lab1.clean");
    vms.snapshots.add("lab2.clean");
    markLab("lab1", LAB);
    markLab("lab2", "1.9-other");

    run(engine.start(LAB));

    assertThat(vms.ops).contains("restore lab1", "restore lab2");
    assertThat(setupRan()).isTrue();
  }

  @Test
  void multiVm_check_concatenatesResults() {
    twoVmLab();
    run(engine.start(LAB));
    remote.respond("check.sh", 0, "PASS one");
    remote.respond("check-lab2.sh", 0, "PASS two");

    CheckReport report = engine.check(LAB);

    assertThat(report.items()).extracting(i -> i.message()).containsExactly("one", "two");
    assertThat(report.passed()).isTrue();
  }

  @Test
  void multiVm_check_failsIfOneScriptFails() {
    twoVmLab();
    run(engine.start(LAB));
    remote.respond("check-lab2.sh", 1, "FAIL lab2 can still reach port 9090");
    remote.respond("check.sh", 0, "PASS one");

    CheckReport report = engine.check(LAB);

    assertThat(report.passed()).isFalse();
    assertThat(report.items()).extracting(i -> i.status()).contains(CheckStatus.FAIL);
  }

  @Test
  void multiVm_check_secondVmNotRunning_runsNothing() {
    twoVmLab();
    vms.with("lab1", VmState.RUNNING).with("lab2", VmState.STOPPED);

    CheckReport report = engine.check(LAB);

    assertThat(report.passed()).isFalse();
    assertThat(report.items().getFirst().message()).contains("lab2").contains("not running");
    assertThat(remote.commands).isEmpty();
  }

  @Test
  void check_vmNotRunning_doesNotRunScript() {
    CheckReport report = engine.check(LAB);

    assertThat(report.passed()).isFalse();
    assertThat(report.items().getFirst().message()).contains("not running");
    assertThat(remote.commands).isEmpty();
  }

  @Test
  void hints_inOrder_localized_andCounted() {
    content.write("labs/01-foundation/1.1-hello/hints/1.uz.md", "Atrofga qarang.\n");

    assertThat(engine.hint(LAB, 1, Locale.ENGLISH)).isEqualTo("Look around.\n");
    assertThat(engine.hint(LAB, 1, Locale.forLanguageTag("uz"))).isEqualTo("Atrofga qarang.\n");
    assertThat(progress.get(LAB).hintsUsed()).isEqualTo(1);
    assertThatThrownBy(() -> engine.hint(LAB, 2, Locale.ENGLISH))
        .isInstanceOf(LabNotFoundException.class);
    assertThatThrownBy(() -> engine.hint(LAB, 0, Locale.ENGLISH))
        .isInstanceOf(LabNotFoundException.class);
  }

  @Test
  void labDetail_readmeFallsBackToEnglish() {
    assertThat(engine.lab(LAB, Locale.forLanguageTag("uz")).readme()).isEqualTo("# Salom\n");
    assertThat(engine.lab(LAB, Locale.GERMAN).readme()).isEqualTo("# Say hello\n");
    assertThat(engine.lab(LAB, Locale.ENGLISH).hintCount()).isEqualTo(1);
  }

  @Test
  void labDetail_tutorialIsOptional_andLocalized() {
    // Lint requires TUTORIAL.md, but the engine still copes without it (Practice only).
    content.delete("labs/01-foundation/1.1-hello/TUTORIAL.md");
    assertThat(engine.lab(LAB, Locale.ENGLISH).tutorial()).isNull();

    content.write("labs/01-foundation/1.1-hello/TUTORIAL.md", "## Learn\n");
    content.write("labs/01-foundation/1.1-hello/TUTORIAL.uz.md", "## O'rganing\n");

    assertThat(engine.lab(LAB, Locale.ENGLISH).tutorial()).isEqualTo("## Learn\n");
    assertThat(engine.lab(LAB, Locale.forLanguageTag("uz")).tutorial()).isEqualTo("## O'rganing\n");
  }

  @Test
  void course_showsProgress() {
    progress.markStarted(LAB);

    assertThat(engine.course().modules().getFirst().labs().getFirst().status())
        .isEqualTo(LabStatus.IN_PROGRESS);
  }

  @Test
  void unknownOrHostileLabId_isNotFound() {
    assertThatThrownBy(() -> engine.start("9.9-nope")).isInstanceOf(LabNotFoundException.class);
    assertThatThrownBy(() -> engine.check("../../etc"))
        .isInstanceOf(LabNotFoundException.class)
        .hasMessageNotContaining("etc");
  }

  @Test
  void stopAll_stopsRunningVms() {
    vms.with("lab1", VmState.RUNNING).with("lab2", VmState.STOPPED);

    Job done = run(engine.stopAll());

    assertThat(vms.ops).containsExactly("stop lab1");
    assertThat(done.message()).isEqualTo("Stopped 1 VM(s).");
  }

  @Test
  void deleteAllVms_deletesAndForgetsHostKeys() {
    vms.with("lab1", VmState.RUNNING).with("lab2", VmState.STOPPED);

    Job done = run(engine.deleteAllVms());

    assertThat(vms.vms).isEmpty();
    assertThat(forgotten).containsExactly("lab1", "lab2");
    assertThat(done.message()).startsWith("Deleted 2 VM(s)");
  }

  @Test
  void openShell_requiresRunningVm() {
    assertThatThrownBy(() -> engine.openShell("lab1", ShellSize.DEFAULT, null))
        .isInstanceOf(LabFailedException.class);
    assertThatThrownBy(() -> engine.openShell("lab1;x", ShellSize.DEFAULT, null))
        .isInstanceOf(IllegalArgumentException.class);
  }
}
