// devlab UI glue: job log streaming (SSE) and the xterm.js terminal. No build step (project.md rule 3).
(function () {
  "use strict";

  // ---------------------------------------------------------------- jobs
  function setJobButtons(disabled) {
    document.querySelectorAll(".job-btn").forEach(function (b) { b.disabled = disabled; });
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

  function terminalEl() { return document.getElementById("terminal"); }

  function connect(vm) {
    var el = terminalEl();
    if (!el || !window.Terminal) return;
    disconnect();
    currentVm = vm;
    el.textContent = "";
    term = new window.Terminal({ cursorBlink: true, fontSize: 14, convertEol: false,
      fontFamily: 'ui-monospace, "Cascadia Mono", Consolas, monospace', theme: { background: "#0d1117" } });
    fit = new window.FitAddon.FitAddon();
    term.loadAddon(fit);
    term.open(el);
    fit.fit();
    var proto = location.protocol === "https:" ? "wss:" : "ws:";
    var url = proto + "//" + location.host + "/ws/terminal?vm=" + encodeURIComponent(vm) +
      "&cols=" + term.cols + "&rows=" + term.rows;
    socket = new WebSocket(url);
    socket.binaryType = "arraybuffer";
    var encoder = new TextEncoder();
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

  document.addEventListener("DOMContentLoaded", function () {
    scanPanels(document);
    initTerminal();
    document.body.addEventListener("htmx:afterSwap", function (e) { scanPanels(e.target); });
    // A 409 (another job running) still carries a useful fragment: show it.
    document.body.addEventListener("htmx:beforeSwap", function (e) {
      if (e.detail.xhr.status === 409 || e.detail.xhr.status === 400 || e.detail.xhr.status === 404) {
        e.detail.shouldSwap = true;
        e.detail.isError = false;
      }
    });
  });
})();
