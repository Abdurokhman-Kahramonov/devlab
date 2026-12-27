// devlab UI glue: job log streaming (SSE) and the xterm.js terminal. No build step (project.md rule 3).
(function () {
  "use strict";

  // ---------------------------------------------------------------- jobs
  var machineBefore = null;

  /** Shows "working…" in the top bar's machine status while a job runs; afterwards the state again. */
  function setMachineBusy(busy) {
    var state = document.querySelector(".machine-state");
    if (!state) return;
    var text = state.querySelector(".machine-text");
    if (busy) {
      if (!machineBefore) machineBefore = { cls: state.className, text: text.textContent };
      state.hidden = false;
      state.className = "machine-state busy";
      text.textContent = state.dataset.busy;
    } else if (machineBefore && machineBefore.cls.indexOf("busy") < 0) {
      var selected = document.querySelector(".vm-tab.active");
      if (selected) { state.className = "machine-state"; showVmState(selected); }
      else { state.className = machineBefore.cls; text.textContent = machineBefore.text; }
      machineBefore = null;
    } else {
      state.hidden = true; // loaded mid-job: the real state is only known after a reload
    }
  }

  function setJobButtons(disabled) {
    document.querySelectorAll(".job-btn").forEach(function (b) { b.disabled = disabled; });
    setMachineBusy(disabled);
  }

  function attachLogPanel(panel) {
    if (panel.dataset.attached) return;
    panel.dataset.attached = "1";
    var id = panel.dataset.jobId;
    var log = panel.querySelector(".log");
    var status = panel.querySelector(".job-status");
    var message = panel.querySelector(".job-message");
    setJobButtons(true);
    var source = new EventSource("/jobs/" + encodeURIComponent(id) + "/events");
    // After a dropped connection the browser opens the stream again, and all lines come again.
    source.onopen = function () { log.textContent = ""; };
    source.addEventListener("log", function (e) {
      // textContent, never innerHTML: log lines come from VMs and scripts.
      log.appendChild(document.createTextNode(e.data + "\n"));
      log.scrollTop = log.scrollHeight;
    });
    source.addEventListener("done", function (e) {
      source.close();
      var d = JSON.parse(e.data);
      panel.classList.add(d.status === "SUCCEEDED" ? "succeeded" : "failed");
      status.textContent = d.status === "SUCCEEDED" ? panel.dataset.ok : panel.dataset.failed;
      message.textContent = d.message || "";
      setJobButtons(false);
      document.dispatchEvent(new CustomEvent("devlab:job-done", { detail: { type: panel.dataset.jobType, status: d.status } }));
    });
    source.onerror = function () {
      // The server ends the stream after "done"; anything else is a dropped connection.
      if (source.readyState === EventSource.CLOSED) setJobButtons(false);
    };
  }

  function scanPanels(root) {
    root.querySelectorAll(".log-panel[data-job-id]").forEach(attachLogPanel);
  }

  // ---------------------------------------------------------------- terminal
  var term = null;
  var fit = null;
  var socket = null;
  var currentVm = null;
  var generation = 0; // bumped by every connect/disconnect; a pending open checks it
  var encoder = new TextEncoder();

  function terminalEl() { return document.getElementById("terminal"); }

  /**
   * xterm's colours from the colour theme. The terminal area is always dark (color-scheme: dark in
   * app.css), so each token is resolved there: a probe element takes the token as its colour and the
   * browser hands back the dark value of light-dark(). Red, yellow, green and magenta are the
   * theme's bad, warn, ok and accent; blue and cyan have no token and are fixed soft tones.
   */
  function terminalTheme(area) {
    function token(name, fallback) {
      var probe = document.createElement("span");
      probe.style.color = "var(" + name + ")";
      probe.hidden = true;
      area.appendChild(probe);
      var rgb = getComputedStyle(probe).color.match(/\d+(\.\d+)?/g);
      probe.remove();
      if (!rgb || rgb.length < 3 || rgb[3] === "0") return fallback;
      // xterm's theme takes hex colours; it ignores rgb() and falls back to black.
      return "#" + rgb.slice(0, 3).map(function (n) {
        return ("0" + Math.round(parseFloat(n)).toString(16)).slice(-2);
      }).join("");
    }
    var fg = token("--terminal-text", "#e9dde4");
    var red = token("--bad", "#ff9e7a"), green = token("--ok", "#8fe3b0");
    var yellow = token("--warn", "#f2cc7a"), magenta = token("--accent", "#ff8fb1");
    var faint = token("--text-faint", "#8c7690"), muted = token("--text-muted", "#c2aebb");
    return {
      background: token("--bg-terminal", "#1a101c"), foreground: fg, cursor: fg, cursorAccent: token("--bg-terminal", "#1a101c"),
      selectionBackground: token("--border", "#4a3550"),
      black: faint, red: red, green: green, yellow: yellow, blue: "#9cb8ff", magenta: magenta, cyan: "#8fdde3", white: fg,
      brightBlack: muted, brightRed: red, brightGreen: green, brightYellow: yellow, brightBlue: "#b8ccff",
      brightMagenta: magenta, brightCyan: "#aee8ec", brightWhite: "#ffffff"
    };
  }

  /** Waits (briefly) for Geist Mono, so xterm measures its cells with the real font. */
  function monoFontReady() {
    if (!document.fonts || !document.fonts.load) return Promise.resolve();
    var timeout = new Promise(function (resolve) { setTimeout(resolve, 1500); });
    return Promise.race([document.fonts.load('15px "Geist Mono"'), timeout]).catch(function () {});
  }

  /** Types a command into the open terminal and presses Enter; false when no terminal is open. */
  function typeIntoTerminal(command) {
    if (!socket || socket.readyState !== WebSocket.OPEN) return false;
    socket.send(encoder.encode(command + "\r"));
    if (term) term.focus();
    return true;
  }

  function connect(vm) {
    var el = terminalEl();
    if (!el || !window.Terminal) return;
    disconnect();
    currentVm = vm;
    var mine = generation;
    monoFontReady().then(function () { if (mine === generation) open(el, vm); });
  }

  function open(el, vm) {
    disconnect();
    var hint = document.querySelector(".terminal-hint");
    if (hint) hint.hidden = true;
    el.textContent = "";
    term = new window.Terminal({ cursorBlink: true, fontSize: 15, lineHeight: 1.65, convertEol: false,
      fontFamily: '"Geist Mono", Menlo, Consolas, monospace', theme: terminalTheme(el.parentElement) });
    fit = new window.FitAddon.FitAddon();
    term.loadAddon(fit);
    term.open(el);
    fit.fit();
    var proto = location.protocol === "https:" ? "wss:" : "ws:";
    var url = proto + "//" + location.host + "/ws/terminal?vm=" + encodeURIComponent(vm) +
      "&cols=" + term.cols + "&rows=" + term.rows;
    socket = new WebSocket(url);
    socket.binaryType = "arraybuffer";
    socket.onopen = function () { setEnded(false); term.focus(); };
    socket.onmessage = function (e) {
      term.write(typeof e.data === "string" ? e.data : new Uint8Array(e.data));
    };
    socket.onclose = function () { setEnded(true); };
    term.onData(function (data) {
      if (socket && socket.readyState === WebSocket.OPEN) socket.send(encoder.encode(data));
    });
    term.onResize(function (size) {
      if (socket && socket.readyState === WebSocket.OPEN) {
        socket.send(JSON.stringify({ type: "resize", cols: size.cols, rows: size.rows }));
      }
    });
  }

  function disconnect() {
    generation++;
    if (socket) { socket.onclose = null; socket.close(); socket = null; }
    if (term) { term.dispose(); term = null; fit = null; }
  }

  function setEnded(ended) {
    var s = document.querySelector(".terminal-status");
    if (s) s.hidden = !ended;
  }

  /** Two-VM labs: the switch in the top bar picks the terminal, and the status shows that VM. */
  function showVmState(tab) {
    var state = document.querySelector(".machine-state");
    if (!state || state.classList.contains("busy")) return;
    var up = tab.dataset.running === "true";
    state.className = "machine-state " + (up ? "up" : "down");
    state.querySelector(".machine-text").textContent =
      tab.dataset.vm + " " + (up ? (tab.dataset.ip || "") : state.dataset.stopped);
  }

  function selectVm(tab) {
    // The VM already on screen: keep its shell (a running top, say) instead of reconnecting.
    if (tab.classList.contains("active") && socket && currentVm === tab.dataset.vm) return;
    document.querySelectorAll(".vm-tab").forEach(function (t) {
      t.classList.toggle("active", t === tab);
      t.setAttribute("aria-pressed", t === tab ? "true" : "false");
    });
    showVmState(tab);
    if (tab.dataset.running === "true") { connect(tab.dataset.vm); return; }
    disconnect();
    currentVm = null;
    terminalEl().textContent = "";
    setEnded(false);
    var hint = document.querySelector(".terminal-hint");
    if (hint) hint.hidden = false;
  }

  function initTerminal() {
    var el = terminalEl();
    var state = document.querySelector(".machine-state");
    if (!el || !state) return;
    var tabs = document.querySelectorAll(".vm-tab");
    tabs.forEach(function (t) { t.addEventListener("click", function () { selectVm(t); }); });
    // One VM: the status was written by the server; the terminal opens when it runs.
    if (!tabs.length) {
      if (state.dataset.running === "true") connect(state.dataset.vm);
    } else {
      var active = document.querySelector(".vm-tab.active") || tabs[0];
      if (active.dataset.running === "true") connect(active.dataset.vm);
    }
    var reconnect = document.querySelector("[data-reconnect]");
    if (reconnect) reconnect.addEventListener("click", function () { if (currentVm) connect(currentVm); });
    // The terminal fills whatever room the layout gives it (window size, wrapping top bar).
    if (window.ResizeObserver) new ResizeObserver(function () { if (fit) fit.fit(); }).observe(el);
    else window.addEventListener("resize", function () { if (fit) fit.fit(); });
    // After Start/Reset the VMs are (re)created: reload to pick up running state, IPs and links.
    document.addEventListener("devlab:job-done", function (e) {
      if (e.detail.status === "SUCCEEDED" && (e.detail.type === "START" || e.detail.type === "RESET")) {
        location.reload();
      }
    });
  }

  // ---------------------------------------------------------------- tutorial (Learn / Practice)
  // Tab and step are remembered per lab in localStorage, so a reload (after Start) keeps the place.
  function remember(key, value) {
    try { localStorage.setItem(key, value); } catch (e) { /* storage off: just don't remember */ }
  }

  function recall(key) {
    try { return localStorage.getItem(key); } catch (e) { return null; }
  }

  function initTutorial() {
    var learn = document.getElementById("learn");
    var lesson = document.querySelector(".lesson[data-lab-id]");
    if (!learn || !lesson) return;
    var key = "devlab:" + lesson.dataset.labId + ":";
    var tabs = document.querySelectorAll(".lesson-tab");
    var steps = learn.querySelectorAll(".tutorial-step");
    // The step count (panel header) and Back / Next (panel footer) belong to Learn only.
    var labels = document.querySelectorAll("[data-step-label]");
    var foot = document.querySelector(".panel-foot");
    var back = foot.querySelector("[data-step-back]");
    var next = foot.querySelector("[data-step-next]");
    var toPractice = foot.querySelector("[data-to-practice]");
    var learnTab = document.querySelector(".lesson-tab[data-tab=learn]");
    var pane = document.querySelector(".panel-body");
    var current = 0;

    // Back to the top of the lesson. Under ~1000px the panel doesn't scroll, the page does.
    function toTop() {
      if (pane.scrollHeight > pane.clientHeight) { pane.scrollTop = 0; return; }
      var panel = pane.closest(".lesson-panel");
      var rect = panel.getBoundingClientRect();
      if (rect.top < 0) panel.scrollIntoView({ block: "start" });
    }

    function showTab(name, save) {
      tabs.forEach(function (t) {
        var on = t.dataset.tab === name;
        t.classList.toggle("active", on);
        t.setAttribute("aria-selected", on ? "true" : "false");
        document.getElementById(t.dataset.tab).hidden = !on;
      });
      foot.hidden = name !== "learn";
      labels.forEach(function (l, n) { l.hidden = name !== "learn" || n !== current; });
      if (save) remember(key + "tab", name);
    }

    function showStep(i, scroll) {
      current = Math.max(0, Math.min(steps.length - 1, i));
      steps.forEach(function (s, n) { s.hidden = n !== current; });
      labels.forEach(function (l, n) { l.hidden = learn.hidden || n !== current; });
      var last = current === steps.length - 1;
      back.disabled = current === 0;
      next.hidden = last;
      toPractice.hidden = !last;
      // Reaching the last step counts as "read": the Learn tab gets its check mark.
      if (last && !learn.hidden) { remember(key + "learned", "1"); learnTab.classList.add("done"); }
      remember(key + "step", String(current));
      if (scroll) toTop();
    }

    tabs.forEach(function (t) {
      t.addEventListener("click", function () { showTab(t.dataset.tab, true); });
    });
    back.addEventListener("click", function () { showStep(current - 1, true); });
    next.addEventListener("click", function () { showStep(current + 1, true); });
    toPractice.addEventListener("click", function () { showTab("practice", true); toTop(); });
    // A small heading on every quiz (the renderer only knows the question itself).
    learn.querySelectorAll(".quiz").forEach(function (q, n) {
      var label = document.createElement("p");
      label.className = "quiz-label";
      label.id = "quiz-label-" + n;
      q.setAttribute("aria-labelledby", label.id);
      label.textContent = learn.dataset.quizLabel;
      q.insertBefore(label, q.firstChild);
    });
    if (recall(key + "learned") === "1") learnTab.classList.add("done");

    learn.addEventListener("click", function (e) {
      var run = e.target.closest(".run-btn");
      if (run) {
        var note = run.parentElement.querySelector(".run-note");
        var sent = typeIntoTerminal(run.dataset.run);
        // VMs up but no session (the learner typed exit, or it dropped): Reconnect, not Start.
        var vmUp = document.querySelector(".machine-state.up");
        note.textContent = sent ? learn.dataset.ran : (vmUp ? learn.dataset.reconnect : learn.dataset.startFirst);
        run.classList.toggle("ran", sent);
        return;
      }
      var option = e.target.closest(".quiz-option");
      if (option) answer(option);
    });

    function answer(option) {
      var quiz = option.closest(".quiz");
      if (quiz.classList.contains("solved")) return;
      var feedback = quiz.querySelector(".quiz-feedback");
      if (option.dataset.correct === "true") {
        option.classList.add("right");
        quiz.classList.add("solved");
        feedback.textContent = learn.dataset.right;
        var why = quiz.querySelector(".quiz-why");
        if (why) why.hidden = false;
      } else {
        option.classList.add("wrong");
        option.disabled = true;
        feedback.textContent = learn.dataset.wrong;
      }
    }

    // Check results appear on Practice: show it when Check is clicked from Learn.
    var check = document.querySelector("[data-check]");
    if (check) check.addEventListener("click", function () { showTab("practice", true); });

    // Saved even when it's the server's default: Start reloads the page and the started lab would
    // otherwise jump to Practice in the middle of the tutorial.
    // ?tab=learn (the course page's "Review lesson") wins over the saved tab, and is saved.
    var asked = new URLSearchParams(location.search).get("tab");
    var savedTab = asked === "learn" || asked === "practice" ? asked : recall(key + "tab");
    // Used once: Start and Reset reload the page, which must keep the tab the learner is on now.
    if (asked) history.replaceState(null, "", location.pathname + location.hash);
    var activeTab = document.querySelector(".lesson-tab.active").dataset.tab;
    showTab(savedTab === "learn" || savedTab === "practice" ? savedTab : activeTab, true);
    showStep(parseInt(recall(key + "step"), 10) || 0, false);
  }

  /**
   * Settings save as soon as an option is clicked. Theme and light/dark show at once (the
   * attributes on <html> drive the stylesheet) and are saved in the background; a language change
   * reloads the page, because every text changes. Without JavaScript the Save button still works.
   */
  function initSettingsAutosave() {
    var form = document.querySelector("form[data-autosave]");
    var status = form && form.querySelector("[data-save-status]");
    if (!form || !status) return;
    var button = form.querySelector("[data-save]");
    if (button) button.parentElement.hidden = true;
    // Saves go one at a time and each reads the form when it is sent, so the last one always
    // carries the choices on screen (two parallel requests could reach the server in any order).
    var queue = Promise.resolve();
    var waiting = 0;

    function send() {
      // The POST answers with a redirect to GET /settings?saved (200); every rejection (token,
      // Origin, bad value, disk error) is a 4xx/5xx, so r.ok means it was saved.
      return fetch(form.action, {
        method: "POST", body: new URLSearchParams(new FormData(form)), credentials: "same-origin"
      }).then(function (r) { return r.ok; }, function () { return false; })
        .then(function (ok) {
          waiting--;
          if (waiting > 0) return; // a newer save is queued; it reports instead
          status.textContent = ok ? form.dataset.saved : form.dataset.failed;
          status.classList.toggle("failed", !ok);
        });
    }

    form.addEventListener("change", function (e) {
      var input = e.target;
      if (input.name === "theme") document.documentElement.dataset.theme = input.value;
      if (input.name === "mode") document.documentElement.dataset.mode = input.value;
      status.textContent = "";
      if (input.name === "language") {
        // After any save still on its way, so that one cannot overwrite the new language.
        queue = queue.then(function () { form.submit(); });
        return;
      }
      waiting++;
      queue = queue.then(send);
    });
  }

  // ---------------------------------------------------------------- course page
  // The hero names where the learner is in the lesson, from the progress the lab view saves in
  // this browser (see initTutorial); the server can't know it.
  function initHero() {
    var hero = document.querySelector("[data-hero]");
    if (!hero || hero.dataset.steps === "0") return;
    var key = "devlab:" + hero.dataset.labId + ":";
    var lesson = hero.querySelector("[data-hero-lesson]");
    var button = hero.querySelector("[data-hero-btn]");
    var link = hero.querySelector("[data-hero-link]");
    var total = parseInt(hero.dataset.steps, 10);
    var step = Math.min(parseInt(recall(key + "step"), 10), total - 1); // the tutorial may have shrunk
    var learned = recall(key + "learned") === "1";
    if (learned || recall(key + "tab") === "practice") {
      // On Practice last time: go back there. Only say "read" when the last step was reached.
      lesson.textContent = learned ? hero.dataset.learned : "";
      button.textContent = hero.dataset.btnPractice;
      link.href = link.pathname + "?tab=practice";
    } else if (step > 0) {
      lesson.textContent = hero.dataset.onStep.replace("{n}", String(step + 1));
      button.textContent = hero.dataset.btnLesson;
    }
  }

  // "p" opens the hero lab, unless the learner is typing somewhere.
  function initHeroShortcut() {
    var link = document.querySelector("[data-hero-link]");
    if (!link) return;
    document.addEventListener("keydown", function (e) {
      if (e.key !== "p" && e.key !== "P") return;
      if (e.ctrlKey || e.metaKey || e.altKey || e.defaultPrevented || e.repeat) return;
      if (e.isComposing || e.keyCode === 229) return; // an input method is composing
      var t = e.target;
      if (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName)) return;
      e.preventDefault();
      link.click();
    });
  }

  // Course modules open and close (details/summary). The server opens the module of the lab to do
  // now; the learner's own open/close choice for the other modules is remembered in this browser.
  // The module of the lab to do now, and one linked to by #module-<id> (the lesson's breadcrumb),
  // always open, so the current lab is never hidden by an old choice. Only a click on the summary
  // (mouse or keyboard) is saved: toggles from the parser, find-in-page or this code are not.
  function initModules() {
    document.querySelectorAll("details.track[data-module]").forEach(function (track) {
      var key = "devlab:module:" + track.dataset.module;
      var saved = recall(key);
      if (saved === "open") track.open = true;
      if (saved === "closed") track.open = false;
      if (track.querySelector("[aria-current]") || location.hash === "#module-" + track.dataset.module) {
        track.open = true;
      }
      var byLearner = false;
      track.querySelector(":scope > summary").addEventListener("click", function () { byLearner = true; });
      track.addEventListener("toggle", function () {
        if (!byLearner) return;
        byLearner = false;
        remember(key, track.open ? "open" : "closed");
      });
    });
  }

  // Long tracks show their first five labs and a "{n} more labs" button. The list stays whole
  // when the current lab is further down, so it is never hidden.
  function initMoreLabs() {
    document.querySelectorAll("[data-more-labs]").forEach(function (more) {
      var rows = more.parentElement.querySelectorAll(".labs > li");
      var extra = Array.prototype.slice.call(rows, 5);
      if (extra.some(function (li) { return li.querySelector("[aria-current]"); })) return;
      extra.forEach(function (li) { li.hidden = true; });
      more.hidden = false;
      more.addEventListener("click", function () {
        extra.forEach(function (li) { li.hidden = false; });
        more.remove();
        extra[0].querySelector("a").focus();
      });
    });
  }

  // ---------------------------------------------------------------- resize (terminal | lesson)
  // The handle between the terminal and the lesson panel sets the panel's width. The width is
  // remembered for all labs; the terminal refits through its ResizeObserver.
  var PANEL_KEY = "devlab:panelWidth";
  var PANEL_MIN = 320;

  function initResize() {
    var handle = document.querySelector(".lab-resize");
    var main = document.querySelector(".lab-main");
    var panel = document.querySelector(".lesson-panel");
    if (!handle || !main || !panel) return;

    // Room for the panel: at least PANEL_MIN, at most 60% of the row (the terminal keeps the rest).
    function maxWidth() { return Math.max(PANEL_MIN, Math.round(main.clientWidth * 0.6)); }
    function clamp(w) { return Math.min(maxWidth(), Math.max(PANEL_MIN, Math.round(w))); }

    // The width the learner chose (null = the default, flexible one). What is shown is this,
    // clamped to the current window, so a window that shrinks and grows again gets it back.
    var wanted = parseInt(recall(PANEL_KEY), 10);
    if (!(wanted > 0)) wanted = null;

    function show(w) {
      if (w == null) {
        main.classList.remove("sized");
        main.style.removeProperty("--panel-width");
      } else {
        main.classList.add("sized");
        main.style.setProperty("--panel-width", clamp(w) + "px");
      }
      var now = Math.round(panel.getBoundingClientRect().width);
      handle.setAttribute("aria-valuemin", String(PANEL_MIN));
      handle.setAttribute("aria-valuemax", String(maxWidth()));
      handle.setAttribute("aria-valuenow", String(now));
    }

    function choose(w) {
      wanted = w == null ? null : clamp(w);
      if (wanted == null) {
        try { localStorage.removeItem(PANEL_KEY); } catch (e) { /* storage off */ }
      } else {
        remember(PANEL_KEY, String(wanted));
      }
      show(wanted);
    }

    show(wanted);

    var startX = 0, startW = 0, moved = false, frame = 0, lastX = 0;
    handle.addEventListener("pointerdown", function (e) {
      if (e.button !== 0 || !e.isPrimary) return;
      e.preventDefault();
      startX = lastX = e.clientX;
      startW = panel.getBoundingClientRect().width;
      moved = false;
      handle.setPointerCapture(e.pointerId);
      handle.classList.add("dragging");
      document.body.classList.add("resizing");
    });
    handle.addEventListener("pointermove", function (e) {
      if (!handle.hasPointerCapture(e.pointerId)) return;
      lastX = e.clientX;
      if (lastX !== startX) moved = true;
      // One layout per frame: each change refits the terminal and tells the VM its new size.
      if (!frame) {
        frame = requestAnimationFrame(function () {
          frame = 0;
          show(startW + (startX - lastX)); // dragging left widens the panel
        });
      }
    });
    // Up, cancel and any other loss of capture all end here.
    handle.addEventListener("lostpointercapture", function () {
      handle.classList.remove("dragging");
      document.body.classList.remove("resizing");
      if (frame) { cancelAnimationFrame(frame); frame = 0; }
      // A click without movement changes nothing (and doesn't pin the default width).
      if (moved) choose(startW + (startX - lastX));
      else show(wanted);
    });
    handle.addEventListener("pointercancel", function () { moved = false; });
    handle.addEventListener("dblclick", function () { choose(null); });

    // Splitter keys (WAI-ARIA): arrows move, Home/End go to the smallest/largest, Enter resets.
    handle.addEventListener("keydown", function (e) {
      if (e.ctrlKey || e.altKey || e.metaKey) return;
      var w = panel.getBoundingClientRect().width;
      var step = e.shiftKey ? 96 : 24;
      if (e.key === "ArrowLeft") choose(w + step);
      else if (e.key === "ArrowRight") choose(w - step);
      else if (e.key === "Home") choose(PANEL_MIN);
      else if (e.key === "End") choose(maxWidth());
      else if (e.key === "Enter") choose(null);
      else return;
      e.preventDefault();
    });

    window.addEventListener("resize", function () { show(wanted); });
  }

  document.addEventListener("DOMContentLoaded", function () {
    scanPanels(document);
    initTerminal();
    initResize();
    initTutorial();
    initSettingsAutosave();
    initHero();
    initHeroShortcut();
    initModules();
    initMoreLabs();
    document.body.addEventListener("htmx:afterSwap", function (e) { scanPanels(e.target); });
    // A 409 (another job running) still carries a useful fragment: show it.
    // (Not for the course hero's machine sentence: on any error it simply stays out.)
    document.body.addEventListener("htmx:beforeSwap", function (e) {
      if (e.detail.elt.closest("[data-hero]")) return;
      if (e.detail.xhr.status === 409 || e.detail.xhr.status === 400 || e.detail.xhr.status === 404) {
        e.detail.shouldSwap = true;
        e.detail.isError = false;
      }
    });
  });
})();
