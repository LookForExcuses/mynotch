(() => {
  const TRACKS = [
    {
      title: "Fake",
      artist: "Lo-Pro",
      player: "Spotify",
      tint: "#ff6b57",
      art: "linear-gradient(135deg, #ff6b57 0%, #8c1f12 58%, #180a0d 100%)"
    },
    {
      title: "Starlight",
      artist: "Muse",
      player: "Apple Music",
      tint: "#57c1ff",
      art: "linear-gradient(135deg, #57c1ff 0%, #1d4ed8 58%, #0b132b 100%)"
    },
    {
      title: "Emerald Rush",
      artist: "Jon Hopkins",
      player: "Spotify",
      tint: "#59d499",
      art: "linear-gradient(135deg, #59d499 0%, #14532d 58%, #07170e 100%)"
    }
  ];

  const RUB_RATES = { RUB: 1, USD: 96, EUR: 104 };
  const SYMBOLS = { RUB: "₽", USD: "$", EUR: "€" };
  const INSTALL_CMD = "curl -fsSL https://mynotch.vercel.app/install.sh | bash";

  const root = document.documentElement;
  const prefersReduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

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

  // 1. Тема (Светлая / Тёмная) и диагональные световые лучи на Canvas в Hero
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
    ctx.translate(w * 0.5, -90);
    ctx.rotate(-0.34);

    const beams = isLight
      ? [
          { x: -340, width: 220, color: "rgba(20, 122, 72, 0.14)" },
          { x: -70, width: 280, color: "rgba(56, 140, 230, 0.13)" },
          { x: 190, width: 190, color: "rgba(215, 78, 58, 0.12)" }
        ]
      : [
          { x: -360, width: 240, color: "rgba(255, 107, 87, 0.22)" },
          { x: -80, width: 300, color: "rgba(89, 212, 153, 0.20)" },
          { x: 200, width: 210, color: "rgba(87, 193, 255, 0.18)" }
        ];

    beams.forEach((b) => {
      const grad = ctx.createLinearGradient(b.x, 0, b.x + b.width, 760);
      grad.addColorStop(0, b.color);
      grad.addColorStop(0.65, b.color);
      grad.addColorStop(1, "rgba(0,0,0,0)");
      ctx.fillStyle = grad;
      ctx.fillRect(b.x, 0, b.width, 820);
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

  // 3. Мобильное меню и модальное окно Терминала (с поддержкой Escape и возвратом фокуса)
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

  async function copyToClipboard(text, feedbackNode, message) {
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        await navigator.clipboard.writeText(text);
      }
      if (feedbackNode) feedbackNode.textContent = message;
    } catch (_) {
      if (feedbackNode) feedbackNode.textContent = "Скопируйте строку вручную (Command+C)";
    }
  }

  modalCopyBtn.addEventListener("click", () => {
    modalCmdInput.select();
    trackEvent("copy_install_command", { source: "modal" });
    copyToClipboard(INSTALL_CMD, modalCopyStatus, "Команда скопирована. Вставьте её в Терминал macOS.");
  });

  document.getElementById("step-copy-curl").addEventListener("click", () => {
    trackEvent("copy_install_command", { source: "onboarding" });
    copyToClipboard(INSTALL_CMD, document.getElementById("step-curl-feedback"), "Скопировано в буфер обмена");
  });

  const copyAgentBtn = document.getElementById("copy-agent-prompt");
  copyAgentBtn.addEventListener("click", () => {
    const txt = document.getElementById("agent-prompt-text").textContent;
    copyToClipboard(txt, null, "");
    copyAgentBtn.textContent = "Поручение скопировано";
    setTimeout(() => { copyAgentBtn.textContent = "Скопировать поручение агенту"; }, 1800);
  });

  // 4. Автоанимированная сцена macOS (5 живых сценариев работы MyNotch + Dock)
  const desktopStage = document.getElementById("desktop-stage");
  const island = document.getElementById("stage-island");
  const stageWings = document.getElementById("stage-wings");
  const stageExpanded = document.getElementById("stage-expanded");
  const wingArt = document.getElementById("wing-art");
  const expArt = document.getElementById("exp-art");
  const expTitle = document.getElementById("exp-title");
  const expArtist = document.getElementById("exp-artist");
  const expPlayerBadge = document.getElementById("exp-player-badge");
  const menubarApp = document.getElementById("menubar-app");
  const expSubTop = document.getElementById("exp-sub-top");

  const chipSubCompact = document.getElementById("chip-sub-compact");
  const chipAirpods = document.getElementById("chip-airpods");
  const chipWatch = document.getElementById("chip-watch");
  const chipMeeting = document.getElementById("chip-meeting");
  const chipDownload = document.getElementById("chip-download");
  const chipPomo = document.getElementById("chip-pomo");
  const chipPomoText = document.getElementById("chip-pomo-text");

  const toast = document.getElementById("macos-toast");
  const toastTitle = document.getElementById("toast-title");
  const toastBody = document.getElementById("toast-body");
  const agentPopover = document.getElementById("agent-popover");
  const termTyped = document.getElementById("term-typed");
  const termOutput = document.getElementById("term-output");
  const simCursor = document.getElementById("sim-cursor");
  const cursorRipple = document.getElementById("cursor-ripple");

  const sceneCaption = document.getElementById("scene-caption");
  const dockItems = Array.from(document.querySelectorAll(".dock-item"));
  const progressBar = document.getElementById("scene-progress-bar");
  const autoplayBtn = document.getElementById("demo-autoplay-btn");

  let activeScene = 0;
  let demoPaused = prefersReduced;
  let sceneElapsedMs = 0;
  const SCENE_DURATION_MS = 6400;
  let sceneTimers = [];
  let trackIdx = 0;
  let isPlaying = true;
  let pomoActive = false;
  let pomoRemaining = 25 * 60;

  function clearSceneTimers() {
    sceneTimers.forEach((id) => clearTimeout(id));
    sceneTimers = [];
  }

  function schedule(ms, fn) {
    if (demoPaused) return;
    sceneTimers.push(setTimeout(fn, ms));
  }

  function moveCursor(xOffset, yOffset, click) {
    simCursor.style.transform = `translate(${xOffset}px, ${yOffset}px)`;
    if (click) {
      cursorRipple.classList.remove("is-clicking");
      void cursorRipple.offsetWidth;
      cursorRipple.classList.add("is-clicking");
    }
  }

  function setTrack(idx) {
    trackIdx = (idx + TRACKS.length) % TRACKS.length;
    const t = TRACKS[trackIdx];
    island.style.setProperty("--wave-tint", t.tint);
    wingArt.style.background = t.art;
    expArt.style.background = t.art;
    expTitle.textContent = t.title;
    expArtist.textContent = t.artist;
    expPlayerBadge.textContent = t.player;
    menubarApp.textContent = t.player;
  }

  function setIslandState(state) {
    island.classList.remove("state-idle", "state-wings", "state-expanded", "state-compact-resize");
    island.classList.add(state);
    const isExp = state === "state-expanded" || state === "state-compact-resize";
    stageWings.hidden = isExp;
    stageExpanded.hidden = !isExp;
    chipSubCompact.hidden = state !== "state-compact-resize";
    expSubTop.hidden = state === "state-compact-resize";
  }

  function showToast(title, body) {
    toastTitle.textContent = title;
    toastBody.textContent = body;
    toast.classList.add("is-shown");
  }

  function hideToast() {
    toast.classList.remove("is-shown");
  }

  function runScene(index) {
    clearSceneTimers();
    activeScene = (index + 5) % 5;
    sceneElapsedMs = 0;
    progressBar.style.width = "0%";

    dockItems.forEach((btn, i) => {
      const on = i === activeScene;
      btn.classList.toggle("is-active", on);
      btn.setAttribute("aria-selected", String(on));
    });

    hideToast();
    agentPopover.hidden = true;
    chipMeeting.hidden = true;
    chipDownload.hidden = true;
    expSubTop.classList.remove("is-alert");
    desktopStage.classList.toggle("wave-active", isPlaying && !demoPaused);

    if (activeScene === 0) {
      // Сцена 1: Ушки iPhone -> наведение курсора -> раскрытие и смена обложки
      setTrack(0);
      setIslandState("state-wings");
      moveCursor(170, 185, false);
      sceneCaption.textContent = "Сцена 1 из 5: в покое у камеры видны обложка и 6-полосная волна в стиле iPhone 16 Pro Max. Курсор раскрывает полный плеер.";

      schedule(1500, () => moveCursor(0, 18, false));
      schedule(2250, () => {
        setIslandState("state-expanded");
        moveCursor(156, 98, false);
      });
      schedule(3900, () => {
        moveCursor(156, 98, true);
        setTrack(1);
      });
    } else if (activeScene === 1) {
      // Сцена 2: Подключение AirPods Pro и Apple Watch
      setTrack(1);
      setIslandState("state-expanded");
      chipAirpods.textContent = "AirPods: поиск...";
      chipWatch.textContent = "Watch ⚡︎ 84%";
      moveCursor(-75, 145, false);
      sceneCaption.textContent = "Сцена 2 из 5: MyNotch считывает заряд левого, правого наушника и кейса AirPods по Bluetooth-маяку, а также заряд Apple Watch.";

      schedule(900, () => {
        chipAirpods.textContent = "AirPods 87% (L87 · R97 · Кейс 59%)";
        showToast("AirPods Pro подключены", "Левый 87% · Правый 97% · Кейс 59%");
      });
      schedule(4400, hideToast);
    } else if (activeScene === 2) {
      // Сцена 3: ИИ-агент Claude Code добавляет подписку через CLI -> обновление острова и бюджета
      setTrack(2);
      setIslandState("state-expanded");
      chipAirpods.textContent = "AirPods 87%";
      agentPopover.hidden = false;
      termTyped.textContent = "";
      termOutput.textContent = "";
      moveCursor(-30, 285, false);
      sceneCaption.textContent = "Сцена 3 из 5: агент Claude Code выполняет команду tools/mynotch-sub add, остров подхватывает JSON за секунду и проверяет лимит бюджета.";

      const cmd = 'tools/mynotch-sub add "Claude Pro" 20 --next 2026-12-17 --by "Claude Code"';
      if (demoPaused) {
        termTyped.textContent = cmd;
        termOutput.textContent = "saved Claude Pro (записано в ~/.mynotch/changelog.jsonl)";
        expSubTop.textContent = "⚠︎ Claude Pro · 20$ · завтра";
        expSubTop.classList.add("is-alert");
      } else {
        const stepMs = 28;
        for (let i = 1; i <= cmd.length; i++) {
          schedule(300 + i * stepMs, () => {
            termTyped.textContent = cmd.slice(0, i);
          });
        }
        const doneAt = 300 + cmd.length * stepMs + 250;
        schedule(doneAt, () => {
          termOutput.textContent = "saved Claude Pro (записано в ~/.mynotch/changelog.jsonl)";
          expSubTop.textContent = "⚠︎ Claude Pro · 20$ · завтра";
          expSubTop.classList.add("is-alert");
          showToast("Завтра списание: Claude Pro (20 $)", "Тихий режим 22:00..08:00 учтён");
        });
      }
    } else if (activeScene === 3) {
      // Сцена 4: Календарь EventKit, активная загрузка ~/Downloads и запуск Помодоро
      setTrack(0);
      setIslandState("state-expanded");
      chipAirpods.textContent = "AirPods 87%";
      chipMeeting.hidden = false;
      chipDownload.hidden = false;
      chipDownload.textContent = "MyNotch.zip · 34%";
      moveCursor(105, 148, false);
      sceneCaption.textContent = "Сцена 4 из 5: ближайшая встреча из Календаря, живой прогресс скачивания файла в ~/Downloads и запуск таймера Помодоро кликом.";

      schedule(1300, () => {
        moveCursor(105, 148, true);
        pomoActive = true;
        chipDownload.textContent = "MyNotch.zip · 76%";
      });
      schedule(2900, () => {
        chipDownload.textContent = "✓ MyNotch.zip · Готово";
        showToast("Загрузка завершена", "MyNotch.zip сохранён в ~/Downloads");
      });
    } else {
      // Сцена 5: Плавное сжатие острова за ручку без наложений
      setTrack(0);
      setIslandState("state-expanded");
      moveCursor(210, 212, false);
      sceneCaption.textContent = "Сцена 5 из 5: при уменьшении размера за угловую ручку подписка автоматически переносится в ряд чипов, исключая наезд на камеру и часы.";

      schedule(1400, () => {
        moveCursor(168, 178, true);
        setIslandState("state-compact-resize");
      });
      schedule(4200, () => {
        moveCursor(210, 212, false);
        setIslandState("state-expanded");
      });
    }
  }

  dockItems.forEach((btn) => {
    btn.addEventListener("click", () => {
      runScene(Number(btn.dataset.scene));
    });
  });

  function syncAutoplayUI() {
    autoplayBtn.setAttribute("aria-pressed", String(demoPaused));
    autoplayBtn.textContent = demoPaused ? "Запустить демо" : "Пауза демо";
    desktopStage.classList.toggle("wave-active", isPlaying && !demoPaused);
    if (demoPaused) clearSceneTimers();
  }

  autoplayBtn.addEventListener("click", () => {
    demoPaused = !demoPaused;
    syncAutoplayUI();
    if (!demoPaused) runScene(activeScene);
  });

  // Ручные кнопки внутри раскрытого острова
  document.getElementById("exp-prev").addEventListener("click", () => setTrack(trackIdx - 1));
  document.getElementById("exp-next").addEventListener("click", () => setTrack(trackIdx + 1));
  const expPlayBtn = document.getElementById("exp-play");
  const expPlaySvg = document.getElementById("exp-play-svg");
  expPlayBtn.addEventListener("click", () => {
    isPlaying = !isPlaying;
    expPlayBtn.setAttribute("aria-pressed", String(isPlaying));
    expPlaySvg.innerHTML = isPlaying
      ? '<path d="M5.5 3.5A1.5 1.5 0 0 1 7 5v6a1.5 1.5 0 0 1-3 0V5a1.5 1.5 0 0 1 1.5-1.5zm5 0A1.5 1.5 0 0 1 12 5v6a1.5 1.5 0 0 1-3 0V5a1.5 1.5 0 0 1 1.5-1.5z"/>'
      : '<path d="m11.596 8.697-6.363 3.692c-.54.313-1.233-.066-1.233-.697V4.308c0-.63.692-1.01 1.233-.696l6.363 3.692a.802.802 0 0 1 0 1.393z"/>';
    desktopStage.classList.toggle("wave-active", isPlaying && !demoPaused);
  });

  document.getElementById("exp-gear-btn").addEventListener("click", () => {
    document.getElementById("onboarding").scrollIntoView({ behavior: prefersReduced ? "auto" : "smooth" });
  });

  const expPinBtn = document.getElementById("exp-pin-btn");
  expPinBtn.addEventListener("click", () => {
    const next = expPinBtn.getAttribute("aria-pressed") !== "true";
    expPinBtn.setAttribute("aria-pressed", String(next));
    expPinBtn.classList.toggle("is-active", next);
  });

  chipPomo.addEventListener("click", () => {
    pomoActive = !pomoActive;
  });

  // Главный тикер прогресса сцен и часов
  setInterval(() => {
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    const ss = String(now.getSeconds()).padStart(2, "0");
    const compact = island.classList.contains("state-compact-resize");
    document.getElementById("exp-clock").textContent = compact ? `${hh}:${mm}` : `${hh}:${mm}:${ss}`;
    document.getElementById("stage-menubar-time").textContent = `${hh}:${mm}`;

    if (pomoActive && pomoRemaining > 0) {
      pomoRemaining -= 1;
    }
    const pm = String(Math.floor(pomoRemaining / 60)).padStart(2, "0");
    const ps = String(pomoRemaining % 60).padStart(2, "0");
    chipPomoText.textContent = (pomoActive ? "Пауза " : "Помодоро ") + `${pm}:${ps}`;

    if (!demoPaused) {
      sceneElapsedMs += 200;
      const pct = Math.min(100, (sceneElapsedMs / SCENE_DURATION_MS) * 100);
      progressBar.style.width = `${pct}%`;
      if (sceneElapsedMs >= SCENE_DURATION_MS) {
        runScene(activeScene + 1);
      }
    }
  }, 200);

  syncAutoplayUI();
  runScene(0);

  // 5. Интерактивная 3D-клавиатура хоткеев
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
  const profHotkey = document.getElementById("prof-hotkey");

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
      ? `Остров закреплён (${lbl}) · музыка и чипы открыты`
      : `Свёрнут у камеры · нажмите ${lbl}`;
    kbdStatus.textContent = miniPinned
      ? `Сработала комбинация ${lbl}: остров закреплён поверх всех окон.`
      : `Повторное нажатие ${lbl}: остров плавно свернулся обратно в вырез.`;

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
      profHotkey.value = currentHK;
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

  // 6. Конструктор готового профиля mynotch-backup.json (Empty / Loading / Error по R-27)
  const profTheme = document.getElementById("prof-theme");
  const profBudget = document.getElementById("prof-budget");
  const presetChips = Array.from(document.querySelectorAll(".preset-chip"));
  const customForm = document.getElementById("custom-sub-form");
  const cName = document.getElementById("c-name");
  const cPrice = document.getElementById("c-price");
  const cCurrency = document.getElementById("c-currency");
  const cNext = document.getElementById("c-next");

  const builderErr = document.getElementById("builder-error");
  const builderLoad = document.getElementById("builder-loading");
  const builderEmp = document.getElementById("builder-empty");
  const builderList = document.getElementById("builder-list");
  const builderTotal = document.getElementById("builder-total");
  const downloadProfileBtn = document.getElementById("download-profile-btn");
  const verifyFileInput = document.getElementById("verify-json-file");
  const resetPresetsBtn = document.getElementById("reset-presets-btn");

  const tomorrowISO = new Date(Date.now() + 86400 * 1000).toISOString().slice(0, 10);
  cNext.value = tomorrowISO;

  let profileSubs = [
    { name: "Claude Pro", price: 20, currency: "USD", cycle: "month", next: tomorrowISO, note: "", source: "профиль сайта" },
    { name: "ChatGPT Plus", price: 20, currency: "USD", cycle: "month", next: tomorrowISO, note: "", source: "профиль сайта" }
  ];

  function setBuilderError(msg) {
    if (!msg) {
      builderErr.hidden = true;
      builderErr.textContent = "";
    } else {
      builderErr.hidden = false;
      builderErr.textContent = "Ошибка: " + msg;
    }
  }

  function syncPresetChips() {
    presetChips.forEach((chip) => {
      const [pName] = chip.dataset.preset.split("|");
      const active = profileSubs.some((s) => s.name.toLowerCase() === pName.toLowerCase());
      chip.classList.toggle("is-on", active);
      chip.setAttribute("aria-pressed", String(active));
    });
  }

  function renderProfile() {
    syncPresetChips();
    builderList.innerHTML = "";
    const hasSubs = profileSubs.length > 0;
    builderEmp.hidden = hasSubs;
    resetPresetsBtn.disabled = !hasSubs;

    const spentRub = Math.round(profileSubs.reduce((sum, item) => {
      const rate = RUB_RATES[item.currency] || 1;
      const mult = item.cycle === "week" ? 52 / 12 : item.cycle === "year" ? 1 / 12 : 1;
      return sum + item.price * mult * rate;
    }, 0));

    const budgetRub = Number(profBudget.value) || 0;
    const over = budgetRub > 0 && spentRub > budgetRub;
    builderTotal.classList.toggle("is-over", over);
    builderTotal.textContent = budgetRub > 0
      ? (over
          ? `Итого в месяц: ${spentRub} ₽ из ${budgetRub} ₽ (превышение на ${spentRub - budgetRub} ₽)`
          : `Итого в месяц: ${spentRub} ₽ из ${budgetRub} ₽`)
      : `Итого в месяц: ${spentRub} ₽ (лимит не задан)`;

    profileSubs.forEach((item) => {
      const li = document.createElement("li");
      li.className = "builder-item";

      const info = document.createElement("div");
      info.className = "builder-item-info";

      const nm = document.createElement("span");
      nm.className = "builder-item-name";
      nm.textContent = `${item.name} · ${item.price} ${SYMBOLS[item.currency] || item.currency} / мес`;

      const sb = document.createElement("span");
      sb.className = "builder-item-sub";
      sb.textContent = `Следующее списание: ${item.next}`;

      info.appendChild(nm);
      info.appendChild(sb);

      const del = document.createElement("button");
      del.type = "button";
      del.className = "ghost-btn";
      del.setAttribute("aria-label", `Убрать ${item.name} из профиля`);
      del.textContent = "Убрать";
      del.addEventListener("click", () => {
        profileSubs = profileSubs.filter((x) => x.name.toLowerCase() !== item.name.toLowerCase());
        renderProfile();
      });

      li.appendChild(info);
      li.appendChild(del);
      builderList.appendChild(li);
    });
  }

  presetChips.forEach((chip) => {
    chip.addEventListener("click", () => {
      setBuilderError("");
      const [name, pr, cur, cyc] = chip.dataset.preset.split("|");
      const exists = profileSubs.some((s) => s.name.toLowerCase() === name.toLowerCase());
      if (exists) {
        profileSubs = profileSubs.filter((s) => s.name.toLowerCase() !== name.toLowerCase());
      } else {
        profileSubs.push({
          name,
          price: Number(pr),
          currency: cur,
          cycle: cyc,
          next: tomorrowISO,
          note: "",
          source: "профиль сайта"
        });
      }
      renderProfile();
    });
  });

  customForm.addEventListener("submit", (e) => {
    e.preventDefault();
    const name = cName.value.trim();
    const price = Number(cPrice.value);
    const currency = cCurrency.value;
    const next = cNext.value;

    if (!name) {
      setBuilderError("введите название сервиса перед добавлением.");
      cName.focus();
      return;
    }
    if (!Number.isFinite(price) || price <= 0) {
      setBuilderError("укажите цену больше нуля.");
      cPrice.focus();
      return;
    }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(next)) {
      setBuilderError("укажите корректную дату следующего списания.");
      cNext.focus();
      return;
    }

    setBuilderError("");
    const idx = profileSubs.findIndex((s) => s.name.toLowerCase() === name.toLowerCase());
    const rec = { name, price, currency, cycle: "month", next, note: "", source: "вручную" };
    if (idx >= 0) profileSubs[idx] = rec;
    else profileSubs.push(rec);
    cName.value = "";
    cPrice.value = "";
    renderProfile();
  });

  profBudget.addEventListener("input", renderProfile);

  resetPresetsBtn.addEventListener("click", () => {
    setBuilderError("");
    profileSubs = [];
    renderProfile();
  });

  verifyFileInput.addEventListener("change", () => {
    const file = verifyFileInput.files && verifyFileInput.files[0];
    if (!file) return;
    setBuilderError("");
    builderLoad.hidden = false;
    const reader = new FileReader();
    reader.onload = () => {
      builderLoad.hidden = true;
      try {
        const parsed = JSON.parse(String(reader.result || ""));
        const arr = Array.isArray(parsed) ? parsed : parsed.subscriptions;
        if (!Array.isArray(arr)) {
          throw new Error("файл не содержит массива подписок или профиля MyNotch.");
        }
        profileSubs = arr.map((it, i) => {
          if (!it || typeof it.name !== "string" || !it.name.trim()) {
            throw new Error(`в записи #${i + 1} отсутствует поле name.`);
          }
          const p = Number(it.price);
          if (!Number.isFinite(p) || p < 0) {
            throw new Error(`в записи «${it.name}» указана некорректная цена.`);
          }
          return {
            name: it.name.trim(),
            price: p,
            currency: String(it.currency || "USD").toUpperCase(),
            cycle: ["week", "month", "year"].includes(it.cycle) ? it.cycle : "month",
            next: /^\d{4}-\d{2}-\d{2}$/.test(String(it.next || "")) ? String(it.next) : tomorrowISO,
            note: String(it.note || ""),
            source: String(it.source || "импорт")
          };
        });
        if (parsed.settings && typeof parsed.settings.budget === "number") {
          profBudget.value = String(parsed.settings.budget);
        }
        renderProfile();
      } catch (err) {
        setBuilderError(err.message || "не удалось разобрать JSON. Проверьте запятые и кавычки.");
      }
      verifyFileInput.value = "";
    };
    reader.readAsText(file);
  });

  downloadProfileBtn.addEventListener("click", () => {
    trackEvent("download_starter_profile", { count: profileSubs.length });
    const bundle = {
      version: 2,
      settings: {
        width: 460,
        height: 215,
        pinned: false,
        showWings: true,
        autoTintWaveform: true,
        showEQ: true,
        showBattery: true,
        showClock: true,
        showPomodoro: true,
        showDownloads: true,
        theme: profTheme.value,
        accent: "green",
        budget: Number(profBudget.value) || 0,
        budgetCurrency: "RUB",
        convertCurrencies: true,
        notifyEnabled: true,
        quietEnabled: true,
        quietFrom: 22,
        quietTo: 8,
        calendarOn: true,
        devicesOn: true,
        updatesOn: true,
        monitor: -1,
        hotKey: profHotkey.value
      },
      subscriptions: profileSubs
    };
    const blob = new Blob([JSON.stringify(bundle, null, 2) + "\n"], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = "mynotch-backup.json";
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
  });

  renderProfile();
})();
