(() => {
  "use strict";
  document.documentElement.classList.add("js");

  const $ = (id) => document.getElementById(id);
  const reduced = matchMedia("(prefers-reduced-motion: reduce)");
  const MOVING = "51, 133, 237", STILL = "41, 184, 153";
  const LIMIT = 0.008, CALM = 2, HISTORY = 20;

  // ---- Simulated sensor, with the app's rule: moving at once, still after a calm spell.
  let energy = 0, level = 0, phase = 0, clock = 0, lastLoud = -Infinity, since = 0;
  let state = "still", shakeUntil = 0, nextSample = 0;
  const lean = { x: 0, y: 0, tx: 0, ty: 0 };
  const history = [];

  const stage = $("stage");
  let pointer = null;
  stage.addEventListener("pointermove", (e) => {
    const box = stage.getBoundingClientRect();
    if (pointer) energy = Math.min(1, energy + Math.hypot(e.clientX - pointer.x, e.clientY - pointer.y) / 420);
    pointer = { x: e.clientX, y: e.clientY };
    lean.tx = (e.clientX - box.left) / box.width - 0.5;
    lean.ty = (e.clientY - box.top) / box.height - 0.5;
  });
  stage.addEventListener("pointerleave", () => { pointer = null; lean.tx = lean.ty = 0; });
  $("shake").addEventListener("click", () => { shakeUntil = clock + 1.6; });

  function simulate(dt) {
    clock += dt;
    if (clock < shakeUntil) {
      energy = Math.min(1, energy + dt * 5);
      lean.tx = Math.sin(clock * 17) * 0.3;
      lean.ty = Math.cos(clock * 23) * 0.2;
    } else if (!pointer) {
      lean.tx = lean.ty = 0;
    }
    energy *= Math.exp(-dt * 2.6);
    level += (energy - level) * Math.min(1, dt * 5);
    phase += dt * (0.7 + level * 5);
    lean.x += (lean.tx - lean.x) * Math.min(1, dt * 7);
    lean.y += (lean.ty - lean.y) * Math.min(1, dt * 7);

    const value = 0.0012 + Math.random() * 0.0008 + energy * 0.07 * (0.75 + Math.random() * 0.5);
    if (value > LIMIT) lastLoud = clock;
    const next = clock - lastLoud < CALM ? "moving" : "still";
    if (next !== state) {
      state = next;
      since = clock;
      document.body.dataset.state = state;
      const title = $("state");
      title.textContent = state === "moving" ? "Moving" : "Still";
      title.classList.remove("swap");
      void title.offsetWidth;            // restarts the animation
      title.classList.add("swap");
    }
    if (clock >= nextSample) {
      nextSample = clock + 0.1;
      history.push({ t: clock, v: value });
      while (history.length && clock - history[0].t > HISTORY + 1) history.shift();
      $("accel").textContent = `${value.toFixed(4)} g  (limit ${LIMIT.toFixed(4)})`;
      $("since").textContent = `for ${Math.floor(clock - since)}s`;
      $("tilt").textContent = `tilt ${Math.round(Math.hypot(lean.x, lean.y) * 14)}°`;
    }
  }

  // ---- Drawing
  function prepare(canvas) {
    const ratio = Math.min(2, window.devicePixelRatio || 1);
    const w = canvas.clientWidth, h = canvas.clientHeight;
    if (canvas.width !== Math.round(w * ratio) || canvas.height !== Math.round(h * ratio)) {
      canvas.width = Math.round(w * ratio);
      canvas.height = Math.round(h * ratio);
    }
    const c = canvas.getContext("2d");
    c.setTransform(ratio, 0, 0, ratio, 0, 0);
    c.clearRect(0, 0, w, h);
    return [c, w, h];
  }

  let tint = [41, 184, 153];
  function drawOrb(dt) {
    const [c, w, h] = prepare($("orb"));
    const target = (state === "moving" ? MOVING : STILL).split(",").map(Number);
    tint = tint.map((v, i) => v + (target[i] - v) * Math.min(1, dt * 5));
    const rgb = tint.map(Math.round).join(",");
    const x = w / 2, y = h / 2, base = Math.min(w, h) * 0.3;
    const breath = Math.sin(clock * 1.4) * 0.025 * (1 - level);

    for (let ring = 0; ring < 3; ring++) {
      const p = (phase * 0.18 + ring / 3) % 1;
      c.beginPath();
      c.arc(x, y, base * (1.05 + p * 0.6), 0, Math.PI * 2);
      c.strokeStyle = `rgba(${rgb},${(1 - p) * 0.35 * level})`;
      c.lineWidth = 1;
      c.stroke();
    }
    for (let layer = 0; layer < 3; layer++) {
      const shift = phase + layer * 2.1;
      const radius = base * (1 + breath - layer * 0.09);
      const wobble = 0.008 + level * 0.12;
      c.beginPath();
      for (let i = 0; i <= 120; i++) {
        const a = (i / 120) * Math.PI * 2;
        const ripple = Math.sin(a * 3 + shift * 1.7) * 0.5 + Math.sin(a * 5 - shift * 2.3) * 0.3 + Math.sin(a * 2 + shift) * 0.2;
        const r = radius * (1 + ripple * wobble);
        c[i ? "lineTo" : "moveTo"](x + Math.cos(a) * r, y + Math.sin(a) * r);
      }
      c.closePath();
      c.fillStyle = `rgba(${rgb},${0.1 + layer * 0.07})`;
      c.fill();
      if (layer === 0) {
        c.strokeStyle = `rgba(${rgb},.55)`;
        c.lineWidth = 1.2;
        c.stroke();
      }
    }
    c.beginPath();
    c.arc(x, y, 13, 0, Math.PI * 2);
    c.strokeStyle = "rgba(128,128,128,.35)";
    c.lineWidth = 1;
    c.stroke();
    c.beginPath();
    c.arc(x + lean.x * 70, y + lean.y * 70, 7, 0, Math.PI * 2);
    c.fillStyle = `rgb(${rgb})`;
    c.shadowColor = `rgba(${rgb},.8)`;
    c.shadowBlur = 16;
    c.fill();
    c.shadowBlur = 0;
  }

  function drawWave() {
    const [c, w, h] = prepare($("wave"));
    const top = Math.max(LIMIT * 2.5, ...history.map((p) => p.v));
    const y = (v) => h - 2 - (v / top) * (h - 6);
    c.setLineDash([3, 4]);
    c.strokeStyle = "rgba(128,128,128,.55)";
    c.lineWidth = 1;
    c.beginPath();
    c.moveTo(0, y(LIMIT));
    c.lineTo(w, y(LIMIT));
    c.stroke();
    c.setLineDash([]);
    if (history.length < 2) return;
    const points = history.map((p) => [w * (1 - (clock - 0.1 - p.t) / HISTORY), y(p.v)]);
    const trace = () => {
      c.beginPath();
      c.moveTo(...points[0]);
      for (let i = 1; i < points.length; i++) {
        const [ax, ay] = points[i - 1], [bx, by] = points[i], mid = (ax + bx) / 2;
        c.bezierCurveTo(mid, ay, mid, by, bx, by);
      }
    };
    trace();
    c.lineTo(points[points.length - 1][0], h);
    c.lineTo(points[0][0], h);
    const fill = c.createLinearGradient(0, 0, 0, h);
    fill.addColorStop(0, `rgba(${MOVING},.25)`);
    fill.addColorStop(1, `rgba(${MOVING},0)`);
    c.fillStyle = fill;
    c.fill();
    trace();
    c.strokeStyle = `rgb(${MOVING})`;
    c.lineWidth = 2;
    c.lineJoin = c.lineCap = "round";
    c.stroke();
  }

  // Start with a filled chart, so it does not look broken in the first seconds.
  for (let i = HISTORY * 10; i > 0; i--) history.push({ t: -i / 10, v: 0.0012 + Math.random() * 0.0008 });

  // Animate only while the demo is on screen.
  let visible = true, frame = null, last = null;
  function tick(now) {
    const dt = last === null ? 0.016 : Math.min(0.05, (now - last) / 1000);
    last = now;
    simulate(dt);
    drawOrb(dt);
    drawWave();
    frame = visible ? requestAnimationFrame(tick) : null;
  }
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    if (visible && frame === null) { last = null; frame = requestAnimationFrame(tick); }
  }).observe(document.querySelector(".live"));
  frame = requestAnimationFrame(tick);

  // A first nudge shows what the shape does.
  if (!reduced.matches) setTimeout(() => { shakeUntil = clock + 1.2; }, 1400);

  // ---- Sliding pill behind the selected tab
  function place(group) {
    const on = group.querySelector('.on, [aria-selected="true"]');
    const pill = group.querySelector(".pill");
    if (!on) return;
    pill.style.width = `${on.offsetWidth}px`;
    pill.style.transform = `translateX(${on.offsetLeft}px)`;
  }
  const nav = document.querySelector("header .pills");
  const links = [...nav.querySelectorAll("a")];
  function spy() {
    const atEnd = innerHeight + scrollY >= document.documentElement.scrollHeight - 4;
    let current = links[0];
    for (const link of links) {
      if (document.querySelector(link.hash).getBoundingClientRect().top < innerHeight * 0.45) current = link;
    }
    if (atEnd) current = links[links.length - 1];
    if (current.classList.contains("on")) return;
    links.forEach((l) => {
      l.classList.toggle("on", l === current);
      if (l === current) l.setAttribute("aria-current", "true"); else l.removeAttribute("aria-current");
    });
    place(nav);
  }
  addEventListener("scroll", spy, { passive: true });

  // ---- Screenshot tabs
  const shots = document.querySelector(".shots");
  const tabs = [...shots.querySelectorAll("button")];
  const image = $("shotImage");
  let swap = 0;
  tabs.forEach((t) => { new Image().src = `screenshots/${t.dataset.shot}.png`; });
  function select(tab) {
    tabs.forEach((t) => { t.setAttribute("aria-selected", String(t === tab)); t.tabIndex = t === tab ? 0 : -1; });
    place(shots);
    image.classList.add("out");
    clearTimeout(swap);
    swap = setTimeout(() => {
      const { shot, w, h, text } = tab.dataset;
      image.src = `screenshots/${shot}.png`;
      image.width = w;
      image.height = h;
      image.style.setProperty("--w", `${w}px`);   // the files are twice this size, for Retina
      image.alt = text;
      $("shotText").textContent = text;
      image.decode().catch(() => {}).then(() => image.classList.remove("out"));
    }, reduced.matches ? 0 : 180);
  }
  tabs.forEach((tab, i) => {
    tab.addEventListener("click", () => select(tab));
    tab.addEventListener("keydown", (e) => {
      const step = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
      if (!step) return;
      e.preventDefault();
      const next = tabs[(i + step + tabs.length) % tabs.length];
      next.focus();
      select(next);
    });
  });

  // ---- Knock pad: 2 or 3 taps, close together, with quiet before and after
  const pad = $("pad"), padText = $("padText");
  let taps = 0, lastTap = -Infinity, clean = true, pending = 0, reset = 0;
  function knock() {
    const now = performance.now() / 1000;
    pad.classList.add("hit");
    setTimeout(() => pad.classList.remove("hit"), 90);
    pad.classList.remove("done");
    clearTimeout(pending);
    clearTimeout(reset);
    if (taps === 0) clean = now - lastTap >= 0.7;
    else if (now - lastTap < 0.12) clean = false;
    taps += 1;
    lastTap = now;
    padText.textContent = "●".repeat(Math.min(taps, 6));
    pending = setTimeout(() => {
      if (clean && taps === 2) { padText.textContent = "Double knock ✓"; pad.classList.add("done"); }
      else if (clean && taps === 3) { padText.textContent = "Triple knock ✓"; pad.classList.add("done"); }
      else if (taps === 1) padText.textContent = "One is not enough";
      else padText.textContent = "Ignored, like typing";
      taps = 0;
      reset = setTimeout(() => { padText.textContent = "Knock here"; pad.classList.remove("done"); }, 2200);
    }, 600);
  }
  pad.addEventListener("pointerdown", (e) => { if (e.button === 0) knock(); });
  pad.addEventListener("keydown", (e) => {
    if ((e.key === "Enter" || e.key === " ") && !e.repeat) { e.preventDefault(); knock(); }
  });

  // ---- Copy the install commands
  $("copy").addEventListener("click", async (e) => {
    const button = e.currentTarget;
    try {
      await navigator.clipboard.writeText($("commands").textContent + "\n");
      button.textContent = "Copied ✓";
    } catch {
      getSelection().selectAllChildren($("commands"));
      button.textContent = "Press ⌘C";
    }
    setTimeout(() => { button.textContent = "Copy"; }, 1800);
  });

  // ---- Reveal on scroll
  const reveal = new IntersectionObserver((entries) => {
    entries.filter((e) => e.isIntersecting).forEach((e, i) => {
      e.target.style.setProperty("--delay", `${i * 0.06}s`);
      e.target.classList.add("shown");
      reveal.unobserve(e.target);
    });
  }, { threshold: 0.08 });
  document.querySelectorAll(".appear").forEach((el) => reveal.observe(el));

  function layout() { place(nav); place(shots); }
  addEventListener("resize", layout);
  addEventListener("load", layout);
  spy();
  layout();
})();
