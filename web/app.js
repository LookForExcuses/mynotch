(function () {
  "use strict";

  const root = document.documentElement;
  const prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // 1. Тема оформления страницы (Тёмная Obsidian / Светлая Silver Unibody)
  const themeBtn = document.getElementById("theme-toggle");
  const savedTheme = localStorage.getItem("mynotch_theme");
  if (savedTheme === "light" || savedTheme === "dark") {
    root.setAttribute("data-theme", savedTheme);
  }

  function syncThemeButton() {
    const isLight = root.getAttribute("data-theme") === "light";
    themeBtn.setAttribute("aria-pressed", String(isLight));
    themeBtn.textContent = isLight ? "Тёмная тема" : "Светлая тема";
  }
  syncThemeButton();

  themeBtn.addEventListener("click", () => {
    const next = root.getAttribute("data-theme") === "light" ? "dark" : "light";
    root.setAttribute("data-theme", next);
    localStorage.setItem("mynotch_theme", next);
    syncThemeButton();
  });

  // 2. Мобильное меню (закрывается по клику и Escape)
  const menuBtn = document.getElementById("menu-toggle");
  const siteNav = document.getElementById("site-nav");

  function closeMobileNav() {
    siteNav.classList.remove("is-open");
    menuBtn.setAttribute("aria-expanded", "false");
  }

  menuBtn.addEventListener("click", () => {
    const open = siteNav.classList.toggle("is-open");
    menuBtn.setAttribute("aria-expanded", String(open));
  });

  siteNav.querySelectorAll("a").forEach((link) => {
    link.addEventListener("click", closeMobileNav);
  });

  // 3. Копирование команд с blur-morph обратной связью
  function morphLabel(el, nextText) {
    if (!el) return;
    el.classList.add("is-morphing");
    setTimeout(() => {
      el.textContent = nextText;
      el.classList.remove("is-morphing");
    }, 130);
  }

  async function copyToClipboard(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      await navigator.clipboard.writeText(text);
      return;
    }
    const ta = document.createElement("textarea");
    ta.value = text;
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    document.execCommand("copy");
    ta.remove();
  }

  const heroCopyBtn = document.getElementById("hero-copy-btn");
  const heroCopyLabel = document.getElementById("hero-copy-label");
  const installCmd = document.getElementById("hero-install-cmd").textContent.trim();

  heroCopyBtn.addEventListener("click", async () => {
    await copyToClipboard(installCmd);
    morphLabel(heroCopyLabel, "Скопировано");
    setTimeout(() => morphLabel(heroCopyLabel, "Копировать"), 1800);
  });

  // Модальное окно установки без блокировки Gatekeeper и проверки SHA-256
  const verifyModal = document.getElementById("verify-modal");
  const openVerifyBtn = document.getElementById("open-verify-modal");
  const closeVerifyBtn = document.getElementById("close-verify-modal");
  const modalCopyBtn = document.getElementById("modal-copy-btn");
  const modalXattrCmd = document.getElementById("modal-xattr-cmd");
  const modalXattrCopyBtn = document.getElementById("modal-xattr-copy-btn");
  const modalCopyStatus = document.getElementById("modal-copy-status");
  let lastTriggerEl = null;

  function openModal(statusHint) {
    lastTriggerEl = document.activeElement;
    verifyModal.hidden = false;
    modalCopyStatus.textContent = typeof statusHint === "string" ? statusHint : "";
    closeVerifyBtn.focus();
  }

  function closeModal() {
    if (verifyModal.hidden) return;
    verifyModal.hidden = true;
    modalCopyStatus.textContent = "";
    if (lastTriggerEl && typeof lastTriggerEl.focus === "function") {
      lastTriggerEl.focus();
    }
  }

  openVerifyBtn.addEventListener("click", () => openModal(""));
  closeVerifyBtn.addEventListener("click", closeModal);
  verifyModal.addEventListener("click", (e) => {
    if (e.target === verifyModal) closeModal();
  });

  document.querySelectorAll('a[href^="/api/download"], a[href="/downloads/MyNotch.zip"]').forEach((dlLink) => {
    dlLink.addEventListener("click", () => {
      openModal("Загрузка MyNotch.zip началась. Перенесите приложение в папку «Программы» по инструкции выше.");
    });
  });

  modalCopyBtn.addEventListener("click", async () => {
    await copyToClipboard(installCmd);
    modalCopyStatus.textContent = "Команда быстрой установки скопирована. Вставьте её в Терминал macOS.";
  });

  if (modalXattrCopyBtn && modalXattrCmd) {
    modalXattrCopyBtn.addEventListener("click", async () => {
      await copyToClipboard(modalXattrCmd.textContent.trim());
      modalCopyStatus.textContent = "Команда снятия карантина скопирована. Вставьте её в Терминал после переноса в Программы.";
    });
  }

  // 4. Пространственный динамический остров MyNotch v1.1.0 (4 пространства + парящая капсула + Stage Mode)
  const liveIsland = document.getElementById("live-island");
  const macbookScreen = document.getElementById("macbook-screen");
  const toggleGlassBtn = document.getElementById("toggle-glass-btn");
  const toggleExpandBtn = document.getElementById("toggle-expand-btn");
  const tourToggleBtn = document.getElementById("tour-toggle-btn");
  const stageFeedback = document.getElementById("stage-live-feedback");
  const modeTabs = Array.from(document.querySelectorAll(".mode-tab"));
  const modeOverlay = document.getElementById("mode-tablist-overlay");
  const capsuleBtns = Array.from(document.querySelectorAll("[data-ws-btn]"));

  const wsPanels = {
    home: document.getElementById("ws-home"),
    shelf: document.getElementById("ws-shelf"),
    studio: document.getElementById("ws-studio"),
    dev: document.getElementById("ws-dev")
  };
  const drawerLauncher = document.getElementById("drawer-launcher");
  const demoWindow = document.getElementById("stage-demo-window");
  const demoWinTitle = document.getElementById("demo-win-title");
  const demoWinBody = document.getElementById("demo-win-body");

  const stageOverlay = document.getElementById("stage-fullscreen-overlay");
  const openStageBtn = document.getElementById("open-stage-btn");
  const closeStageBtn = document.getElementById("close-stage-btn");
  const stageSpectrumBars = Array.from(document.querySelectorAll("#stage-spectrum-bars span"));

  const studioSubTele = document.getElementById("studio-sub-tele");
  const studioSubType = document.getElementById("studio-sub-type");
  const teleControls = document.getElementById("tele-controls");
  const typeControls = document.getElementById("type-controls");
  const telePane = document.getElementById("studio-tele-pane");
  const typePane = document.getElementById("studio-type-pane");

  const scaleBtn = document.getElementById("isl-scale-btn");
  const mbScalePill = document.getElementById("mb-scale-indicator");
  const pinBtn = document.getElementById("isl-pin-btn");
  const batteryRingsRow = document.getElementById("isl-battery-rings");
  const batteryCompactRow = document.getElementById("isl-battery-compact");

  const TRACKS = [
    {
      title: "Emerald Rush",
      artist: "Jon Hopkins",
      player: "Apple Music",
      tint: "#59d499",
      art: "linear-gradient(135deg, #59d499 0%, #14532d 58%, #071910 100%)",
      lrc: [
        "Breathe into the quiet pulse",
        "Emerald light across the liquid glass",
        "Signals waking in the night"
      ]
    },
    {
      title: "Veridis Quo",
      artist: "Daft Punk",
      player: "Apple Music",
      tint: "#60a5fa",
      art: "linear-gradient(135deg, #60a5fa 0%, #1e3a8a 58%, #0b132b 100%)",
      lrc: [
        "Digital horizon opens slow",
        "Silver keys inside the midnight frame",
        "Every chord resolves in motion"
      ]
    },
    {
      title: "Nightcall",
      artist: "Kavinsky",
      player: "Spotify",
      tint: "#f472b6",
      art: "linear-gradient(135deg, #f472b6 0%, #701a75 58%, #1f0826 100%)",
      lrc: [
        "City neon sliding on the hood",
        "Tell you something underneath the lens",
        "Steady pulse along the coastal road"
      ]
    }
  ];

  const MODE_DESCRIPTIONS = [
    "Пространство «Пульт»: пословная .lrc лирика, тактильные ползунки звука и яркости, мини-док избранных программ и кнопка полноэкранной сцены Stage Mode.",
    "Пространство «Буфер 2.0»: конвертируйте shot-4k.heic в PNG, очистите EXIF/GPS, склейте 2 PDF или перетащите карточку прямо в Telegram в Dock.",
    "Пространство «Студия · Телесуфлёр»: текст сценария плывёт строго под объективом веб-камеры с умной автопаузой по голосу.",
    "Пространство «Студия · Печатная машинка»: печатайте в поле ниже, световой луч лампы и каретка следуют за вашим курсором с лимитом 915 знаков под Telegram.",
    "Пространство «Агенты и Рынок»: живая 3-строчная лента Claude Code с токенами и ценой сессии, вход в звонок Meet и закрепление тикера BTC/SOL на крыле выреза.",
    "Лаунчер ⌥Space и менеджер окон: считайте валюты и проценты или раскладывайте окна по циклу 1/2 → 2/3 → 1/3 вместо Rectangle."
  ];

  let activeMode = 0;
  let activeWorkspace = "home";
  let islandExpanded = true;
  let islandPinned = true;
  let liquidGlassOn = true;
  let is4KScaled = false;
  let trackIndex = 0;
  let isPlaying = true;
  let eqStyle = "bars";
  let tourActive = false;
  let tourTimer = null;

  function syncClipPathOverlay() {
    if (!modeOverlay || !modeTabs[activeMode]) return;
    const listEl = document.getElementById("mode-tablist");
    const tabEl = modeTabs[activeMode];
    const totalW = listEl.scrollWidth || 1;
    const leftPct = (tabEl.offsetLeft / totalW) * 100;
    const rightPct = Math.max(0, 100 - ((tabEl.offsetLeft + tabEl.offsetWidth) / totalW) * 100);
    modeOverlay.style.clipPath = `inset(0 ${rightPct.toFixed(2)}% 0 ${leftPct.toFixed(2)}% round 8px)`;
  }

  function closeStageOverlay() {
    if (!stageOverlay || stageOverlay.hidden) return;
    stageOverlay.hidden = true;
    stageFeedback.textContent = "Полноэкранная сцена Stage Mode свёрнута обратно в вырез.";
  }

  function openStageOverlay() {
    if (!stageOverlay) return;
    stageOverlay.hidden = false;
    stageFeedback.textContent = "Открыт полноэкранный Stage Mode: контурное свечение экрана и пословная лирика в такт CoreAudio vDSP (нажмите Esc для выхода).";
  }

  function setStudioSubmode(sub) {
    const isType = sub === "typewriter";
    studioSubTele.classList.toggle("is-accent", !isType);
    studioSubTele.setAttribute("aria-pressed", String(!isType));
    studioSubType.classList.toggle("is-accent", isType);
    studioSubType.setAttribute("aria-pressed", String(isType));
    teleControls.hidden = isType;
    typeControls.hidden = !isType;
    telePane.hidden = isType;
    typePane.hidden = !isType;
  }

  function setWorkspace(ws, showLauncher = false) {
    activeWorkspace = ws;
    Object.entries(wsPanels).forEach(([key, panel]) => {
      if (panel) panel.hidden = key !== ws;
    });
    if (drawerLauncher) drawerLauncher.hidden = !showLauncher;
    if (demoWindow) demoWindow.hidden = !showLauncher;

    capsuleBtns.forEach((btn) => {
      const target = btn.dataset.wsBtn;
      const on = showLauncher ? target === "launcher" : target === ws;
      btn.classList.toggle("is-active", on);
      btn.setAttribute("aria-pressed", String(on));
    });
  }

  function setExpanded(nextExpanded) {
    islandExpanded = nextExpanded;
    if (!islandExpanded) closeStageOverlay();
    liveIsland.classList.toggle("is-expanded", islandExpanded);
    toggleExpandBtn.setAttribute("aria-pressed", String(islandExpanded));
    toggleExpandBtn.textContent = islandExpanded ? "Свернуть в вырез" : "Раскрыть остров";
  }

  function setScale4K(on) {
    is4KScaled = on;
    liveIsland.classList.toggle("is-4k-scaled", is4KScaled);
    scaleBtn.classList.toggle("is-4k", is4KScaled);
    scaleBtn.setAttribute("aria-pressed", String(is4KScaled));
    scaleBtn.textContent = is4KScaled ? "135% · 4K" : "100%";
    mbScalePill.hidden = !is4KScaled;
  }

  function applyMode(idx, focusTab = false) {
    activeMode = (idx + modeTabs.length) % modeTabs.length;
    modeTabs.forEach((btn, i) => {
      const sel = i === activeMode;
      btn.classList.toggle("is-active", sel);
      btn.setAttribute("aria-selected", String(sel));
      btn.setAttribute("tabindex", sel ? "0" : "-1");
      if (sel && focusTab) btn.focus();
    });
    syncClipPathOverlay();
    closeStageOverlay();
    setExpanded(true);

    if (activeMode === 0) {
      setWorkspace("home", false);
    } else if (activeMode === 1) {
      setWorkspace("shelf", false);
    } else if (activeMode === 2) {
      setWorkspace("studio", false);
      setStudioSubmode("teleprompter");
    } else if (activeMode === 3) {
      setWorkspace("studio", false);
      setStudioSubmode("typewriter");
    } else if (activeMode === 4) {
      setWorkspace("dev", false);
    } else {
      setWorkspace("home", true);
    }

    stageFeedback.textContent = MODE_DESCRIPTIONS[activeMode];
  }

  modeTabs.forEach((btn, idx) => {
    btn.addEventListener("click", () => {
      stopTour();
      applyMode(idx, false);
    });
    btn.addEventListener("keydown", (e) => {
      if (e.key === "ArrowRight") { e.preventDefault(); stopTour(); applyMode(idx + 1, true); }
      else if (e.key === "ArrowLeft") { e.preventDefault(); stopTour(); applyMode(idx - 1, true); }
      else if (e.key === "Home") { e.preventDefault(); stopTour(); applyMode(0, true); }
      else if (e.key === "End") { e.preventDefault(); stopTour(); applyMode(modeTabs.length - 1, true); }
    });
  });

  // Нижняя парящая капсула в 6pt под островом
  capsuleBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      stopTour();
      const target = btn.dataset.wsBtn;
      if (target === "home") applyMode(0, false);
      else if (target === "shelf") applyMode(1, false);
      else if (target === "studio") applyMode(2, false);
      else if (target === "dev") applyMode(4, false);
      else if (target === "launcher") applyMode(5, false);
    });
  });

  window.addEventListener("resize", syncClipPathOverlay);
  requestAnimationFrame(syncClipPathOverlay);

  // Переключатель темы поверхности Liquid Glass / Classic Black
  toggleGlassBtn.addEventListener("click", () => {
    liquidGlassOn = !liquidGlassOn;
    liveIsland.classList.toggle("is-liquid-glass", liquidGlassOn);
    toggleGlassBtn.setAttribute("aria-pressed", String(liquidGlassOn));
    toggleGlassBtn.textContent = liquidGlassOn ? "Стекло: вкл" : "Стекло: выкл";
    stageFeedback.textContent = liquidGlassOn
      ? "Включена тема «Жидкое стекло» (NSVisualEffectView с глухим чёрным воротником камеры и контрастом WCAG AA)."
      : "Включена тема «Classic Black»: абсолютное слияние с физической чёлкой MacBook.";
  });

  liveIsland.addEventListener("mouseenter", () => {
    if (!islandExpanded) {
      setExpanded(true);
      stageFeedback.textContent = "Остров раскрылся при наведении на вырез камеры.";
    }
  });

  liveIsland.addEventListener("mouseleave", () => {
    if (!islandPinned && islandExpanded) {
      setExpanded(false);
    }
  });

  toggleExpandBtn.addEventListener("click", () => {
    stopTour();
    setExpanded(!islandExpanded);
    stageFeedback.textContent = islandExpanded
      ? "Остров раскрыт: доступны 4 пространства и парящая капсула режимов."
      : "Свёрнутый режим (высота 34 pt, дружит со Snowtop): крылья музыки, закреплённый тикер и тонкий Live Activity Edge Glow.";
  });

  function stopTour() {
    if (!tourActive) return;
    tourActive = false;
    clearInterval(tourTimer);
    tourTimer = null;
    tourToggleBtn.setAttribute("aria-pressed", "false");
    tourToggleBtn.textContent = "Авто-обзор: выкл";
  }

  tourToggleBtn.addEventListener("click", () => {
    if (tourActive) {
      stopTour();
    } else {
      tourActive = true;
      tourToggleBtn.setAttribute("aria-pressed", "true");
      tourToggleBtn.textContent = "Пауза обзора";
      applyMode((activeMode + 1) % modeTabs.length, false);
      tourTimer = setInterval(() => {
        applyMode((activeMode + 1) % modeTabs.length, false);
      }, 4200);
    }
  });

  scaleBtn.addEventListener("click", () => {
    stopTour();
    setScale4K(!is4KScaled);
    stageFeedback.textContent = is4KScaled
      ? "Включён пресет 135% для 4K-мониторов: векторная вёрстка увеличивается без размытия."
      : "Масштаб интерфейса возвращён к стандартным 100%.";
  });

  pinBtn.addEventListener("click", () => {
    islandPinned = !islandPinned;
    pinBtn.classList.toggle("is-pinned", islandPinned);
    pinBtn.setAttribute("aria-pressed", String(islandPinned));
    stageFeedback.textContent = islandPinned
      ? "Остров закреплён поверх окон."
      : "Остров откреплён: уведите курсор с выреза, чтобы он свернулся.";
  });

  // Музыка, скраб-бар, пословная лирика и Stage Mode
  const wingArt = document.getElementById("wing-album-art");
  const mainArt = document.getElementById("isl-album-art");
  const titleEl = document.getElementById("isl-track-title");
  const artistEl = document.getElementById("isl-track-artist");
  const playerPill = document.getElementById("isl-player-pill");
  const mbApp = document.getElementById("mb-active-app");
  const playBtn = document.getElementById("isl-play-btn");
  const scrubRange = document.getElementById("isl-scrub-range");
  const timeCur = document.getElementById("isl-time-cur");
  const lrcPrev = document.getElementById("lrc-line-prev");
  const lrcActive = document.getElementById("lrc-line-active");
  const lrcNext = document.getElementById("lrc-line-next");
  const stageMainLyric = document.getElementById("stage-lyric-main");

  function fmtSec(sec) {
    const s = Math.max(0, Math.floor(sec));
    return `${String(Math.floor(s / 60)).padStart(2, "0")}:${String(s % 60).padStart(2, "0")}`;
  }

  function renderWordByWordLine(line, frac) {
    const words = line.split(" ");
    const litCount = Math.max(1, Math.round(frac * words.length));
    lrcActive.innerHTML = "";
    words.forEach((w, i) => {
      const sp = document.createElement("span");
      if (i < litCount) sp.className = "is-lit";
      sp.textContent = i < words.length - 1 ? `${w} ` : w;
      lrcActive.appendChild(sp);
    });
    if (stageMainLyric) stageMainLyric.textContent = line.toUpperCase();
  }

  function applyTrack(nextIdx) {
    trackIndex = (nextIdx + TRACKS.length) % TRACKS.length;
    const tr = TRACKS[trackIndex];
    liveIsland.style.setProperty("--island-tint", tr.tint);
    wingArt.style.background = tr.art;
    mainArt.style.background = tr.art;
    titleEl.textContent = tr.title;
    artistEl.textContent = tr.artist;
    playerPill.textContent = tr.player;
    mbApp.textContent = tr.player;
    lrcPrev.textContent = tr.lrc[0];
    lrcNext.textContent = tr.lrc[2];
    renderWordByWordLine(tr.lrc[1], Number(scrubRange.value) / 200);
  }
  applyTrack(0);

  scrubRange.addEventListener("input", () => {
    const v = Number(scrubRange.value);
    timeCur.textContent = fmtSec(v);
    renderWordByWordLine(TRACKS[trackIndex].lrc[1], v / 200);
    stageFeedback.textContent = `Перемотка трека: ${fmtSec(v)} из 03:20 (пословная подсветка .lrc синхронизирована).`;
  });

  document.getElementById("isl-prev-btn").addEventListener("click", () => {
    applyTrack(trackIndex - 1);
    stageFeedback.textContent = `Переключён трек: ${TRACKS[trackIndex].title} (${TRACKS[trackIndex].player}).`;
  });

  document.getElementById("isl-next-btn").addEventListener("click", () => {
    applyTrack(trackIndex + 1);
    stageFeedback.textContent = `Переключён трек: ${TRACKS[trackIndex].title} (${TRACKS[trackIndex].player}).`;
  });

  playBtn.addEventListener("click", () => {
    isPlaying = !isPlaying;
    playBtn.setAttribute("aria-pressed", String(isPlaying));
    playBtn.textContent = isPlaying ? "⏸" : "▶";
    stageFeedback.textContent = isPlaying
      ? "Воспроизведение активно: CoreAudio Process Tap анализирует спектр в 60 FPS."
      : "Музыка на паузе: аудиозахват полностью отключён (0% нагрузки на CPU).";
  });

  openStageBtn.addEventListener("click", openStageOverlay);
  closeStageBtn.addEventListener("click", closeStageOverlay);

  document.querySelectorAll("[data-stage-pick]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const style = btn.dataset.stagePick;
      stageOverlay.setAttribute("data-stage-style", style);
      document.querySelectorAll("[data-stage-pick]").forEach((b) => {
        const on = b === btn;
        b.classList.toggle("is-active", on);
        b.setAttribute("aria-pressed", String(on));
      });
      stageFeedback.textContent = `Стиль полноэкранной сцены Stage Mode: «${btn.textContent}».`;
    });
  });

  // Тактильные слайдеры Громкости и Яркости
  const volSlider = document.getElementById("slider-vol");
  const volVal = document.getElementById("slider-vol-val");
  const briSlider = document.getElementById("slider-bri");
  const briVal = document.getElementById("slider-bri-val");

  volSlider.addEventListener("input", () => {
    volVal.textContent = `${volSlider.value}%`;
    stageFeedback.textContent = `Системная громкость CoreAudio: ${volSlider.value}% (с тактильным откликом NSHapticFeedbackManager).`;
  });

  briSlider.addEventListener("input", () => {
    briVal.textContent = `${briSlider.value}%`;
    const filt = 0.72 + (Number(briSlider.value) / 100) * 0.28;
    macbookScreen.style.filter = `brightness(${filt.toFixed(2)})`;
    stageFeedback.textContent = `Яркость дисплея DisplayServices: ${briSlider.value}%.`;
  });

  // Мини-док быстрого пуска избранных программ в Пульте (v1.1.0)
  document.querySelectorAll("[data-qapp]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const app = btn.dataset.qapp;
      mbApp.textContent = app;
      stageFeedback.textContent = `Быстрый пуск из мини-дока Пульта: активировано приложение ${app}.`;
    });
  });

  // 4 стиля эквалайзера
  const eqBtns = Array.from(document.querySelectorAll(".eq-style-btn"));
  const mainEqBars = document.getElementById("main-eq-bars");
  const mainEqRing = document.getElementById("main-eq-ring");

  eqBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      eqStyle = btn.dataset.eq;
      liveIsland.setAttribute("data-eq-style", eqStyle);
      eqBtns.forEach((b) => {
        const on = b === btn;
        b.classList.toggle("is-selected", on);
        b.setAttribute("aria-pressed", String(on));
      });
      const isRing = eqStyle === "ring";
      mainEqBars.hidden = isRing;
      mainEqRing.hidden = !isRing;
      stageFeedback.textContent = `Стиль эквалайзера переключён на «${btn.textContent}».`;
    });
  });

  document.querySelectorAll("[data-ring-toggle]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const showCompact = !batteryRingsRow.hidden;
      batteryRingsRow.hidden = showCompact;
      batteryCompactRow.hidden = !showCompact;
      stageFeedback.textContent = showCompact
        ? "Включён компактный режим заряда (проценты + зелёная точка зарядки)."
        : "Включены зелёные кольца заряда в стиле виджета macOS.";
    });
  });

  // ПРОСТРАНСТВО 2: Буфер 2.0, фильтр поиска, конвертер HEIC -> PNG, очистка EXIF, склейка PDF и Shake-to-Shelf
  const shelfSearchInput = document.getElementById("shelf-search-input");
  const shelfCards = Array.from(document.querySelectorAll(".v11-clip-card"));
  const convertPngBtn = document.getElementById("convert-png-btn");
  const stripExifBtn = document.getElementById("strip-exif-btn");
  const airdropDemoBtn = document.getElementById("airdrop-demo-btn");
  const heicName = document.getElementById("heic-card-name");
  const heicMeta = document.getElementById("heic-card-meta");
  const mergePdfBtn = document.getElementById("merge-pdf-btn");
  const pdfCardName = document.getElementById("pdf-card-name");
  const pdfCardMeta = document.getElementById("pdf-card-meta");
  const shakeDemoBtn = document.getElementById("shake-demo-btn");
  const copyHexCardBtn = document.getElementById("copy-hex-card-btn");

  shelfSearchInput.addEventListener("input", () => {
    const q = shelfSearchInput.value.trim().toLowerCase();
    shelfCards.forEach((card) => {
      const hay = (card.dataset.clipText || "").toLowerCase();
      card.hidden = q.length > 0 && !hay.includes(q);
    });
  });

  let pngDone = false;
  let exifDone = false;
  function syncHeicCard() {
    heicName.textContent = pngDone ? "shot-4k.png" : "shot-4k.heic";
    const fmt = pngDone ? "1.4 МБ · PNG" : "3.8 МБ · HEIC";
    const gps = exifDone ? "БЕЗ EXIF" : "GPS";
    heicMeta.textContent = `${fmt} · ${gps}`;
    convertPngBtn.closest(".v11-clip-card").classList.toggle("is-converted", pngDone || exifDone);
  }

  convertPngBtn.addEventListener("click", () => {
    pngDone = true;
    syncHeicCard();
    convertPngBtn.textContent = "PNG готов";
    stageFeedback.textContent = "ImageIO конвертировал shot-4k.heic в shot-4k.png прямо на Полке острова.";
  });

  stripExifBtn.addEventListener("click", () => {
    exifDone = true;
    syncHeicCard();
    stripExifBtn.textContent = "Чисто";
    stageFeedback.textContent = "Из изображения удалены GPS-координаты, серийный номер камеры и словари EXIF/IPTC.";
  });

  airdropDemoBtn.addEventListener("click", () => {
    stageFeedback.textContent = `Открыто системное окно NSSharingService AirDrop для ${heicName.textContent}.`;
  });

  mergePdfBtn.addEventListener("click", () => {
    pdfCardName.textContent = "merged-v1.1.pdf";
    pdfCardMeta.textContent = "Склеен PDFKit · 2 стр.";
    mergePdfBtn.textContent = "PDF склеен";
    stageFeedback.textContent = "PDFKit объединил part-1.pdf и part-2.pdf в единый документ merged-v1.1.pdf на Полке.";
  });

  shakeDemoBtn.addEventListener("click", () => {
    liveIsland.animate(
      [
        { transform: "translateX(0)" },
        { transform: "translateX(-10px)" },
        { transform: "translateX(10px)" },
        { transform: "translateX(-6px)" },
        { transform: "translateX(0)" }
      ],
      { duration: 360, easing: "ease-out" }
    );
    stageFeedback.textContent = "Жест Shake-to-Shelf: 3 быстрых взмаха перетаскиваемым файлом в любой точке 4K-экрана сами раскрывают Полку.";
  });

  copyHexCardBtn.addEventListener("click", async () => {
    await copyToClipboard("#59D499");
    copyHexCardBtn.textContent = "Скопировано";
    setTimeout(() => { copyHexCardBtn.textContent = "Скопировать #HEX"; }, 1500);
    stageFeedback.textContent = "Цвет #59D499 скопирован в буфер обмена (или перетащите плашку прямо в Figma).";
  });

  // Прямой Drag & Drop стопки в Dock
  const dragHandle = document.getElementById("drag-stack-handle");
  const floatingStack = document.getElementById("floating-drag-stack");
  const dockApps = Array.from(document.querySelectorAll(".dock-app"));
  const dockCounts = { Finder: 0, Telegram: 0 };

  function deliverFilesToDock(appName) {
    const targetName = appName === "Finder" ? "Finder" : "Telegram";
    dockCounts[targetName] = (dockCounts[targetName] || 0) + 3;
    const badge = document.getElementById(`badge-${targetName}`);
    if (badge) {
      badge.textContent = `+${dockCounts[targetName]}`;
      badge.hidden = false;
    }
    const targetBtn = dockApps.find((b) => b.dataset.dockApp === targetName);
    if (targetBtn) {
      targetBtn.classList.add("is-drop-hover");
      setTimeout(() => targetBtn.classList.remove("is-drop-hover"), 420);
    }
    stageFeedback.textContent = `Карточка файлов передана через UniversalClipDragNSView прямо в ${targetName} в Dock.`;
  }

  let dragState = null;
  dragHandle.addEventListener("pointerdown", (e) => {
    if (e.button !== 0 && e.pointerType === "mouse") return;
    const rect = dragHandle.getBoundingClientRect();
    dragState = {
      pointerId: e.pointerId,
      startX: e.clientX,
      startY: e.clientY,
      offsetX: e.clientX - rect.left,
      offsetY: e.clientY - rect.top,
      moved: false
    };
    dragHandle.setPointerCapture(e.pointerId);
  });

  dragHandle.addEventListener("pointermove", (e) => {
    if (!dragState || e.pointerId !== dragState.pointerId) return;
    const dist = Math.hypot(e.clientX - dragState.startX, e.clientY - dragState.startY);
    if (!dragState.moved && dist > 7) {
      dragState.moved = true;
      floatingStack.hidden = false;
    }
    if (dragState.moved) {
      const x = e.clientX - dragState.offsetX;
      const y = e.clientY - dragState.offsetY;
      floatingStack.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0) rotate(-2deg)`;
      dockApps.forEach((appBtn) => {
        const r = appBtn.getBoundingClientRect();
        const over = e.clientX >= r.left - 12 && e.clientX <= r.right + 12 && e.clientY >= r.top - 16 && e.clientY <= r.bottom + 12;
        appBtn.classList.toggle("is-drop-hover", over);
      });
    }
  });

  function finishPointerDrag(e) {
    if (!dragState || e.pointerId !== dragState.pointerId) return;
    const wasMoved = dragState.moved;
    dragState = null;
    floatingStack.hidden = true;
    let hitApp = null;
    dockApps.forEach((appBtn) => {
      const r = appBtn.getBoundingClientRect();
      const over = e.clientX >= r.left - 14 && e.clientX <= r.right + 14 && e.clientY >= r.top - 18 && e.clientY <= r.bottom + 14;
      appBtn.classList.remove("is-drop-hover");
      if (over) hitApp = appBtn.dataset.dockApp;
    });
    if (wasMoved) deliverFilesToDock(hitApp || "Telegram");
  }

  dragHandle.addEventListener("pointerup", finishPointerDrag);
  dragHandle.addEventListener("pointercancel", finishPointerDrag);
  dragHandle.addEventListener("click", () => deliverFilesToDock("Telegram"));

  dockApps.forEach((btn) => {
    btn.addEventListener("click", () => {
      const app = btn.dataset.dockApp;
      if (activeWorkspace === "shelf" && (app === "Telegram" || app === "Finder")) {
        deliverFilesToDock(app);
      } else {
        stageFeedback.textContent = `${app} в Dock принимает текст, скриншоты и файлы, перетащенные прямо из выреза MyNotch.`;
      }
    });
  });

  // ПРОСТРАНСТВО 3: Студия (Телесуфлёр + Печатная машинка со световым конусом)
  const telePlayBtn = document.getElementById("tele-play-btn");
  const teleVoiceBtn = document.getElementById("tele-voice-btn");
  const teleLinesEls = [
    document.getElementById("tele-line-0"),
    document.getElementById("tele-line-1"),
    document.getElementById("tele-line-2")
  ];
  const TELE_SCRIPT = [
    "Смотрите прямо в объектив веб-камеры MacBook:",
    "текст сценария плавно идёт под самой линзой,",
    "и автоматически ждёт, когда вы делаете паузу в речи.",
    "Перед записью можно в один клик проверить кадр и свет.",
    "Никаких бегающих глаз в сторону второго монитора."
  ];
  let telePlaying = true;
  let teleVoiceOn = true;
  let teleIdx = 1;

  studioSubTele.addEventListener("click", () => {
    setStudioSubmode("teleprompter");
    stageFeedback.textContent = "Включён телесуфлёр под веб-камерой.";
  });

  studioSubType.addEventListener("click", () => {
    setStudioSubmode("typewriter");
    stageFeedback.textContent = "Включена печатная машинка со световым конусом лампы.";
  });

  telePlayBtn.addEventListener("click", () => {
    telePlaying = !telePlaying;
    telePlayBtn.setAttribute("aria-pressed", String(telePlaying));
    telePlayBtn.textContent = telePlaying ? "Пауза" : "Старт";
    stageFeedback.textContent = telePlaying ? "Прокрутка телесуфлёра запущена." : "Телесуфлёр на паузе.";
  });

  teleVoiceBtn.addEventListener("click", () => {
    teleVoiceOn = !teleVoiceOn;
    teleVoiceBtn.classList.toggle("is-accent", teleVoiceOn);
    teleVoiceBtn.setAttribute("aria-pressed", String(teleVoiceOn));
    teleVoiceBtn.textContent = teleVoiceOn ? "Авто-речь: вкл" : "Авто-речь: выкл";
    stageFeedback.textContent = teleVoiceOn
      ? "Умная пауза по микрофону AVAudioEngine активна: суфлёр ждёт, когда вы молчите."
      : "Включена равномерная моторизованная прокрутка текста.";
  });

  const typeInput = document.getElementById("typewriter-input");
  const typeCone = document.getElementById("typewriter-cone");
  const carriageKnob = document.getElementById("carriage-knob");
  const typeCharCount = document.getElementById("type-char-count");

  function syncTypewriterSpotlight() {
    const val = typeInput.value || "";
    const pos = typeof typeInput.selectionStart === "number" ? typeInput.selectionStart : val.length;
    const col = pos % 56;
    const pct = Math.min(88, Math.max(12, 12 + (col / 56) * 76));
    typeCone.style.setProperty("--cone-x", `${pct.toFixed(1)}%`);
    carriageKnob.style.left = `calc(${pct.toFixed(1)}% - 17px)`;
    typeCharCount.textContent = `${val.length} / 915 · ТГ`;
  }
  syncTypewriterSpotlight();
  typeInput.addEventListener("input", syncTypewriterSpotlight);
  typeInput.addEventListener("click", syncTypewriterSpotlight);
  typeInput.addEventListener("keyup", syncTypewriterSpotlight);

  document.querySelectorAll("[data-paper]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const paper = btn.dataset.paper;
      typePane.setAttribute("data-paper", paper);
      document.querySelectorAll("[data-paper]").forEach((b) => b.classList.toggle("is-active", b === btn));
      stageFeedback.textContent = `Фактура печатной машинки переключена на «${btn.textContent}» (контраст проверен по WCAG AA).`;
    });
  });

  // ПРОСТРАНСТВО 4: Агенты, звонки и закрепление тикеров на крыле выреза
  const focusIdeBtn = document.getElementById("focus-ide-btn");
  const joinCallBtn = document.getElementById("join-call-btn");
  const wingTickerPill = document.getElementById("wing-ticker-pill");

  focusIdeBtn.addEventListener("click", () => {
    mbApp.textContent = "Cursor";
    stageFeedback.textContent = "Активировано окно IDE, где работает агент Claude Code (14.2K tok · $0.42).";
  });

  joinCallBtn.addEventListener("click", () => {
    stageFeedback.textContent = "Ссылка встречи распознана через EventKit: открыт видеозвонок Google Meet.";
  });

  document.querySelectorAll("[data-pin-ticker]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const val = btn.dataset.pinTicker;
      const already = btn.classList.contains("is-pinned-wing");
      document.querySelectorAll("[data-pin-ticker]").forEach((b) => b.classList.remove("is-pinned-wing"));
      if (already) {
        wingTickerPill.hidden = true;
        stageFeedback.textContent = "Тикер снят с крыла свёрнутого выреза.";
      } else {
        btn.classList.add("is-pinned-wing");
        wingTickerPill.textContent = val;
        wingTickerPill.hidden = false;
        stageFeedback.textContent = `Тикер «${val}» закреплён на крыле выреза (нажмите «Свернуть в вырез», чтобы увидеть его рядом с камерой).`;
      }
    });
  });

  // Лаунчер ⌥Space и раскладка окон Rectangle
  const calcInput = document.getElementById("isl-calc-input");
  const calcResult = document.getElementById("isl-calc-result");
  const calcCopyBtn = document.getElementById("isl-calc-copy-btn");
  const DEMO_RATES = { USD: 1, USDT: 1, EUR: 1.09, RUB: 1 / 96.5, BTC: 98420, ETH: 3450, SOL: 214.8 };

  function evaluateLauncherDemo(raw) {
    const q = (raw || "").trim();
    if (!q) return "Поиск программ…";
    const conv = q.replace(",", ".").match(/^([0-9]+(?:\.[0-9]+)?)\s*(usd|usdt|eur|rub|руб|btc|eth|sol)\s*(?:to|in|в|->)\s*(usd|usdt|eur|rub|руб|btc|eth|sol)$/i);
    if (conv) {
      const amt = parseFloat(conv[1]);
      const norm = (t) => (t.toLowerCase() === "руб" ? "RUB" : t.toUpperCase());
      const from = norm(conv[2]);
      const to = norm(conv[3]);
      const usdVal = amt * (DEMO_RATES[from] || 1);
      const out = usdVal / (DEMO_RATES[to] || 1);
      const digits = (to === "BTC" || to === "ETH") ? 5 : 0;
      return `= ${out.toLocaleString("ru-RU", { maximumFractionDigits: digits })} ${to}`;
    }
    const pct = q.replace(",", ".").match(/^([0-9]+(?:\.[0-9]+)?)\s*([+-])\s*([0-9]+(?:\.[0-9]+)?)\s*%$/);
    if (pct) {
      const base = parseFloat(pct[1]);
      const p = parseFloat(pct[3]);
      const res = pct[2] === "+" ? base * (1 + p / 100) : base * (1 - p / 100);
      return `= ${res.toLocaleString("ru-RU", { maximumFractionDigits: 2 })}`;
    }
    if (/^[0-9+\-*/().\s]+$/.test(q) && /[+\-*/]/.test(q)) {
      try {
        const val = Function(`"use strict"; return (${q});`)();
        if (typeof val === "number" && Number.isFinite(val)) {
          return `= ${val.toLocaleString("ru-RU", { maximumFractionDigits: 4 })}`;
        }
      } catch (_) {}
    }
    return `Открыть «${q.slice(0, 16)}» ↵`;
  }

  calcInput.addEventListener("input", () => {
    calcResult.textContent = evaluateLauncherDemo(calcInput.value);
  });

  calcCopyBtn.addEventListener("click", async () => {
    const clean = calcResult.textContent.replace(/^=\s*/, "");
    await copyToClipboard(clean);
    stageFeedback.textContent = `Результат лаунчера «${clean}» скопирован в буфер обмена.`;
  });

  let leftCycleStep = 0;
  const LEFT_CYCLE = [
    { cls: "is-left-half", label: "Левая 1/2 (⌃⌥←)" },
    { cls: "is-left-twothirds", label: "Левые 2/3 (повтор ⌃⌥←)" },
    { cls: "is-left-third", label: "Левая 1/3 (3-е нажатие ⌃⌥←)" }
  ];

  document.querySelectorAll("[data-win-snap]").forEach((btn) => {
    btn.addEventListener("click", () => {
      demoWindow.hidden = false;
      document.querySelectorAll("[data-win-snap]").forEach((b) => b.classList.toggle("is-active", b === btn));
      const mode = btn.dataset.winSnap;
      demoWindow.className = "stage-demo-window";
      if (mode === "left") {
        const step = LEFT_CYCLE[leftCycleStep % LEFT_CYCLE.length];
        leftCycleStep += 1;
        demoWindow.classList.add(step.cls);
        demoWinTitle.textContent = `Терминал · ${step.label}`;
        demoWinBody.textContent = "Как в Rectangle: повторное нажатие ⌃⌥← циклически меняет ширину 1/2 → 2/3 → 1/3 через AXUIElement.";
      } else if (mode === "right") {
        leftCycleStep = 0;
        demoWindow.classList.add("is-right-half");
        demoWinTitle.textContent = "Терминал · Правая 1/2 (⌃⌥→)";
        demoWinBody.textContent = "Окно прижато к правой кромке экрана под вырезом камеры и над Dock.";
      } else if (mode === "max") {
        leftCycleStep = 0;
        demoWindow.classList.add("is-max");
        demoWinTitle.textContent = "Терминал · Весь экран без смены Space (⌃⌥↩)";
        demoWinBody.textContent = "Мгновенная максимизация в пределах visibleFrame.";
      } else if (mode === "4k") {
        leftCycleStep = 0;
        demoWindow.classList.add("is-4k");
        demoWinTitle.textContent = "Терминал · Перенесено на внешний 4K-монитор (⌃⌥⇥)";
        demoWinBody.textContent = "Алгоритм Size → Position → Size пропорционально переносит окно на 4K-дисплей.";
      }
      stageFeedback.textContent = `Менеджер окон MyNotch: применена раскладка «${demoWinTitle.textContent}».`;
    });
  });

  // Локальные порты + пустое состояние (R-27)
  const portsGroup = document.getElementById("ports-inline-group");
  const portsRestoreBtn = document.getElementById("ports-restore-chip");

  portsGroup.querySelectorAll(".isl-port-chip").forEach((chip) => {
    const port = chip.dataset.port;
    const appName = chip.dataset.app;
    chip.querySelector(".port-open-part").addEventListener("click", () => {
      stageFeedback.textContent = `Открыт http://localhost:${port} (${appName}).`;
    });
    chip.querySelector(".port-kill-part").addEventListener("click", () => {
      chip.hidden = true;
      const anyVisible = Array.from(portsGroup.querySelectorAll(".isl-port-chip")).some((c) => !c.hidden);
      portsRestoreBtn.hidden = anyVisible;
      stageFeedback.textContent = anyVisible
        ? `Процесс ${appName} на порту :${port} остановлен (SIGTERM).`
        : "Все локальные серверы остановлены. Нажмите кнопку возврата демо-портов.";
    });
  });

  portsRestoreBtn.addEventListener("click", () => {
    portsGroup.querySelectorAll(".isl-port-chip").forEach((c) => { c.hidden = false; });
    portsRestoreBtn.hidden = true;
    stageFeedback.textContent = "Демо-порты Dolphin Anty :3001 и Next.js · web :3000 снова запущены.";
  });

  // Синхронизация квот API (Loading / Ready / Error)
  const quotaBtn = document.getElementById("chip-quota-sync");
  const quotaDot = document.getElementById("quota-dot");
  const quotaLabel = document.getElementById("chip-quota-label");
  let quotaCycle = 0;

  quotaBtn.addEventListener("click", () => {
    quotaCycle += 1;
    quotaDot.className = "quota-status-dot is-loading";
    quotaLabel.textContent = "OpenRouter · запрос…";
    stageFeedback.textContent = "Запрос свежего баланса OpenRouter по ключу из macOS Keychain…";
    setTimeout(() => {
      if (quotaCycle % 3 === 2) {
        quotaDot.className = "quota-status-dot is-error";
        quotaLabel.textContent = "OpenRouter · таймаут (повторить)";
        stageFeedback.textContent = "Состояние ошибки сети: нажмите ещё раз для повторной синхронизации.";
      } else {
        quotaDot.className = "quota-status-dot is-ok";
        const spent = (14.2 + quotaCycle * 0.3).toFixed(1);
        quotaLabel.textContent = `OpenRouter · ${spent}$ / 50$`;
        stageFeedback.textContent = `Квота OpenRouter обновлена: израсходовано ${spent}$ из 50$.`;
      }
    }, 480);
  });

  // Помодоро и прокрутка телесуфлёра
  const pomoBtn = document.getElementById("chip-pomo-toggle");
  const pomoLabel = document.getElementById("chip-pomo-label");
  let pomoActive = false;
  let pomoLeft = 25 * 60;

  pomoBtn.addEventListener("click", () => {
    pomoActive = !pomoActive;
    stageFeedback.textContent = pomoActive
      ? "24-сегментный таймер Фокуса запущен (с тактильной отдачей при завершении)."
      : "Таймер Фокуса на паузе.";
  });

  setInterval(() => {
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    const ss = String(now.getSeconds()).padStart(2, "0");
    document.getElementById("mb-clock").textContent = `${hh}:${mm}`;
    document.getElementById("isl-clock").textContent = `${hh}:${mm}:${ss}`;
    const stageClock = document.getElementById("stage-clock-time");
    if (stageClock) stageClock.textContent = `${hh}:${mm}`;

    if (pomoActive && pomoLeft > 0) {
      pomoLeft -= 1;
      const pm = String(Math.floor(pomoLeft / 60)).padStart(2, "0");
      const ps = String(pomoLeft % 60).padStart(2, "0");
      pomoLabel.textContent = `Фокус ${pm}:${ps}`;
    }

    if (telePlaying && !prefersReducedMotion && activeWorkspace === "studio" && !telePane.hidden) {
      teleIdx = (teleIdx + 1) % TELE_SCRIPT.length;
      teleLinesEls[0].textContent = TELE_SCRIPT[(teleIdx + TELE_SCRIPT.length - 1) % TELE_SCRIPT.length];
      teleLinesEls[1].textContent = TELE_SCRIPT[teleIdx];
      teleLinesEls[2].textContent = TELE_SCRIPT[(teleIdx + 1) % TELE_SCRIPT.length];
    }
  }, 1800);

  // 5. 60-FPS синтезатор спектра + Stage Mode спектр + интерактивные питомцы
  const wingBars = Array.from(document.querySelectorAll("#wing-eq span"));
  const mainBars = Array.from(document.querySelectorAll("#main-eq-bars span"));
  const petsCanvas = document.getElementById("pets-canvas");
  const pCtx = petsCanvas ? petsCanvas.getContext("2d") : null;

  const hearts = [];
  const ball = { x: 790, y: 36, vx: 0.7, r: 4.8 };
  let dogPos = { x: 175, y: 36 };
  let catPos = { x: 760, y: 36 };

  if (petsCanvas) {
    petsCanvas.addEventListener("click", (e) => {
      const rect = petsCanvas.getBoundingClientRect();
      const cx = ((e.clientX - rect.left) / rect.width) * petsCanvas.width;
      const cy = ((e.clientY - rect.top) / rect.height) * petsCanvas.height;
      if (Math.hypot(cx - dogPos.x, cy - (dogPos.y - 10)) < 38) {
        hearts.push({ x: dogPos.x, y: dogPos.y - 22, life: 1.0 });
        stageFeedback.textContent = "Вы погладили корги у выреза камеры.";
      } else if (Math.hypot(cx - catPos.x, cy - (catPos.y - 10)) < 38) {
        hearts.push({ x: catPos.x, y: catPos.y - 22, life: 1.0 });
        stageFeedback.textContent = "Вы погладили кота.";
      } else {
        ball.vx = cx < ball.x ? 4.2 : -4.2;
        stageFeedback.textContent = "Мячик запущен вдоль кромки экрана: питомцы побежали за ним.";
      }
    });
  }

  function animateFrame(ts) {
    const t = ts / 1000;
    let beatKick = 0;

    if (!isPlaying || prefersReducedMotion) {
      wingBars.forEach((b) => { b.style.height = "4px"; });
      mainBars.forEach((b) => { b.style.height = "4px"; });
      mainEqRing.style.transform = "scale(1)";
    } else {
      const beat = (t * (124 / 60)) % 1;
      const kick = Math.pow(Math.max(0, 1 - beat * 3.0), 2.1);
      const vocal = 0.28 + 0.56 * Math.abs(Math.sin(t * 4.2 + Math.cos(t * 1.8)));
      const treble = 0.24 + 0.66 * Math.abs(Math.sin(t * 7.4 + 1.1));
      const pan = Math.sin(t * 1.5) * 0.15;
      beatKick = kick;

      const bands = [
        0.18 + 0.70 * treble * (1 - pan),
        0.20 + 0.64 * vocal * (1 - pan * 0.6),
        0.22 + 0.62 * kick * 0.85,
        0.24 + 0.76 * kick,
        0.26 + 0.58 * vocal + 0.22 * kick,
        0.22 + 0.72 * kick * 0.9,
        0.20 + 0.66 * vocal * (1 + pan * 0.6),
        0.18 + 0.68 * treble * 0.92 * (1 + pan),
        0.16 + 0.74 * treble * (0.8 + 0.2 * Math.cos(t * 8.5)) * (1 + pan)
      ];

      mainBars.forEach((bar, i) => {
        const maxH = eqStyle === "dots" ? 4 : 15;
        const h = Math.round(4 + Math.min(1, bands[i]) * maxH);
        bar.style.height = `${h}px`;
        bar.style.opacity = eqStyle === "dots" ? (0.4 + bands[i] * 0.6).toFixed(2) : "1";
      });

      const wingPick = [bands[0], bands[2], bands[3], bands[4], bands[6], bands[8]];
      wingBars.forEach((bar, i) => {
        bar.style.height = `${Math.round(3.5 + Math.min(1, wingPick[i]) * 13)}px`;
      });

      if (!stageOverlay.hidden) {
        stageSpectrumBars.forEach((sb, idx) => {
          const bVal = bands[idx % bands.length];
          sb.style.height = `${Math.round(10 + Math.min(1, bVal) * 32)}px`;
        });
      }

      mainEqRing.style.transform = `scale(${(0.88 + kick * 0.38).toFixed(3)})`;
    }

    if (pCtx && petsCanvas) {
      pCtx.clearRect(0, 0, petsCanvas.width, petsCanvas.height);
      const halfW = (liveIsland.offsetWidth || 540) * 0.5;
      const centerX = 480;
      const leftShoulderEnd = Math.max(95, centerX - halfW - 18);
      const rightShoulderStart = Math.min(865, centerX + halfW + 18);
      const floorY = 36;
      const hop = isPlaying && !prefersReducedMotion ? -beatKick * 2.8 : 0;

      const houseX = Math.max(142, leftShoulderEnd - 44);
      pCtx.fillStyle = "#5c3a24";
      pCtx.fillRect(houseX - 12, floorY - 15, 24, 15);
      pCtx.fillStyle = "#8c4a27";
      pCtx.beginPath();
      pCtx.moveTo(houseX - 15, floorY - 15);
      pCtx.lineTo(houseX, floorY - 25);
      pCtx.lineTo(houseX + 15, floorY - 15);
      pCtx.closePath();
      pCtx.fill();
      pCtx.fillStyle = "#ffc658";
      pCtx.beginPath();
      pCtx.arc(houseX + 13, floorY - 11, 2.3, 0, Math.PI * 2);
      pCtx.fill();

      dogPos.x = Math.max(houseX + 24, leftShoulderEnd - 12 + (prefersReducedMotion ? 0 : Math.sin(t * 1.1) * 10));
      dogPos.y = floorY + hop;
      const dogDir = Math.cos(t * 1.1) >= 0 ? 1 : -1;
      pCtx.save();
      pCtx.translate(dogPos.x, dogPos.y);
      pCtx.scale(dogDir, 1);
      pCtx.fillStyle = "#e09145";
      pCtx.fillRect(-9, -10, 18, 7);
      pCtx.beginPath();
      pCtx.arc(8, -11, 5, 0, Math.PI * 2);
      pCtx.fill();
      pCtx.fillRect(-7, -3, 2.5, 3);
      pCtx.fillRect(5, -3, 2.5, 3);
      pCtx.restore();

      const postX = Math.min(918, rightShoulderStart + 72);
      pCtx.fillStyle = "#4b5162";
      pCtx.fillRect(postX - 10, floorY - 3, 20, 3);
      pCtx.fillStyle = "#b5966b";
      pCtx.fillRect(postX - 2, floorY - 22, 4, 19);
      pCtx.fillStyle = "#59d499";
      pCtx.beginPath();
      pCtx.arc(postX + 6, floorY - 13, 2.6, 0, Math.PI * 2);
      pCtx.fill();

      if (!prefersReducedMotion) {
        ball.x += ball.vx;
        ball.vx *= 0.988;
        if (Math.abs(ball.vx) < 0.35) ball.vx = ball.vx >= 0 ? 0.35 : -0.35;
        if (ball.x < rightShoulderStart + 8) { ball.x = rightShoulderStart + 8; ball.vx = Math.abs(ball.vx); }
        if (ball.x > postX - 16) { ball.x = postX - 16; ball.vx = -Math.abs(ball.vx); }
      } else {
        ball.x = rightShoulderStart + 36;
      }
      pCtx.fillStyle = "#ff5e5b";
      pCtx.beginPath();
      pCtx.arc(ball.x, floorY - 4.5, ball.r, 0, Math.PI * 2);
      pCtx.fill();

      catPos.x += (ball.x - 14 - catPos.x) * (prefersReducedMotion ? 1 : 0.05);
      catPos.y = floorY + hop * 0.8;
      pCtx.save();
      pCtx.translate(catPos.x, catPos.y);
      pCtx.fillStyle = "#cfd5e2";
      pCtx.fillRect(-8, -10, 15, 7);
      pCtx.beginPath();
      pCtx.arc(7, -11, 4.6, 0, Math.PI * 2);
      pCtx.fill();
      pCtx.fillRect(-6, -3, 2.2, 3);
      pCtx.fillRect(4, -3, 2.2, 3);
      pCtx.restore();

      for (let i = hearts.length - 1; i >= 0; i--) {
        const h = hearts[i];
        h.y -= 0.45;
        h.life -= 0.02;
        if (h.life <= 0) { hearts.splice(i, 1); continue; }
        pCtx.save();
        pCtx.globalAlpha = h.life;
        pCtx.fillStyle = "#ff6b8b";
        pCtx.font = "bold 13px sans-serif";
        pCtx.fillText("♥", h.x - 4, h.y);
        pCtx.restore();
      }
    }

    requestAnimationFrame(animateFrame);
  }
  requestAnimationFrame(animateFrame);

  // 6. Горячие клавиши + CLI переключатель для агентов
  const HK_CONFIG = {
    opt_cmd_n: { label: "⌥⌘N", keys: ["opt", "cmd", "n"] },
    ctrl_opt_n: { label: "⌃⌥N", keys: ["ctrl", "opt", "n"] },
    shift_cmd_n: { label: "⇧⌘N", keys: ["shift", "cmd", "n"] },
    opt_space: { label: "⌥Space", keys: ["opt", "space"] }
  };

  let activeHK = "opt_cmd_n";
  let kbdPinnedState = false;
  const hkBtns = Array.from(document.querySelectorAll(".hk-btn"));
  const hwKeycaps = Array.from(document.querySelectorAll(".hw-keycap"));
  const kbdLed = document.getElementById("kbd-pin-led");
  const kbdReadout = document.getElementById("kbd-readout-text");

  function syncLitKeycaps() {
    const lit = new Set(HK_CONFIG[activeHK].keys);
    hwKeycaps.forEach((k) => k.classList.toggle("is-lit", lit.has(k.dataset.key)));
  }

  function toggleShortcutInstant() {
    kbdPinnedState = !kbdPinnedState;
    kbdLed.classList.toggle("is-on", kbdPinnedState);
    const lbl = HK_CONFIG[activeHK].label;
    kbdReadout.textContent = kbdPinnedState
      ? `Мгновенный отклик (${lbl}): остров закреплён поверх полноэкранных окон.`
      : `Повторное нажатие (${lbl}): остров свернулся обратно к камере.`;
    hwKeycaps.filter((k) => k.classList.contains("is-lit")).forEach((k) => {
      k.classList.add("is-pressed");
      setTimeout(() => k.classList.remove("is-pressed"), 130);
    });
  }

  hkBtns.forEach((btn) => {
    btn.addEventListener("click", () => {
      activeHK = btn.dataset.hk;
      hkBtns.forEach((b) => {
        const on = b === btn;
        b.classList.toggle("is-selected", on);
        b.setAttribute("aria-pressed", String(on));
      });
      syncLitKeycaps();
      toggleShortcutInstant();
    });
  });

  hwKeycaps.forEach((k) => k.addEventListener("click", toggleShortcutInstant));

  const CLI_SNIPPETS = [
    {
      caption: "Обновляет и перезапускает MyNotch.app с сохранением настроек",
      code: "curl -fsSL https://mynotch.vercel.app/install.sh | bash"
    },
    {
      caption: "Подключение API-квот и подписок для Claude Code, Codex и Gemini CLI",
      code: "tools/mynotch-sub quota connect openrouter --key \"$OPENROUTER_API_KEY\"\ntools/mynotch-sub add \"Claude Max\" 100 --currency USD --next 2026-05-01 --agent \"Claude Code\""
    },
    {
      caption: "Живая сводка входов на сайт, скачиваний и реальных установок на Mac",
      code: "tools/mynotch-stats"
    },
    {
      caption: "Просмотр привязанных крипто-кошельков и сводки донатов из терминала",
      code: "tools/mynotch-donate config --project mynotch"
    }
  ];

  const cliTabs = Array.from(document.querySelectorAll(".cli-tab"));
  const cliCaption = document.getElementById("cli-snippet-caption");
  const cliCode = document.getElementById("cli-code-block");
  const cliCopyBtn = document.getElementById("cli-copy-btn");
  const cliCopyLabel = document.getElementById("cli-copy-label");
  let activeCliIdx = 0;

  function selectCliTab(idx, focusIt = false) {
    activeCliIdx = (idx + CLI_SNIPPETS.length) % CLI_SNIPPETS.length;
    cliTabs.forEach((tab, i) => {
      const sel = i === activeCliIdx;
      tab.classList.toggle("is-active", sel);
      tab.setAttribute("aria-selected", String(sel));
      tab.setAttribute("tabindex", sel ? "0" : "-1");
      if (sel && focusIt) tab.focus();
    });
    cliCaption.textContent = CLI_SNIPPETS[activeCliIdx].caption;
    cliCode.textContent = CLI_SNIPPETS[activeCliIdx].code;
  }

  cliTabs.forEach((tab, idx) => {
    tab.addEventListener("click", () => selectCliTab(idx, false));
    tab.addEventListener("keydown", (e) => {
      if (e.key === "ArrowRight") { e.preventDefault(); selectCliTab(idx + 1, true); }
      if (e.key === "ArrowLeft") { e.preventDefault(); selectCliTab(idx - 1, true); }
    });
  });

  cliCopyBtn.addEventListener("click", async () => {
    await copyToClipboard(CLI_SNIPPETS[activeCliIdx].code);
    morphLabel(cliCopyLabel, "Скопировано");
    setTimeout(() => morphLabel(cliCopyLabel, "Копировать"), 1800);
  });

  // 6b. Интерактивная панель донатов (ISO-18004 QR SVG V1..V5-L + живой /api/donate)
  function encodeIsoQrSvg(text, labelText) {
    const bytes = Array.from(new TextEncoder().encode(String(text || "")));
    const VERSIONS = [
      { v: 1, size: 21, dataCw: 19, ecCw: 7, align: [] },
      { v: 2, size: 25, dataCw: 34, ecCw: 10, align: [6, 18] },
      { v: 3, size: 29, dataCw: 55, ecCw: 15, align: [6, 22] },
      { v: 4, size: 33, dataCw: 80, ecCw: 20, align: [6, 26] },
      { v: 5, size: 37, dataCw: 108, ecCw: 26, align: [6, 30] }
    ];
    const spec = VERSIONS.find((s) => bytes.length + 2 <= s.dataCw) || VERSIONS[VERSIONS.length - 1];
    const payload = bytes.slice(0, spec.dataCw - 2);
    const bits = [];
    const pushBits = (val, len) => {
      for (let i = len - 1; i >= 0; i -= 1) bits.push((val >>> i) & 1);
    };
    pushBits(0b0100, 4);
    pushBits(payload.length, 8);
    payload.forEach((b) => pushBits(b, 8));
    const maxBits = spec.dataCw * 8;
    pushBits(0, Math.min(4, maxBits - bits.length));
    while (bits.length % 8 !== 0) bits.push(0);
    const pads = [0xec, 0x11];
    let pIdx = 0;
    while (bits.length < maxBits) {
      pushBits(pads[pIdx % 2], 8);
      pIdx += 1;
    }
    const dataWords = [];
    for (let i = 0; i < bits.length; i += 8) {
      let w = 0;
      for (let b = 0; b < 8; b += 1) w = (w << 1) | bits[i + b];
      dataWords.push(w);
    }

    // GF(256) poly 0x11d Reed-Solomon EC codewords
    const gfExp = new Uint8Array(512);
    const gfLog = new Uint8Array(256);
    let x = 1;
    for (let i = 0; i < 255; i += 1) {
      gfExp[i] = x;
      gfLog[x] = i;
      x <<= 1;
      if (x & 0x100) x ^= 0x11d;
    }
    for (let i = 255; i < 512; i += 1) gfExp[i] = gfExp[i - 255];
    const gfMul = (a, b) => (a === 0 || b === 0 ? 0 : gfExp[gfLog[a] + gfLog[b]]);

    let gen = [1];
    for (let i = 0; i < spec.ecCw; i += 1) {
      const next = new Array(gen.length + 1).fill(0);
      const factor = gfExp[i];
      for (let j = 0; j < gen.length; j += 1) {
        next[j] ^= gen[j];
        next[j + 1] ^= gfMul(gen[j], factor);
      }
      gen = next;
    }
    const ec = new Array(spec.ecCw).fill(0);
    for (const d of dataWords) {
      const lead = d ^ ec[0];
      ec.shift();
      ec.push(0);
      for (let j = 0; j < spec.ecCw; j += 1) {
        ec[j] ^= gfMul(gen[j + 1], lead);
      }
    }
    const allWords = dataWords.concat(ec);

    const N = spec.size;
    const grid = Array.from({ length: N }, () => new Array(N).fill(0));
    const used = Array.from({ length: N }, () => new Array(N).fill(false));
    const setMod = (r, c, val) => {
      if (r >= 0 && r < N && c >= 0 && c < N) {
        grid[r][c] = val ? 1 : 0;
        used[r][c] = true;
      }
    };
    const placeFinder = (r0, c0) => {
      for (let dr = -1; dr <= 7; dr += 1) {
        for (let dc = -1; dc <= 7; dc += 1) {
          const inOuter = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
          const onRing = dr === 0 || dr === 6 || dc === 0 || dc === 6;
          const inCore = dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4;
          setMod(r0 + dr, c0 + dc, inOuter && (onRing || inCore));
        }
      }
    };
    placeFinder(0, 0);
    placeFinder(0, N - 7);
    placeFinder(N - 7, 0);

    if (spec.align.length === 2) {
      const ar = spec.align[1];
      const ac = spec.align[1];
      for (let dr = -2; dr <= 2; dr += 1) {
        for (let dc = -2; dc <= 2; dc += 1) {
          const onEdge = Math.abs(dr) === 2 || Math.abs(dc) === 2;
          setMod(ar + dr, ac + dc, onEdge || (dr === 0 && dc === 0));
        }
      }
    }

    for (let i = 8; i < N - 8; i += 1) {
      if (!used[6][i]) setMod(6, i, i % 2 === 0);
      if (!used[i][6]) setMod(i, 6, i % 2 === 0);
    }
    setMod(N - 8, 8, 1);

    // Резервируем биты формата (EC Level L = 01, Mask 0 = 000 -> BCH 0x77c4)
    const fmt = 0x77c4;
    const fmtBit = (i) => (fmt >>> i) & 1;
    const fmtCoordsA = [
      [8, 0], [8, 1], [8, 2], [8, 3], [8, 4], [8, 5], [8, 7], [8, 8],
      [7, 8], [5, 8], [4, 8], [3, 8], [2, 8], [1, 8], [0, 8]
    ];
    fmtCoordsA.forEach(([r, c], idx) => setMod(r, c, fmtBit(14 - idx)));
    for (let i = 0; i < 7; i += 1) setMod(N - 1 - i, 8, fmtBit(14 - i));
    for (let i = 7; i < 15; i += 1) setMod(8, N - 15 + i, fmtBit(14 - i));

    let bitPtr = 0;
    const totalStreamBits = allWords.length * 8;
    let upward = true;
    for (let col = N - 1; col >= 1; col -= 2) {
      if (col === 6) col -= 1;
      for (let step = 0; step < N; step += 1) {
        const r = upward ? N - 1 - step : step;
        for (let dc = 0; dc < 2; dc += 1) {
          const c = col - dc;
          if (!used[r][c]) {
            let bit = 0;
            if (bitPtr < totalStreamBits) {
              const w = allWords[bitPtr >>> 3];
              bit = (w >>> (7 - (bitPtr & 7))) & 1;
              bitPtr += 1;
            }
            if ((r + c) % 2 === 0) bit ^= 1;
            grid[r][c] = bit;
          }
        }
      }
      upward = !upward;
    }

    const pad = 2;
    const dim = N + pad * 2;
    let dPath = "";
    for (let r = 0; r < N; r += 1) {
      for (let c = 0; c < N; c += 1) {
        if (grid[r][c]) dPath += `M${c + pad} ${r + pad}h1v1h-1z`;
      }
    }
    const safeLabel = String(labelText || "QR-код доната").replace(/"/g, "");
    return `<svg viewBox="0 0 ${dim} ${dim}" width="108" height="108" role="img" aria-label="${safeLabel}" shape-rendering="crispEdges"><rect width="${dim}" height="${dim}" fill="#ffffff"/><path d="${dPath}" fill="#0b0d10"/></svg>`;
  }

  const donateNetTabs = Array.from(document.querySelectorAll(".donate-net-tab"));
  const donateQrWrap = document.getElementById("donate-qr-wrap");
  const donateHeading = document.getElementById("donate-method-heading");
  const donateNote = document.getElementById("donate-method-note");
  const donateAddrCode = document.getElementById("donate-address-code");
  const donateCopyBtn = document.getElementById("donate-copy-btn");
  const donateOpenLink = document.getElementById("donate-open-link");
  const donateExplorerLink = document.getElementById("donate-explorer-link");
  const donateRefreshBtn = document.getElementById("donate-refresh-btn");
  const donateStatusLine = document.getElementById("donate-status-line");
  const donateTgPrimary = document.getElementById("donate-tg-primary");
  const donateExtLinks = document.getElementById("donate-external-links");

  const NET_DESCRIPTIONS = {
    TON: "The Open Network: нативный TON и Jetton USDT (0% комиссии, авто-трекинг каждые 2 минуты).",
    TRC20: "Сеть TRON: переводы в USDT (TRC-20) и TRX с автоматическим уведомлением автора.",
    ERC20: "EVM-сети (Ethereum, Base, Arbitrum): переводы в ETH, USDT и USDC.",
    SOL: "Сеть Solana Mainnet: быстрые переводы в SOL с авто-трекингом транзакций.",
    BTC: "Сеть Bitcoin Mainnet: прямые переводы в BTC без посредников."
  };

  let donateState = {
    botDeepLink: "https://t.me/aidevsecopsbot?start=donate_mynotch",
    selectedNet: "STARS",
    walletsByNet: {},
    links: [],
    loading: false,
    errorText: ""
  };

  function findConfiguredWallet(netKey) {
    if (donateState.walletsByNet[netKey]) return donateState.walletsByNet[netKey];
    if (netKey === "ERC20") {
      return donateState.walletsByNet.BASE || donateState.walletsByNet.ARB || null;
    }
    return null;
  }

  function renderDonatePanel() {
    if (!donateQrWrap) return;
    const net = donateState.selectedNet;
    donateNetTabs.forEach((btn) => {
      const sel = btn.dataset.net === net;
      btn.classList.toggle("is-active", sel);
      btn.setAttribute("aria-selected", String(sel));
      btn.setAttribute("tabindex", sel ? "0" : "-1");
    });

    if (donateTgPrimary) {
      donateTgPrimary.href = donateState.botDeepLink;
    }

    if (donateExtLinks) {
      donateExtLinks.innerHTML = "";
      if (donateState.links.length > 0) {
        donateState.links.forEach((lnk) => {
          const a = document.createElement("a");
          a.className = "ghost-btn author-link-pill";
          a.href = lnk.url;
          a.target = "_blank";
          a.rel = "noopener noreferrer";
          a.textContent = lnk.title;
          donateExtLinks.appendChild(a);
        });
        donateExtLinks.hidden = false;
      } else {
        donateExtLinks.hidden = true;
      }
    }

    if (net === "STARS") {
      donateHeading.textContent = "Telegram Stars и бот донатов (@aidevsecopsbot)";
      donateNote.textContent = "Оплата 50, 150, 500 или 1500 Stars в 1 тап внутри Telegram, а также выдача крипто-реквизитов с автоматическим отслеживанием транзакций каждые 2 минуты.";
      donateAddrCode.textContent = donateState.botDeepLink;
      donateCopyBtn.textContent = "Скопировать ссылку";
      donateCopyBtn.dataset.copyValue = donateState.botDeepLink;
      donateOpenLink.textContent = "Открыть в Telegram";
      donateOpenLink.href = donateState.botDeepLink;
      donateExplorerLink.hidden = true;
      donateQrWrap.innerHTML = encodeIsoQrSvg(donateState.botDeepLink, "QR-код Telegram донат-бота");
      return;
    }

    const wallet = findConfiguredWallet(net);
    if (wallet) {
      donateHeading.textContent = `${wallet.label} · ${wallet.symbol}`;
      donateNote.textContent = NET_DESCRIPTIONS[net] || "Прямой крипто-перевод с автоматическим отслеживанием входящей транзакции.";
      donateAddrCode.textContent = wallet.address;
      donateCopyBtn.textContent = "Скопировать адрес";
      donateCopyBtn.dataset.copyValue = wallet.address;
      if (wallet.deepLink) {
        donateOpenLink.textContent = "Открыть в кошельке";
        donateOpenLink.href = wallet.deepLink;
      } else {
        donateOpenLink.textContent = "Открыть в боте";
        donateOpenLink.href = donateState.botDeepLink;
      }
      if (wallet.explorerUrl) {
        donateExplorerLink.href = wallet.explorerUrl;
        donateExplorerLink.hidden = false;
      } else {
        donateExplorerLink.hidden = true;
      }
      donateQrWrap.innerHTML = encodeIsoQrSvg(wallet.deepLink || wallet.address, `QR-код кошелька ${wallet.network}`);
    } else {
      donateHeading.textContent = `Сеть ${net}: выдача адреса через @aidevsecopsbot`;
      donateNote.textContent = donateState.loading
        ? "Загружаю актуальные крипто-реквизиты с сервера..."
        : (donateState.errorText || `${NET_DESCRIPTIONS[net] || ""} Откройте @aidevsecopsbot для мгновенной оплаты Stars или получения актуального адреса сети.`);
      donateAddrCode.textContent = donateState.botDeepLink;
      donateCopyBtn.textContent = "Скопировать ссылку бота";
      donateCopyBtn.dataset.copyValue = donateState.botDeepLink;
      donateOpenLink.textContent = "Открыть @aidevsecopsbot";
      donateOpenLink.href = donateState.botDeepLink;
      donateExplorerLink.hidden = true;
      donateQrWrap.innerHTML = encodeIsoQrSvg(donateState.botDeepLink, "QR-код донат-бота в Telegram");
    }
  }

  async function fetchDonateConfig(manual = false) {
    if (!donateQrWrap) return;
    donateState.loading = true;
    donateState.errorText = "";
    if (manual && donateStatusLine) donateStatusLine.textContent = "Обновляю реквизиты...";
    renderDonatePanel();
    try {
      const res = await fetch("/api/donate?project=mynotch", { cache: "no-store" });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      if (data && data.ok) {
        const map = {};
        (data.wallets || []).forEach((w) => {
          if (w && w.network && w.address) map[w.network] = w;
        });
        donateState.walletsByNet = map;
        donateState.links = Array.isArray(data.links) ? data.links : [];
        if (data.telegramStars && data.telegramStars.botDeepLink) {
          donateState.botDeepLink = data.telegramStars.botDeepLink;
        }
        if (manual && donateStatusLine) {
          const cnt = Object.keys(map).length;
          donateStatusLine.textContent = cnt > 0 ? `Загружено сетей: ${cnt}` : "Активен приём через @aidevsecopsbot";
        }
      }
    } catch (_) {
      donateState.errorText = "Локальный стенд или сервер реквизитов недоступен: используйте прямую кнопку @aidevsecopsbot.";
      if (manual && donateStatusLine) {
        donateStatusLine.textContent = "Доступен прямой переход в @aidevsecopsbot";
      }
    } finally {
      donateState.loading = false;
      renderDonatePanel();
    }
  }

  if (donateQrWrap) {
    donateNetTabs.forEach((btn, idx) => {
      btn.addEventListener("click", () => {
        donateState.selectedNet = btn.dataset.net || "STARS";
        if (donateStatusLine) donateStatusLine.textContent = "";
        renderDonatePanel();
      });
      btn.addEventListener("keydown", (e) => {
        if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
          e.preventDefault();
          const delta = e.key === "ArrowRight" ? 1 : -1;
          const nextIdx = (idx + delta + donateNetTabs.length) % donateNetTabs.length;
          const nextBtn = donateNetTabs[nextIdx];
          donateState.selectedNet = nextBtn.dataset.net || "STARS";
          renderDonatePanel();
          nextBtn.focus();
        }
      });
    });

    if (donateCopyBtn) {
      donateCopyBtn.addEventListener("click", async () => {
        const val = donateCopyBtn.dataset.copyValue || donateState.botDeepLink;
        await copyToClipboard(val);
        if (donateStatusLine) donateStatusLine.textContent = "Скопировано в буфер обмена";
        setTimeout(() => {
          if (donateStatusLine && donateStatusLine.textContent === "Скопировано в буфер обмена") {
            donateStatusLine.textContent = "";
          }
        }, 2000);
      });
    }

    if (donateRefreshBtn) {
      donateRefreshBtn.addEventListener("click", () => fetchDonateConfig(true));
    }

    renderDonatePanel();
    fetchDonateConfig(false);
  }

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
      closeStageOverlay();
      closeModal();
      closeMobileNav();
    }
    if (e.altKey && (e.metaKey || e.ctrlKey) && e.code === "KeyN") {
      e.preventDefault();
      setExpanded(!islandExpanded);
      toggleShortcutInstant();
    }
  });

  // 7. На localhost отдаём локальный архив, на проде отправляем анонимный pageview без куки
  if (window.location.hostname === "localhost" || window.location.hostname === "127.0.0.1") {
    document.querySelectorAll('a[href^="/api/download"]').forEach((a) => {
      a.setAttribute("href", "/downloads/MyNotch.zip");
      a.setAttribute("download", "MyNotch.zip");
    });
  } else {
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
