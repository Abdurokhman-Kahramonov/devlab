// devlab UI glue: job log streaming (SSE) and the xterm.js terminal. No build step (project.md rule 3).
(function () {
  "use strict";

  // ---------------------------------------------------------------- jobs
  var machineBefore = null;

  /** Shows "Working..." on the state pill while a job runs; afterwards the page-load state again. */
  function setMachineBusy(busy) {
    var pill = document.querySelector(".machine-state");
    if (!pill) return;
    if (busy) {
      if (!machineBefore) machineBefore = { cls: pill.className, text: pill.textContent };
      pill.hidden = false;
      pill.className = "machine-state busy";
      pill.textContent = pill.dataset.busy;
    } else if (machineBefore && machineBefore.cls.indexOf("busy") < 0) {
      pill.className = machineBefore.cls;
      pill.textContent = machineBefore.text;
    } else {
      pill.hidden = true; // loaded mid-job: the real state is only known after a reload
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
  var encoder = new TextEncoder();

  function terminalEl() { return document.getElementById("terminal"); }

  /** Terminal colours come from the colour theme (plain hex tokens in app.css; always dark). */
  function terminalTheme() {
    var css = getComputedStyle(document.documentElement);
    var bg = css.getPropertyValue("--bg-terminal").trim() || "#1a101c";
    var fg = css.getPropertyValue("--terminal-text").trim() || "#e9dde4";
    return { background: bg, foreground: fg, cursor: fg };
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
    el.textContent = "";
    term = new window.Terminal({ cursorBlink: true, fontSize: 14, convertEol: false,
      fontFamily: 'ui-monospace, "Cascadia Mono", Consolas, monospace', theme: terminalTheme() });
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
    if (socket) { socket.onclose = null; socket.close(); socket = null; }
    if (term) { term.dispose(); term = null; fit = null; }
  }

  function setEnded(ended) {
    var s = document.querySelector(".terminal-status");
    if (s) s.hidden = !ended;
  }

  function selectTab(tab) {
    document.querySelectorAll(".terminal-tabs .tab").forEach(function (t) {
      t.classList.toggle("active", t === tab);
      t.setAttribute("aria-selected", t === tab ? "true" : "false");
    });
    if (tab.dataset.running === "true") connect(tab.dataset.vm);
  }

  function initTerminal() {
    var tabs = document.querySelectorAll(".terminal-tabs .tab");
    if (!tabs.length) return;
    tabs.forEach(function (t) { t.addEventListener("click", function () { selectTab(t); }); });
    var active = document.querySelector(".terminal-tabs .tab.active") || tabs[0];
    if (active.dataset.running === "true") connect(active.dataset.vm);
    var reconnect = document.querySelector("[data-reconnect]");
    if (reconnect) reconnect.addEventListener("click", function () { if (currentVm) connect(currentVm); });
    window.addEventListener("resize", function () { if (fit) fit.fit(); });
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
    var labels = learn.querySelectorAll("[data-step-label]");
    var back = learn.querySelector("[data-step-back]");
    var next = learn.querySelector("[data-step-next]");
    var toPractice = learn.querySelector("[data-to-practice]");
    var dots = learn.querySelectorAll(".step-dot");
    var learnTab = document.querySelector(".lesson-tab[data-tab=learn]");
    var pane = document.querySelector(".pane.left");
    var current = 0;

    function showTab(name, save) {
      tabs.forEach(function (t) {
        var on = t.dataset.tab === name;
        t.classList.toggle("active", on);
        t.setAttribute("aria-selected", on ? "true" : "false");
        document.getElementById(t.dataset.tab).hidden = !on;
      });
      if (save) remember(key + "tab", name);
    }

    function showStep(i, scroll) {
      current = Math.max(0, Math.min(steps.length - 1, i));
      steps.forEach(function (s, n) { s.hidden = n !== current; });
      labels.forEach(function (l, n) { l.hidden = n !== current; });
      var last = current === steps.length - 1;
      back.disabled = current === 0;
      next.hidden = last;
      toPractice.hidden = !last;
      dots.forEach(function (d, n) {
        d.classList.toggle("done", n < current);
        d.classList.toggle("current", n === current);
        if (n === current) d.setAttribute("aria-current", "step"); else d.removeAttribute("aria-current");
      });
      // Reaching the last step counts as "read": the Learn tab gets its check mark.
      if (last && !learn.hidden) { remember(key + "learned", "1"); learnTab.classList.add("done"); }
      remember(key + "step", String(current));
      if (scroll) pane.scrollTop = 0;
    }

    tabs.forEach(function (t) {
      t.addEventListener("click", function () { showTab(t.dataset.tab, true); });
    });
    back.addEventListener("click", function () { showStep(current - 1, true); });
    next.addEventListener("click", function () { showStep(current + 1, true); });
    toPractice.addEventListener("click", function () { showTab("practice", true); pane.scrollTop = 0; });
    dots.forEach(function (d) {
      d.addEventListener("click", function () { showStep(parseInt(d.dataset.goto, 10), true); });
    });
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
        var vmUp = document.querySelector(".terminal-tabs .tab.active[data-running=true]");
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

  // ---------------------------------------------------------------- pane divider
  // Drag (or arrow keys) to share the width between lesson and terminal; remembered for all labs.
  function initDivider() {
    var divider = document.querySelector(".divider");
    var lesson = document.querySelector(".lesson");
    if (!divider || !lesson) return;
    var pct = 45;

    function set(value, save) {
      if (!isFinite(value)) return;
      pct = Math.max(25, Math.min(70, value));
      lesson.style.setProperty("--left", pct + "%");
      divider.setAttribute("aria-valuenow", String(Math.round(pct)));
      if (save) { remember("devlab:split", String(pct)); if (fit) fit.fit(); }
    }

    divider.setAttribute("aria-valuemin", "25");
    divider.setAttribute("aria-valuemax", "70");
    set(parseFloat(recall("devlab:split")) || 45, false);
    divider.addEventListener("pointerdown", function (e) {
      if (e.button !== 0) return;
      divider.setPointerCapture(e.pointerId);
      lesson.classList.add("resizing");
    });
    divider.addEventListener("pointermove", function (e) {
      if (!divider.hasPointerCapture(e.pointerId)) return;
      var box = lesson.getBoundingClientRect();
      set((e.clientX - box.left) * 100 / box.width, false);
    });
    // Fires after pointerup and also when capture is lost (alt-tab, touch cancel): always clean up.
    divider.addEventListener("lostpointercapture", function () {
      lesson.classList.remove("resizing");
      set(pct, true);
    });
    divider.addEventListener("keydown", function (e) {
      if (e.key === "ArrowLeft") { set(pct - 2, true); e.preventDefault(); }
      if (e.key === "ArrowRight") { set(pct + 2, true); e.preventDefault(); }
      if (e.key === "Home") { set(25, true); e.preventDefault(); }
      if (e.key === "End") { set(70, true); e.preventDefault(); }
    });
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

  document.addEventListener("DOMContentLoaded", function () {
    scanPanels(document);
    initTerminal();
    initTutorial();
    initDivider();
    initSettingsAutosave();
    initHero();
    initHeroShortcut();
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
