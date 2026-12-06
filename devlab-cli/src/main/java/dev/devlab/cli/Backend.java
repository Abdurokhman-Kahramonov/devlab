package dev.devlab.cli;

import dev.devlab.core.instance.Browser;
import dev.devlab.core.instance.RunningInstance.Instance;
import java.io.PrintWriter;
import java.net.URI;
import java.util.Optional;

/** How commands reach the app; tests replace it with a fake server. */
interface Backend {

  /** A client for the running app, started first if needed (without opening a browser). */
  ApiClient connect(PrintWriter err);

  /** Opens the UI in the browser, starting the app first if needed. */
  void openUi(PrintWriter out, PrintWriter err);

  /** A client for the running app, without starting one. */
  Optional<ApiClient> ifRunning();

  static Backend real() {
    AppLauncher launcher = AppLauncher.fromEnvironment();
    return new Backend() {
      @Override
      public ApiClient connect(PrintWriter err) {
        return new ApiClient(launcher.ensureRunning(err));
      }

      @Override
      public Optional<ApiClient> ifRunning() {
        return launcher.running().map(ApiClient::new);
      }

      @Override
      public void openUi(PrintWriter out, PrintWriter err) {
        // The CLI opens the browser itself, so the login URL is printed only to this terminal.
        Instance instance = launcher.ensureRunning(err);
        Optional<URI> login = instance.loginUri();
        if (login.isEmpty()) {
          throw new CliException("devlab is running but did not answer. Try again in a moment.");
        }
        Browser.open(login.get());
      }
    };
  }
}
