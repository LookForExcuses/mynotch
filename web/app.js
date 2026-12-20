(() => {
  const TRACKS = [
    {
      title: "Emerald Rush",
      artist: "Jon Hopkins",
      player: "Spotify",
      tint: "#59d499",
      art: "linear-gradient(135deg, #59d499 0%, #14532d 58%, #07170e 100%)"
    },
    {
      title: "Starlight",
      artist: "Muse",
      player: "Apple Music",
      tint: "#57c1ff",
      art: "linear-gradient(135deg, #57c1ff 0%, #1d4ed8 58%, #0b132b 100%)"
    },
    {
      title: "Fake",
      artist: "Lo-Pro",
      player: "Spotify",
      tint: "#ff7a6b",
      art: "linear-gradient(135deg, #ff7a6b 0%, #8c1f12 58%, #180a0d 100%)"
    }
  ];

  const INSTALL_CMD = "curl -fsSL https://mynotch.vercel.app/install.sh | bash";
  const root = document.documentElement;
  const prefersReduced = Boolean(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);

  function trackEvent(name, data) {
    try {
      if (typeof window.va === "function") {
        window.va("event", data ? { name, data } : { name });
      }
    } catch (_) {}
  }

  document.querySelectorAll('a[href="/downloads/MyNotch.zip"]').forEach((link) => {
    link.addEventListener("click", () => trackEvent("download_macos_zip"));
  });

  // 1. Светлая / Тёмная тема + световые лучи Hero
  const raysCanvas = document.getElementById("hero-rays");
  const themeBtn = document.getElementById("theme-toggle");

  function drawHeroRays() {
    if (!raysCanvas) return;
    const ctx = raysCanvas.getContext("2d");
    if (!ctx) return;
    const w = raysCanvas.width;
    const h = raysCanvas.height;
    ctx.clearRect(0, 0, w, h);
    const isLight = root.getAttribute("data-theme") === "light";

    ctx.save();
    ctx.translate(w * 0.5, -80);
    ctx.rotate(-0.32);

    const beams = isLight
      ? [
          { x: -300, width: 230, color: "rgba(18, 117, 68, 0.13)" },
          { x: -30, width: 290, color: "rgba(56, 140, 230, 0.11)" }
        ]
      : [
          { x: -310, width: 250, color: "rgba(89, 212, 153, 0.20)" },
          { x: -20, width: 310, color: "rgba(87, 193, 255, 0.14)" }
        ];

    beams.forEach((b) => {
      const grad = ctx.createLinearGradient(b.x, 0, b.x + b.width, 720);
      grad.addColorStop(0, b.color);
      grad.addColorStop(0.62, b.color);
      grad.addColorStop(1, "rgba(0,0,0,0)");
      ctx.fillStyle = grad;
      ctx.fillRect(b.x, 0, b.width, 780);
    });
    ctx.restore();
  }

  function setTheme(theme) {
    root.setAttribute("data-theme", theme);
    const light = theme === "light";
    themeBtn.setAttribute("aria-pressed", String(light));
    themeBtn.textContent = light ? "Тёмная тема" : "Светлая тема";
    drawHeroRays();
    try { localStorage.setItem("mynotch-theme", theme); } catch (_) {}
  }

  const savedTheme = (() => {
    try { return localStorage.getItem("mynotch-theme"); } catch (_) { return null; }
  })();
  setTheme(savedTheme === "light" ? "light" : "dark");

  themeBtn.addEventListener("click", () => {
    setTheme(root.getAttribute("data-theme") === "light" ? "dark" : "light");
  });

  // 2. Мобильное меню и модальное окно Терминала (Escape + фокус)
  const menuBtn = document.getElementById("menu-toggle");
  const siteNav = document.getElementById("site-nav");
  function setMenu(open) {
    siteNav.classList.toggle("is-open", open);
    menuBtn.setAttribute("aria-expanded", String(open));
  }
  menuBtn.addEventListener("click", () => setMenu(menuBtn.getAttribute("aria-expanded") !== "true"));
  siteNav.querySelectorAll("a").forEach((a) => a.addEventListener("click", () => setMenu(false)));

  const modal = document.getElementById("terminal-modal");
  const openModalBtn = document.getElementById("open-terminal-modal");
  const closeModalBtn = document.getElementById("close-terminal-modal");
  const modalCopyBtn = document.getElementById("modal-copy-btn");
  const modalCmdInput = document.getElementById("modal-cmd-input");
  const modalCopyStatus = document.getElementById("modal-copy-status");

  function openModal() {
    modal.hidden = false;
    modalCopyStatus.textContent = "";
    modalCopyBtn.focus();
  }
  function closeModal() {
    modal.hidden = true;
    openModalBtn.focus();
  }
  openModalBtn.addEventListener("click", openModal);
  closeModalBtn.addEventListener("click", closeModal);
  modal.addEventListener("click", (e) => {
    if (e.target === modal) closeModal();
  });

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
      if (!modal.hidden) {
        closeModal();
      } else if (menuBtn.getAttribute("aria-expanded") === "true") {
        setMenu(false);
        menuBtn.focus();
      }
    }
  });

  modalCopyBtn.addEventListener("click", async () => {
    modalCmdInput.select();
    trackEvent("copy_install_command", { source: "modal" });
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        await navigator.clipboard.writeText(INSTALL_CMD);
      }
      modalCopyStatus.textContent = "Команда скопирована. Вставьте её в Терминал macOS.";
    } catch (_) {
      modalCopyStatus.textContent = "Скопируйте строку вручную (Command+C).";
    }
  });

  // =========================================================================
  // 3. СОБСТВЕННЫЙ CINETIC-ДВИЖОК СЦЕНЫ MYNOTCH V0.8.5 (60 FPS, 1440 КАДРОВ)
  // Построен с нуля по грамматике Leonxlnx/cinetic:
  // - Один холст 1120x610 и один виртуальный объектив (logScale zoom + expoOut + живой creep)
  // - Две тактовые шкалы: плавная физическая 60 FPS и дискретная цифровая (счётчики токенов / спиннер)
  // - Курсор как персонаж: дуговые Белье-траектории, наклон по вектору скорости, сходящаяся тень при клике
  // - Связная история в 5 главах без единого пересечения текста с элементами интерфейса
  // =========================================================================

  const FPS = 60;
  const TOTAL_FRAMES = 24 * FPS; // 1440 кадров = 24.0 с

  const CHAPTERS = [
    {
      start: 0,
      end: 240,
      caption: "Глава 01: в покое у камеры играет 6-полосный стерео-спектр системного звука (бас, вокал и высокие частоты на обеих сторонах)."
    },
    {
      start: 240,
      end: 510,
      caption: "Глава 02: курсор подходит к вырезу, остров раскрывается без пересоздания окна и показывает зелёные кольца заряда MacBook, AirPods, кейса и BLE-клавиатуры."
    },
    {
      start: 510,
      end: 870,
      caption: "Глава 03: чип «Буфер · 3 файла» раскрывает скопированные файлы, и стопка из 3 документов перетаскивается прямо в иконку Telegram в Dock."
    },
    {
      start: 870,
      end: 1140,
      caption: "Глава 04: прямые API-квоты OpenRouter и локальный сканер токенов Claude Code обновляют расход на дискретном такте без лишних ключей."
    },
    {
      start: 1140,
      end: 1440,
      caption: "Глава 05: вокруг выреза гуляют корги и кот, пиная мячик в такт 9-полосному эквалайзеру, а векторный масштаб 135% адаптирует интерфейс под 4K-монитор."
    }
  ];

  // Математические кривые Cinetic
  const clamp01 = (v) => (v < 0 ? 0 : v > 1 ? 1 : v);
  const mix = (p, a, b) => a + (b - a) * p;
  const logMix = (p, a, b) => a * Math.pow(b / a, p);
  const easeExpoOut = (t) => (t >= 1 ? 1 : 1 - Math.pow(2, -10 * t));
  const easeInOutCubic = (t) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);
  const at = (f, start, dur, curve = easeExpoOut) => curve(clamp01((f - start) / Math.max(1, dur)));

  // Масштабирование видоискателя 1120x610 под любую ширину экрана (от 320px смартфона до 4K)
  const viewport = document.getElementById("cinetic-viewport");
  function syncViewportScale() {
    if (!viewport) return;
    const scale = viewport.clientWidth / 1120;
    viewport.style.setProperty("--stage-scale", scale.toFixed(4));
  }
  syncViewportScale();
  if (typeof ResizeObserver === "function") {
    new ResizeObserver(syncViewportScale).observe(viewport);
  } else {
    window.addEventListener("resize", syncViewportScale);
  }

  // Ссылки на узлы сцены
  const camEl = document.getElementById("cinetic-camera");
  const islandEl = document.getElementById("cinetic-island");
  const glowEl = document.getElementById("island-radial-glow");
  const wingsEl = document.getElementById("stage-wings");
  const expandedEl = document.getElementById("stage-expanded");
  const wingArt = document.getElementById("wing-art");
  const expArt = document.getElementById("exp-art");
  const expTitle = document.getElementById("exp-title");
  const expArtist = document.getElementById("exp-artist");
  const expPlayerBadge = document.getElementById("exp-player-badge");
  const menubarApp = document.getElementById("menubar-app");
  const menubarScalePill = document.getElementById("menubar-scale-pill");
  const expScaleBtn = document.getElementById("exp-scale-btn");

  const wingBars = Array.from(document.querySelectorAll("#wing-eq span"));
  const mainBars = Array.from(document.querySelectorAll("#main-eq span"));
  const ringFills = Array.from(document.querySelectorAll(".ring-fill"));

  const chipClipBtn = document.getElementById("chip-clipboard-btn");
  const clipDrawer = document.getElementById("inline-clipboard-drawer");
  const flyingStack = document.getElementById("flying-file-stack");
  const dockTarget = document.getElementById("dock-drop-target");
  const dockBadge = document.getElementById("dock-accepted-badge");

  const quotaSpinner = document.getElementById("quota-stepped-spinner");
  const quotaCcText = document.getElementById("chip-quota-cc-text");
  const toastEl = document.getElementById("macos-toast");

  const cursorEl = document.getElementById("cinetic-cursor");
  const shadowEl = document.getElementById("cursor-ground-shadow");
  const bloomEl = document.getElementById("click-bloom");

  const timecodeEl = document.getElementById("cinetic-timecode");
  const progressFill = document.getElementById("scene-progress-bar");
  const captionEl = document.getElementById("scene-caption");
  const chapterTabs = Array.from(document.querySelectorAll(".chapter-tab"));
  const autoplayBtn = document.getElementById("demo-autoplay-btn");
  const petsCanvas = document.getElementById("cinetic-pets-canvas");
  const petsCtx = petsCanvas ? petsCanvas.getContext("2d") : null;

  let currentFrame = prefersReduced ? 320 : 0;
  let paused = prefersReduced;
  let lastRafTs = 0;
  let trackIdx = 0;
  let musicPlaying = true;
  let manualDrawerOverride = null;
  let manualScale4K = false;
  let pomoRunning = false;
  let pomoSeconds = 25 * 60;

  function applyTrack(idx) {
    trackIdx = (idx + TRACKS.length) % TRACKS.length;
    const t = TRACKS[trackIdx];
    islandEl.style.setProperty("--wave-tint", t.tint);
    wingArt.style.background = t.art;
    expArt.style.background = t.art;
    expTitle.textContent = t.title;
    expArtist.textContent = t.artist;
    expPlayerBadge.textContent = t.player;
    menubarApp.textContent = t.player;
  }
  applyTrack(0);

  // Ключевые точки виртуального объектива камеры Cinetic (f, x, y, zoom)
  const CAMERA_KEYS = [
    { f: 0, x: 0, y: 56, zoom: 1.34 },     // Макро на камеру и стерео-ушки
    { f: 215, x: 0, y: 52, zoom: 1.36 },   // Живой creep на удержании
    { f: 285, x: 0, y: 22, zoom: 1.12 },   // Плавный отъезд под раскрытие острова и зелёных колец
    { f: 500, x: 0, y: 24, zoom: 1.14 },   // Creep на чтении колец заряда
    { f: 565, x: 24, y: 12, zoom: 1.16 },  // Фокус на чипе «Буфер · 3 файла» и выдвижной панели
    { f: 700, x: 10, y: -38, zoom: 1.03 }, // Панорама вниз вместе с летящей стопкой из 3 файлов в Dock
    { f: 845, x: 0, y: -42, zoom: 1.04 },  // Удержание приёма +3 файлов в Dock
    { f: 915, x: -58, y: 18, zoom: 1.08 }, // Наезд на квоты ИИ и баннер списания справа без обрезки краёв
    { f: 1120, x: -64, y: 20, zoom: 1.095 },
    { f: 1190, x: 0, y: 6, zoom: 1.00 },   // Общий студийный план: питомцы вокруг острова + масштаб 4K
    { f: 1440, x: 0, y: 8, zoom: 1.015 }
  ];

  function sampleCamera(f) {
    let prev = CAMERA_KEYS[0];
    let next = CAMERA_KEYS[CAMERA_KEYS.length - 1];
    for (let i = 0; i < CAMERA_KEYS.length - 1; i++) {
      if (f >= CAMERA_KEYS[i].f && f <= CAMERA_KEYS[i + 1].f) {
        prev = CAMERA_KEYS[i];
        next = CAMERA_KEYS[i + 1];
        break;
      }
    }
    const p = easeInOutCubic(clamp01((f - prev.f) / Math.max(1, next.f - prev.f)));
    return {
      x: mix(p, prev.x, next.x),
      y: mix(p, prev.y, next.y),
      zoom: logMix(p, prev.zoom, next.zoom)
    };
  }

  // Траектория курсора-персонажа с дуговым прогибом (bow) и моментами физического нажатия
  const CURSOR_KEYS = [
    { f: 0, x: 760, y: 230, bow: 0 },
    { f: 170, x: 724, y: 178, bow: -24 },
    { f: 242, x: 566, y: 22, bow: -32 },   // Вход в зону камеры -> раскрытие острова
    { f: 380, x: 486, y: 138, bow: 18 },   // Обзор зелёных колец заряда Mac и AirPods
    { f: 525, x: 368, y: 184, bow: -22 },  // Наведение на чип «Буфер · 3 файла»
    { f: 552, x: 368, y: 184, bow: 0 },    // Клик по чипу буфера (f=548)
    { f: 632, x: 752, y: 228, bow: -26 },  // Захват капсулы «В Dock (3)»
    { f: 656, x: 752, y: 228, bow: 0 },
    { f: 772, x: 560, y: 556, bow: 58 },   // Перенос стопки из 3 файлов по дуге прямо в Telegram в Dock!
    { f: 842, x: 572, y: 548, bow: 0 },
    { f: 930, x: 590, y: 186, bow: -44 },  // Переход к чипам OpenRouter / Claude Code
    { f: 1170, x: 742, y: 28, bow: -26 },  // Клик по пресету 135% (4K) в шапке острова (f=1192)
    { f: 1320, x: 764, y: 196, bow: 22 },
    { f: 1440, x: 760, y: 230, bow: 0 }
  ];

  const CLICK_FRAMES = [548, 650, 1192];

  function sampleCursor(f) {
    let prev = CURSOR_KEYS[0];
    let next = CURSOR_KEYS[CURSOR_KEYS.length - 1];
    for (let i = 0; i < CURSOR_KEYS.length - 1; i++) {
      if (f >= CURSOR_KEYS[i].f && f <= CURSOR_KEYS[i + 1].f) {
        prev = CURSOR_KEYS[i];
        next = CURSOR_KEYS[i + 1];
        break;
      }
    }
    const raw = clamp01((f - prev.f) / Math.max(1, next.f - prev.f));
    const p = easeInOutCubic(raw);
    const arc = Math.sin(p * Math.PI) * (next.bow || 0);
    const dx = next.x - prev.x;
    const dy = next.y - prev.y;
    const len = Math.hypot(dx, dy) || 1;
    const nx = -dy / len;
    const ny = dx / len;

    // Микро-дрейф на удержаниях, чтобы курсор никогда не замирал мёртво
    const idleX = Math.sin(f * 0.045) * 1.6;
    const idleY = Math.cos(f * 0.038) * 1.4;
    const x = mix(p, prev.x, next.x) + nx * arc + idleX;
    const y = mix(p, prev.y, next.y) + ny * arc + idleY;

    // Наклон кончика курсора по скорости
    const vx = (dx / Math.max(12, next.f - prev.f)) * (1 - Math.abs(2 * raw - 1));
    const tilt = Math.max(-9, Math.min(9, vx * 1.15));

    // Физический нажим (dip) в моменты клика и захвата перетаскивания
    let press = 0;
    CLICK_FRAMES.forEach((cf) => {
      const df = f - cf;
      if (df >= 0 && df <= 12) {
        press = Math.max(press, Math.sin((df / 12) * Math.PI));
      }
    });
    const dragging = f >= 652 && f <= 776 ? at(f, 652, 10) * (1 - at(f, 768, 10)) : 0;
    return { x, y, tilt, press: Math.max(press, dragging * 0.65), dragging };
  }

  // Полноширинный синтезатор спектра 124 BPM (бочка + вокал + хай-хэты + стереопанорама L/R)
  function updateAudioSpectrum(f) {
    if (!musicPlaying) {
      wingBars.forEach((b) => { b.style.height = "4px"; });
      mainBars.forEach((b) => { b.style.height = "4px"; });
      return 0;
    }
    const t = f / FPS;
    const beat = (t * (124 / 60)) % 1;
    const bar2 = (t * (62 / 60)) % 1;
    const kick = Math.pow(Math.max(0, 1 - beat * 3.1), 2.1);
    const snare = bar2 >= 0.5 ? Math.pow(Math.max(0, 1 - (bar2 - 0.5) * 5.4), 1.9) : 0;
    const vocal = 0.32 + 0.52 * Math.abs(Math.sin(t * 4.3 + Math.cos(t * 1.9)));
    const synth = 0.28 + 0.55 * Math.abs(Math.sin(t * 6.1 + 0.8));
    const hats = 0.26 + 0.68 * Math.pow(Math.max(0, Math.sin(t * Math.PI * 4.13)), 3.2);
    const stereoPan = Math.sin(t * 1.6) * 0.16;

    // Все 9 полос (левая, центральная и правая зоны живые, как в AudioBeatService v0.8.5)
    const nine = [
      0.16 + 0.72 * hats * (1 - stereoPan),
      0.18 + 0.66 * vocal * (1 - stereoPan * 0.7),
      0.20 + 0.64 * snare + 0.18 * kick,
      0.22 + 0.78 * kick,
      0.24 + 0.58 * vocal + 0.24 * snare,
      0.20 + 0.74 * kick * 0.92,
      0.18 + 0.68 * synth * (1 + stereoPan * 0.7),
      0.18 + 0.70 * (snare * 0.5 + hats * 0.65) * (1 + stereoPan),
      0.16 + 0.74 * hats * (0.82 + 0.18 * Math.cos(t * 9.2)) * (1 + stereoPan)
    ];

    mainBars.forEach((bar, i) => {
      const h = Math.round(4 + Math.min(1, nine[i]) * 15);
      bar.style.height = `${h}px`;
    });

    const six = [nine[0], nine[2], nine[3], nine[4], nine[6], nine[8]];
    wingBars.forEach((bar, i) => {
      const h = Math.round(3.5 + Math.min(1, six[i]) * 13.5);
      bar.style.height = `${h}px`;
    });

    return Math.max(kick, snare * 0.7);
  }

  // Векторная отрисовка питомцев вокруг динамического острова (Корги, Кот, будка, когтеточка и мячик)
  function drawPetsAroundIsland(f, islandW, islandH, beatPulse) {
    if (!petsCtx || !petsCanvas) return;
    const ctx = petsCtx;
    ctx.clearRect(0, 0, petsCanvas.width, petsCanvas.height);

    // Питомцы особенно в фокусе в Главе 5, но спокойно живут на плечах острова на протяжении всей сцены
    const centerX = 460; // центр 920px холста совпадает с x=560 сцены
    const leftEdge = centerX - islandW * 0.5;
    const rightEdge = centerX + islandW * 0.5;
    const shoulderY = 36;
    const underY = islandH + 22;
    const t = f / FPS;
    const dance = musicPlaying ? -beatPulse * 3.2 : 0;

    function groundY(x) {
      if (x <= leftEdge - 16 || x >= rightEdge + 16) return shoulderY;
      if (x >= leftEdge + 6 && x <= rightEdge - 6) return underY;
      if (x < leftEdge + 6) {
        const u = clamp01((x - (leftEdge - 16)) / 22);
        return mix(0.5 - 0.5 * Math.cos(u * Math.PI), shoulderY, underY);
      }
      const u = clamp01((x - (rightEdge - 6)) / 22);
      return mix(0.5 - 0.5 * Math.cos(u * Math.PI), underY, shoulderY);
    }

    // 1. Деревянная будка корги слева от острова с тёплым фонариком
    const houseX = Math.max(46, leftEdge - 72);
    ctx.save();
    ctx.translate(houseX, shoulderY);
    ctx.fillStyle = "#5c3a24";
    ctx.beginPath();
    ctx.roundRect(-13, -16, 26, 16, 3);
    ctx.fill();
    ctx.fillStyle = "#8c4a27";
    ctx.beginPath();
    ctx.moveTo(-16, -15);
    ctx.lineTo(0, -26);
    ctx.lineTo(16, -15);
    ctx.closePath();
    ctx.fill();
    ctx.fillStyle = "#1b110b";
    ctx.beginPath();
    ctx.arc(0, -6, 5.5, Math.PI, 0);
    ctx.lineTo(5.5, 0);
    ctx.lineTo(-5.5, 0);
    ctx.fill();
    // Тёплый фонарик у будки
    ctx.fillStyle = "rgba(255, 198, 88, 0.9)";
    ctx.beginPath();
    ctx.arc(13, -12, 2.3, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();

    // 2. Когтеточка кота справа от острова с качающимся помпоном
    const postX = Math.min(874, rightEdge + 72);
    const pomSwing = Math.sin(t * 3.6) * 5;
    ctx.save();
    ctx.translate(postX, shoulderY);
    ctx.fillStyle = "#3f4451";
    ctx.fillRect(-11, -3, 22, 3);
    ctx.fillStyle = "#b5966b";
    ctx.fillRect(-2.5, -23, 5, 20);
    ctx.fillStyle = "#4b5162";
    ctx.beginPath();
    ctx.roundRect(-9, -26, 18, 4, 2);
    ctx.fill();
    ctx.strokeStyle = "rgba(255,255,255,0.45)";
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(7, -22);
    ctx.lineTo(7 + pomSwing * 0.6, -13);
    ctx.stroke();
    ctx.fillStyle = "#59d499";
    ctx.beginPath();
    ctx.arc(7 + pomSwing * 0.6, -12, 2.6, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();

    // 3. Корги гуляет по левому плечу и под островом
    const dogX = leftEdge - 36 + Math.sin(t * 0.95) * 24;
    const dogDir = Math.cos(t * 0.95) >= 0 ? 1 : -1;
    const dogY = groundY(dogX) + dance;
    const legSwing = Math.sin(t * 9) * 2.5;
    ctx.save();
    ctx.translate(dogX, dogY);
    ctx.scale(dogDir, 1);
    ctx.fillStyle = "#e09145";
    ctx.beginPath();
    ctx.roundRect(-10, -11, 19, 8, 4);
    ctx.fill();
    ctx.fillStyle = "#fff5e8";
    ctx.fillRect(-5, -7, 10, 3.5);
    // Голова и ушки корги
    ctx.fillStyle = "#e09145";
    ctx.beginPath();
    ctx.arc(9, -12, 5.5, 0, Math.PI * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.moveTo(6, -16); ctx.lineTo(8, -22); ctx.lineTo(10, -16);
    ctx.moveTo(10, -16); ctx.lineTo(13, -21); ctx.lineTo(13.5, -15);
    ctx.fill();
    ctx.fillStyle = "#141416";
    ctx.beginPath();
    ctx.arc(11.5, -12.5, 1.1, 0, Math.PI * 2);
    ctx.arc(14.3, -11.5, 1.2, 0, Math.PI * 2);
    ctx.fill();
    // Лапки
    ctx.strokeStyle = "#c97a32";
    ctx.lineWidth = 2.2;
    ctx.beginPath();
    ctx.moveTo(-6, -3); ctx.lineTo(-6 + legSwing, 0);
    ctx.moveTo(5, -3); ctx.lineTo(5 - legSwing, 0);
    ctx.stroke();
    ctx.restore();

    // 4. Кот гуляет по правому плечу и играет с мячиком
    const catX = rightEdge + 34 + Math.cos(t * 1.1) * 22;
    const catDir = -Math.sin(t * 1.1) >= 0 ? 1 : -1;
    const catY = groundY(catX) + dance * 0.85;
    ctx.save();
    ctx.translate(catX, catY);
    ctx.scale(catDir, 1);
    // Хвост
    ctx.strokeStyle = "#8a93a6";
    ctx.lineWidth = 2.2;
    ctx.lineCap = "round";
    ctx.beginPath();
    ctx.moveTo(-9, -9);
    ctx.quadraticCurveTo(-15, -16 + Math.sin(t * 6) * 3, -12, -21);
    ctx.stroke();
    // Тело и голова кота
    ctx.fillStyle = "#9aa3b5";
    ctx.beginPath();
    ctx.roundRect(-8, -11, 16, 8, 4);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(7.5, -13, 5, 0, Math.PI * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.moveTo(4, -16); ctx.lineTo(5.5, -21); ctx.lineTo(8, -17);
    ctx.moveTo(8, -17); ctx.lineTo(11, -21); ctx.lineTo(11.8, -16);
    ctx.fill();
    ctx.fillStyle = "#59d499";
    ctx.beginPath();
    ctx.arc(9.5, -13.2, 1.1, 0, Math.PI * 2);
    ctx.fill();
    ctx.strokeStyle = "#7d8699";
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(-5, -3); ctx.lineTo(-5 - legSwing, 0);
    ctx.moveTo(5, -3); ctx.lineTo(5 + legSwing, 0);
    ctx.stroke();
    ctx.restore();

    // 5. Прыгающий мячик
    const ballX = rightEdge + 18 + Math.sin(t * 2.1) * 16;
    const ballBounce = Math.abs(Math.sin(t * 4.4)) * 7;
    const ballY = groundY(ballX) - 4.5 - ballBounce;
    ctx.save();
    ctx.translate(ballX, ballY);
    ctx.fillStyle = "#ff6b57";
    ctx.beginPath();
    ctx.arc(0, 0, 4.4, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = "#ffffff";
    ctx.beginPath();
    ctx.arc(-1.2, -1.2, 1.4, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }

  let activeChapterIdx = -1;

  function renderCineticFrame(f) {
    // 1. Текущая глава и таймкод
    const sec = Math.floor(f / FPS);
    timecodeEl.textContent = `00:${String(sec).padStart(2, "0")} / 00:24`;
    progressFill.style.width = `${((f / TOTAL_FRAMES) * 100).toFixed(2)}%`;

    let chIdx = 0;
    for (let i = 0; i < CHAPTERS.length; i++) {
      if (f >= CHAPTERS[i].start && f < CHAPTERS[i].end) {
        chIdx = i;
        break;
      }
    }
    if (chIdx !== activeChapterIdx) {
      activeChapterIdx = chIdx;
      captionEl.textContent = CHAPTERS[chIdx].caption;
      chapterTabs.forEach((btn, idx) => {
        const on = idx === chIdx;
        btn.classList.toggle("is-active", on);
        btn.setAttribute("aria-selected", String(on));
      });
    }

    // 2. Виртуальная камера
    const cam = sampleCamera(f);
    camEl.style.transform = `translate3d(${cam.x.toFixed(2)}px, ${cam.y.toFixed(2)}px, 0) scale(${cam.zoom.toFixed(4)})`;

    // 3. Морфинг геометрии острова и выдвижной панели Буфера обмена
    const expandIn = at(f, 240, 34, easeExpoOut);
    const collapseEnd = f > 1395 ? at(f, 1395, 38, easeInOutCubic) : 0;
    const expandProgress = clamp01(expandIn * (1 - collapseEnd));

    const autoDrawerOpen = f >= 550 && f <= 835;
    const drawerOpen = manualDrawerOverride !== null ? manualDrawerOverride : autoDrawerOpen;
    clipDrawer.hidden = !(drawerOpen && expandProgress > 0.65);
    chipClipBtn.classList.toggle("is-active-drawer", !clipDrawer.hidden);

    // Демонстрация векторного масштаба 135% (4K) в Главе 5
    const auto4K = f >= 1194 && f <= 1390;
    const is4K = manualScale4K || auto4K;
    const uiScaleFactor = is4K ? mix(at(f, 1194, 24, easeExpoOut), 1.0, 1.12) : 1.0;
    expScaleBtn.textContent = is4K ? "135% · 4K" : "100%";
    expScaleBtn.classList.toggle("is-4k", is4K);
    menubarScalePill.hidden = !is4K;

    const targetExpW = 516 * uiScaleFactor;
    const targetExpH = (clipDrawer.hidden ? 236 : 308) * uiScaleFactor;
    const curW = mix(expandProgress, 292, targetExpW);
    const curH = mix(expandProgress, 36, targetExpH);
    const curBotR = mix(expandProgress, 16, 24);

    islandEl.style.width = `${curW.toFixed(1)}px`;
    islandEl.style.height = `${curH.toFixed(1)}px`;
    islandEl.style.borderRadius = `0 0 ${curBotR.toFixed(1)}px ${curBotR.toFixed(1)}px`;

    wingsEl.style.opacity = String((1 - clamp01(expandProgress * 2.2)).toFixed(3));
    const expAlpha = clamp01((expandProgress - 0.18) / 0.82);
    expandedEl.style.opacity = String(expAlpha.toFixed(3));
    expandedEl.style.transform = `translateX(-50%) scale(${(mix(expAlpha, 0.95, 1.0) * uiScaleFactor).toFixed(4)})`;
    expandedEl.classList.toggle("is-interactive", expAlpha > 0.85);
    glowEl.style.opacity = String((expAlpha * 0.95).toFixed(3));

    // Заполнение зелёных колец заряда macOS при раскрытии
    const ringAnim = at(f, 252, 42, easeExpoOut);
    ringFills.forEach((circle) => {
      const targetLen = Number(circle.dataset.target || 80);
      const totalCirc = 91.1;
      const curLen = targetLen * (expandProgress > 0.3 ? Math.max(0.2, ringAnim) : 0.2);
      circle.style.strokeDashoffset = (totalCirc - curLen).toFixed(2);
    });

    // 4. Летящая стопка из 3 файлов из Буфера обмена прямо в Telegram в Dock (Глава 3: f=654..776)
    if (f >= 654 && f <= 786) {
      const dragP = at(f, 654, 118, easeInOutCubic);
      const fadeOut = f > 770 ? 1 - at(f, 770, 16) : 1;
      const arcBow = Math.sin(dragP * Math.PI) * 54;
      const fx = mix(dragP, 690, 520) + arcBow;
      const fy = mix(dragP, 214, 520);
      const rot = mix(dragP, -5.5, 0);
      const sc = mix(dragP, 1.0, 0.84);
      flyingStack.style.opacity = String(fadeOut.toFixed(3));
      flyingStack.style.transform = `translate3d(${fx.toFixed(1)}px, ${fy.toFixed(1)}px, 0) rotate(${rot.toFixed(2)}deg) scale(${sc.toFixed(3)})`;
    } else {
      flyingStack.style.opacity = "0";
    }

    const dockHover = f >= 746 && f <= 838;
    dockTarget.classList.toggle("is-drop-hover", dockHover);
    dockBadge.classList.toggle("is-visible", f >= 772 && f <= 864);

    // 5. Дискретная цифровая шкала (Two Clocks): обновление токенов Claude Code и спиннера OpenRouter (Глава 4)
    if (f >= 885 && f < 955) {
      const steppedDeg = Math.floor((f - 885) / 3) * 45;
      quotaSpinner.classList.remove("is-done");
      quotaSpinner.style.transform = `rotate(${steppedDeg}deg)`;
    } else if (f >= 955) {
      quotaSpinner.classList.add("is-done");
      quotaSpinner.style.transform = "none";
    } else {
      quotaSpinner.classList.remove("is-done");
      quotaSpinner.style.transform = "none";
    }

    if (f < 920) {
      quotaCcText.textContent = "Claude Code · 181.4K";
    } else {
      const stepIdx = Math.min(7, Math.floor((f - 920) / 8));
      const vals = ["181.9K", "182.5K", "183.1K", "183.7K", "184.2K", "184.6K", "184.9K", "184.9K"];
      quotaCcText.textContent = `Claude Code · ${vals[stepIdx]}`;
    }

    // Системный баннер macOS в правом верхнем углу (без пересечений с островом)
    const showBillingToast = f >= 970 && f <= 1125;
    toastEl.classList.toggle("is-shown", showBillingToast);

    // 6. Курсор-персонаж, сходящаяся тень и вспышка контакта
    const cur = sampleCursor(f);
    const pressScale = 1 - 0.09 * cur.press;
    const shadowOffset = mix(cur.press, 14, 3);
    cursorEl.style.transform = `translate3d(${cur.x.toFixed(1)}px, ${cur.y.toFixed(1)}px, 0) rotate(${cur.tilt.toFixed(2)}deg) scale(${pressScale.toFixed(3)})`;
    shadowEl.style.transform = `translate3d(${(cur.x + shadowOffset).toFixed(1)}px, ${(cur.y + shadowOffset * 1.15).toFixed(1)}px, 0) rotate(${cur.tilt.toFixed(2)}deg) scale(${pressScale.toFixed(3)})`;

    let bloomAlpha = 0;
    let bloomScale = 0.4;
    CLICK_FRAMES.forEach((cf) => {
      const df = f - cf;
      if (df >= 0 && df <= 18) {
        const bp = df / 18;
        bloomAlpha = Math.sin(bp * Math.PI) * 0.9;
        bloomScale = 0.45 + bp * 1.15;
      }
    });
    bloomEl.style.opacity = bloomAlpha.toFixed(3);
    bloomEl.style.transform = `translate3d(${cur.x.toFixed(1)}px, ${cur.y.toFixed(1)}px, 0) scale(${bloomScale.toFixed(3)})`;

    // 7. Живой стерео-эквалайзер и питомцы вокруг выреза
    const beatPulse = updateAudioSpectrum(f);
    drawPetsAroundIsland(f, curW, curH, beatPulse);
  }

  function tickRaf(ts) {
    if (!lastRafTs) lastRafTs = ts;
    const dt = Math.min(0.05, (ts - lastRafTs) / 1000);
    lastRafTs = ts;

    if (!paused) {
      currentFrame = (currentFrame + dt * FPS) % TOTAL_FRAMES;
    }
    renderCineticFrame(currentFrame);
    requestAnimationFrame(tickRaf);
  }

  // Управление главами, паузой и живыми кнопками внутри острова
  function syncPlayPauseButton() {
    autoplayBtn.setAttribute("aria-pressed", String(paused));
    autoplayBtn.textContent = paused ? "Запустить фильм" : "Пауза фильма";
  }

  autoplayBtn.addEventListener("click", () => {
    paused = !paused;
    manualDrawerOverride = null;
    syncPlayPauseButton();
  });

  chapterTabs.forEach((btn) => {
    btn.addEventListener("click", () => {
      const idx = Number(btn.dataset.chapter || 0);
      manualDrawerOverride = null;
      currentFrame = CHAPTERS[idx].start + 4;
      renderCineticFrame(currentFrame);
    });
  });

  chipClipBtn.addEventListener("click", () => {
    manualDrawerOverride = clipDrawer.hidden;
    renderCineticFrame(currentFrame);
  });

  expScaleBtn.addEventListener("click", () => {
    manualScale4K = !manualScale4K;
    renderCineticFrame(currentFrame);
  });

  document.getElementById("exp-prev").addEventListener("click", () => applyTrack(trackIdx - 1));
  document.getElementById("exp-next").addEventListener("click", () => applyTrack(trackIdx + 1));

  const expPlayBtn = document.getElementById("exp-play");
  const expPlaySvg = document.getElementById("exp-play-svg");
  expPlayBtn.addEventListener("click", () => {
    musicPlaying = !musicPlaying;
    expPlayBtn.setAttribute("aria-pressed", String(musicPlaying));
    expPlaySvg.innerHTML = musicPlaying
      ? '<path d="M5.5 3.5A1.5 1.5 0 0 1 7 5v6a1.5 1.5 0 0 1-3 0V5a1.5 1.5 0 0 1 1.5-1.5zm5 0A1.5 1.5 0 0 1 12 5v6a1.5 1.5 0 0 1-3 0V5a1.5 1.5 0 0 1 1.5-1.5z"/>'
      : '<path d="m11.596 8.697-6.363 3.692c-.54.313-1.233-.066-1.233-.697V4.308c0-.63.692-1.01 1.233-.696l6.363 3.692a.802.802 0 0 1 0 1.393z"/>';
    renderCineticFrame(currentFrame);
  });

  const expPinBtn = document.getElementById("exp-pin-btn");
  expPinBtn.addEventListener("click", () => {
    const next = expPinBtn.getAttribute("aria-pressed") !== "true";
    expPinBtn.setAttribute("aria-pressed", String(next));
    expPinBtn.classList.toggle("is-pinned", next);
  });

  document.getElementById("chip-pomo").addEventListener("click", () => {
    pomoRunning = !pomoRunning;
  });

  // Секундный тикер реальных часов и таймера Помодоро
  function updateClocks() {
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    const ss = String(now.getSeconds()).padStart(2, "0");
    document.getElementById("exp-clock").textContent = `${hh}:${mm}:${ss}`;
    document.getElementById("stage-menubar-time").textContent = `${hh}:${mm}`;

    if (pomoRunning && pomoSeconds > 0) pomoSeconds -= 1;
    const pm = String(Math.floor(pomoSeconds / 60)).padStart(2, "0");
    const ps = String(pomoSeconds % 60).padStart(2, "0");
    document.getElementById("chip-pomo-text").textContent = `${pm}:${ps}`;
  }
  updateClocks();
  setInterval(updateClocks, 1000);

  syncPlayPauseButton();
  renderCineticFrame(currentFrame);
  requestAnimationFrame(tickRaf);

  // =========================================================================
  // 4. ИНТЕРАКТИВНАЯ КЛАВИАТУРА ХОТКЕЕВ (Carbon RegisterEventHotKey)
  // =========================================================================
  const HK_MAP = {
    opt_cmd_n: { keys: ["opt", "cmd", "n"], label: "⌥⌘N" },
    ctrl_opt_n: { keys: ["ctrl", "opt", "n"], label: "⌃⌥N" },
    shift_cmd_n: { keys: ["shift", "cmd", "n"], label: "⇧⌘N" },
    opt_space: { keys: ["opt", "space"], label: "⌥Space" }
  };

  let currentHK = "opt_cmd_n";
  let miniPinned = false;
  const hkPresets = Array.from(document.querySelectorAll(".hk-preset"));
  const hwKeys = Array.from(document.querySelectorAll(".hw-key[data-key]"));
  const miniNotch = document.getElementById("kbd-mini-notch");
  const miniNotchText = document.getElementById("kbd-mini-text");
  const kbdStatus = document.getElementById("kbd-live-status");

  function highlightKeys() {
    const activeSet = new Set(HK_MAP[currentHK].keys);
    hwKeys.forEach((k) => {
      k.classList.toggle("is-lit", activeSet.has(k.dataset.key));
    });
  }

  function triggerMiniPin() {
    miniPinned = !miniPinned;
    miniNotch.classList.toggle("is-pinned", miniPinned);
    const lbl = HK_MAP[currentHK].label;
    miniNotchText.textContent = miniPinned
      ? `Остров закреплён (${lbl}) · плеер и буфер открыты`
      : `Свёрнут у камеры · нажмите ${lbl}`;
    kbdStatus.textContent = miniPinned
      ? `Сработала комбинация ${lbl}: остров закреплён поверх всех окон.`
      : `Повторное нажатие ${lbl}: остров свернулся обратно в вырез.`;

    hwKeys.filter((k) => k.classList.contains("is-lit")).forEach((k) => {
      k.classList.add("is-pressed");
      setTimeout(() => k.classList.remove("is-pressed"), 180);
    });
  }

  hkPresets.forEach((btn) => {
    btn.addEventListener("click", () => {
      currentHK = btn.dataset.hk;
      hkPresets.forEach((b) => {
        const sel = b === btn;
        b.classList.toggle("is-selected", sel);
        b.setAttribute("aria-pressed", String(sel));
      });
      highlightKeys();
      triggerMiniPin();
    });
  });

  hwKeys.forEach((k) => {
    k.addEventListener("click", triggerMiniPin);
  });

  document.addEventListener("keydown", (e) => {
    if (e.altKey && (e.metaKey || e.ctrlKey) && e.code === "KeyN") {
      e.preventDefault();
      triggerMiniPin();
    }
  });

  // Анонимный first-party учёт входов на сайт (без куки и без сохранения IP, не срабатывает на localhost)
  if (window.location.hostname !== "localhost" && window.location.hostname !== "127.0.0.1") {
    try {
      const pvBody = JSON.stringify({
        event: "pageview",
        source: "web",
        referrer: document.referrer || ""
      });
      if (typeof navigator.sendBeacon === "function") {
        navigator.sendBeacon("/api/telemetry", new Blob([pvBody], { type: "application/json" }));
      } else {
        fetch("/api/telemetry", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: pvBody,
          keepalive: true
        }).catch(() => {});
      }
    } catch (_) {}
  }
})();
