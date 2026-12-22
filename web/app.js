(function () {
  "use strict";

  const root = document.documentElement;
  const prefersReducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // 1. Тема оформления (Тёмная Obsidian / Светлая Silver Unibody)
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

  // 2. Мобильное меню (с поддержкой закрытия по клику и Escape)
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

  // 3. Копирование команд с blur-morph обратной связью (emil-design-eng: filter: blur(2px))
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

  // Модальное окно установки без блокировки Gatekeeper и проверки SHA-256 (открывается и при скачивании архива, закрывается по Escape)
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

  // При клике на любую кнопку скачивания MyNotch.zip открываем памятку по переносу в /Applications и обходу Gatekeeper в macOS Sequoia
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

  // 4. Интерактивный динамический остров 1:1 + WAI-ARIA вкладки с clip-path скольжением
  const liveIsland = document.getElementById("live-island");
  const toggleExpandBtn = document.getElementById("toggle-expand-btn");
  const tourToggleBtn = document.getElementById("tour-toggle-btn");
  const stageFeedback = document.getElementById("stage-live-feedback");
  const modeTabs = Array.from(document.querySelectorAll(".mode-tab"));
  const modeOverlay = document.getElementById("mode-tablist-overlay");

  const chipBufToggle = document.getElementById("chip-buf-toggle");
  const drawerClip = document.getElementById("drawer-clipboard");
  const chipLauncherToggle = document.getElementById("chip-launcher-toggle");
  const drawerLauncher = document.getElementById("drawer-launcher");
  const demoWindow = document.getElementById("stage-demo-window");
  const demoWinTitle = document.getElementById("demo-win-title");
  const demoWinBody = document.getElementById("demo-win-body");
  const calcInput = document.getElementById("isl-calc-input");
  const calcResult = document.getElementById("isl-calc-result");
  const calcCopyBtn = document.getElementById("isl-calc-copy-btn");
  const updateBanner = document.getElementById("isl-update-banner");
  const runUpdateBtn = document.getElementById("isl-run-update-btn");
  const dismissUpdateBtn = document.getElementById("isl-dismiss-update-btn");
  const updateText = document.getElementById("isl-update-text");
  const wingUpdateDot = document.getElementById("wing-update-dot");

  const scaleBtn = document.getElementById("isl-scale-btn");
  const mbScalePill = document.getElementById("mb-scale-indicator");
  const pinBtn = document.getElementById("isl-pin-btn");

  const batteryRingsRow = document.getElementById("isl-battery-rings");
  const batteryCompactRow = document.getElementById("isl-battery-compact");

  const TRACKS = [
    {
      title: "Emerald Rush",
      artist: "Jon Hopkins",
      player: "Spotify",
      tint: "#59d499",
      art: "linear-gradient(135deg, #59d499 0%, #14532d 58%, #071910 100%)"
    },
    {
      title: "Veridis Quo",
      artist: "Daft Punk",
      player: "Apple Music",
      tint: "#60a5fa",
      art: "linear-gradient(135deg, #60a5fa 0%, #1e3a8a 58%, #0b132b 100%)"
    },
    {
      title: "Nightcall",
      artist: "Kavinsky",
      player: "Spotify",
      tint: "#f472b6",
      art: "linear-gradient(135deg, #f472b6 0%, #701a75 58%, #1f0826 100%)"
    }
  ];

  const MODE_DESCRIPTIONS = [
    "Режим 1: все 9 полос стерео-спектра реагируют на бас, вокал и хай-хэты. Переключите стиль («Полоски», «Круг», «Волна», «Точки») прямо внутри острова.",
    "Режим 2: постоянный буфер обмена (сохраняет до 200 записей и скриншоты после перезагрузки Mac). Потяните «⇅ В Dock (3)» в Telegram внизу.",
    "Режим 3: локальные порты показывают реальную иконку приложения, проект и порт (Dolphin Anty :3001, Next.js · web :3000). Кликните по порту или остановите его.",
    "Режим 4: зелёные кольца заряда Bluetooth, живое обновление API-квот OpenRouter и плашка обновления сборки v0.9.0 в 1 клик.",
    "Режим 5: включён векторный масштаб 135% для 4K-мониторов, а вокруг выреза гуляют корги и кот (кликните по питомцу или мячику на холсте).",
    "Режим 6 (замена Raycast и Rectangle): введите выражение или валюту в строку ⌥Space и нажмите кнопки раскладки окон (Лево ⌃⌥← циклит 1/2 → 2/3 → 1/3)."
  ];

  let activeMode = 0;
  let islandExpanded = true;
  let islandPinned = true;
  let is4KScaled = false;
  let trackIndex = 0;
  let isPlaying = true;
  let eqStyle = "bars";
  let tourActive = false;
  let tourTimer = null;
  let updateSnoozed = false;

  function syncClipPathOverlay() {
    if (!modeOverlay || !modeTabs[activeMode]) return;
    const listEl = document.getElementById("mode-tablist");
    const tabEl = modeTabs[activeMode];
    const totalW = listEl.scrollWidth || 1;
    const leftPct = (tabEl.offsetLeft / totalW) * 100;
    const rightPct = Math.max(0, 100 - ((tabEl.offsetLeft + tabEl.offsetWidth) / totalW) * 100);
    modeOverlay.style.clipPath = `inset(0 ${rightPct.toFixed(2)}% 0 ${leftPct.toFixed(2)}% round 8px)`;
  }

  function setExpanded(nextExpanded) {
    islandExpanded = nextExpanded;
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

  function setDrawerOpen(open) {
    drawerClip.hidden = !open;
    chipBufToggle.setAttribute("aria-expanded", String(open));
    if (open && drawerLauncher) {
      drawerLauncher.hidden = true;
      chipLauncherToggle.setAttribute("aria-expanded", "false");
      if (demoWindow) demoWindow.hidden = true;
    }
  }

  function setLauncherOpen(open) {
    if (!drawerLauncher || !chipLauncherToggle) return;
    drawerLauncher.hidden = !open;
    chipLauncherToggle.setAttribute("aria-expanded", String(open));
    if (demoWindow) demoWindow.hidden = !open;
    if (open) {
      drawerClip.hidden = true;
      chipBufToggle.setAttribute("aria-expanded", "false");
    }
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

    setExpanded(true);
    setDrawerOpen(activeMode === 1);
    setLauncherOpen(activeMode === 5);
    setScale4K(activeMode === 4);

    const showUpd = activeMode === 3 && !updateSnoozed;
    updateBanner.hidden = !showUpd;
    wingUpdateDot.hidden = updateSnoozed;

    stageFeedback.textContent = MODE_DESCRIPTIONS[activeMode];
  }

  // WAI-ARIA Tabs: клик + навигация стрелками ArrowLeft / ArrowRight / Home / End
  modeTabs.forEach((btn, idx) => {
    btn.addEventListener("click", () => {
      stopTour();
      applyMode(idx, false);
    });

    btn.addEventListener("keydown", (e) => {
      if (e.key === "ArrowRight") {
        e.preventDefault();
        stopTour();
        applyMode(idx + 1, true);
      } else if (e.key === "ArrowLeft") {
        e.preventDefault();
        stopTour();
        applyMode(idx - 1, true);
      } else if (e.key === "Home") {
        e.preventDefault();
        stopTour();
        applyMode(0, true);
      } else if (e.key === "End") {
        e.preventDefault();
        stopTour();
        applyMode(modeTabs.length - 1, true);
      }
    });
  });

  window.addEventListener("resize", syncClipPathOverlay);
  requestAnimationFrame(syncClipPathOverlay);

  // Наведение на свёрнутый вырез раскрывает остров, как на настоящем MacBook
  liveIsland.addEventListener("mouseenter", () => {
    if (!islandExpanded) {
      setExpanded(true);
      stageFeedback.textContent = "Остров раскрылся при наведении на вырез камеры (0 вызовов setFrame на 4K).";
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
      ? "Остров раскрыт: доступны все модули, буфер файлов и локальные порты."
      : "Свёрнутый режим: по бокам физической камеры остаются обложка трека и живой стерео-спектр.";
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

  // Контролы внутри острова
  scaleBtn.addEventListener("click", () => {
    stopTour();
    setScale4K(!is4KScaled);
    stageFeedback.textContent = is4KScaled
      ? "Включён пресет 135% для 4K-мониторов: векторная вёрстка увеличивается без размытия hit-box."
      : "Масштаб интерфейса возвращён к стандартным 100%.";
  });

  pinBtn.addEventListener("click", () => {
    islandPinned = !islandPinned;
    pinBtn.classList.toggle("is-pinned", islandPinned);
    pinBtn.setAttribute("aria-pressed", String(islandPinned));
    stageFeedback.textContent = islandPinned
      ? "Остров закреплён поверх окон: он остаётся открытым, когда курсор уходит."
      : "Остров откреплён: уведите курсор с выреза, чтобы он плавно свернулся в ушки у камеры.";
  });

  // Плашка обновления v0.9.0 в 1 клик
  runUpdateBtn.addEventListener("click", () => {
    runUpdateBtn.disabled = true;
    updateText.textContent = "Скачиваю MyNotch.zip и обновляю /Applications/MyNotch.app…";
    stageFeedback.textContent = "Updater скачивает свежий релиз с GitHub, снимает карантин и атомарно заменяет MyNotch.app.";
    setTimeout(() => {
      updateText.textContent = "Сборка v0.9.0 установлена · Все настройки сохранены";
      setTimeout(() => {
        updateSnoozed = true;
        updateBanner.hidden = true;
        wingUpdateDot.hidden = true;
        runUpdateBtn.disabled = false;
      }, 1400);
    }, 1100);
  });

  dismissUpdateBtn.addEventListener("click", () => {
    updateSnoozed = true;
    updateBanner.hidden = true;
    wingUpdateDot.hidden = true;
    stageFeedback.textContent = "Плашка обновления скрыта для текущей версии (появится снова при выходе следующего релиза).";
  });

  // Музыка и 4 стиля эквалайзера
  const wingArt = document.getElementById("wing-album-art");
  const mainArt = document.getElementById("isl-album-art");
  const titleEl = document.getElementById("isl-track-title");
  const artistEl = document.getElementById("isl-track-artist");
  const playerPill = document.getElementById("isl-player-pill");
  const mbApp = document.getElementById("mb-active-app");
  const playBtn = document.getElementById("isl-play-btn");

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
  }
  applyTrack(0);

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

  // Переключение между зелёными кольцами заряда Mac и компактными процентами
  document.querySelectorAll("[data-ring-toggle]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const showCompact = !batteryRingsRow.hidden;
      batteryRingsRow.hidden = showCompact;
      batteryCompactRow.hidden = !showCompact;
      stageFeedback.textContent = showCompact
        ? "Включён компактный режим заряда (проценты + зелёная точка зарядки)."
        : "Включены зелёные кольца заряда в стиле виджета macOS (#30D64A).";
    });
  });

  // Лаунчер ⌥Space (калькулятор, проценты, валюты/крипта) и менеджер окон вместо Rectangle (v0.9.0)
  if (chipLauncherToggle) {
    chipLauncherToggle.addEventListener("click", () => {
      const nextOpen = drawerLauncher.hidden;
      setLauncherOpen(nextOpen);
      stageFeedback.textContent = nextOpen
        ? "Открыт лаунчер ⌥Space: считайте проценты и курсы валют или раскладывайте окна вместо Rectangle."
        : "Панель лаунчера и управления окнами свёрнута.";
    });
  }

  const DEMO_RATES = { USD: 1, USDT: 1, EUR: 1.09, RUB: 1 / 96.5, BTC: 97500, ETH: 3450, TON: 5.45 };

  function evaluateLauncherDemo(raw) {
    const q = (raw || "").trim();
    if (!q) return "Поиск программ…";
    const conv = q.replace(",", ".").match(/^([0-9]+(?:\.[0-9]+)?)\s*(usd|usdt|eur|rub|руб|btc|eth|ton)\s*(?:to|in|в|->)\s*(usd|usdt|eur|rub|руб|btc|eth|ton)$/i);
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

  if (calcInput && calcResult) {
    calcInput.addEventListener("input", () => {
      calcResult.textContent = evaluateLauncherDemo(calcInput.value);
    });
  }

  if (calcCopyBtn && calcResult) {
    calcCopyBtn.addEventListener("click", async () => {
      const clean = calcResult.textContent.replace(/^=\s*/, "");
      await copyToClipboard(clean);
      stageFeedback.textContent = `Результат лаунчера «${clean}» скопирован в буфер обмена.`;
    });
  }

  let leftCycleStep = 0;
  const LEFT_CYCLE = [
    { cls: "is-left-half", label: "Левая 1/2 (⌃⌥←)" },
    { cls: "is-left-twothirds", label: "Левые 2/3 (повтор ⌃⌥←)" },
    { cls: "is-left-third", label: "Левая 1/3 (3-е нажатие ⌃⌥←)" }
  ];

  document.querySelectorAll("[data-win-snap]").forEach((btn) => {
    btn.addEventListener("click", () => {
      if (!demoWindow) return;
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
        demoWinBody.textContent = "Окно прижато к правой кромке экрана строго под вырезом камеры и над Dock.";
      } else if (mode === "max") {
        leftCycleStep = 0;
        demoWindow.classList.add("is-max");
        demoWinTitle.textContent = "Терминал · Весь экран без смены Space (⌃⌥↩)";
        demoWinBody.textContent = "Мгновенная максимизация в пределах visibleFrame без долгой системной анимации macOS.";
      } else if (mode === "4k") {
        leftCycleStep = 0;
        demoWindow.classList.add("is-4k");
        demoWinTitle.textContent = "Терминал · Перенесено на внешний 4K-монитор (⌃⌥⇥)";
        demoWinBody.textContent = "Алгоритм Size → Position → Size пропорционально переносит окно с Retina-экрана на 4K-дисплей.";
      }
      stageFeedback.textContent = `Менеджер окон MyNotch: применена раскладка «${demoWinTitle.textContent}».`;
    });
  });

  // Буфер обмена и реальное перетаскивание 1:1 Pointer Events в Dock (с сохранением grabOffset + доступная кнопка кликом)
  chipBufToggle.addEventListener("click", () => {
    const nextOpen = drawerClip.hidden;
    setDrawerOpen(nextOpen);
    stageFeedback.textContent = nextOpen
      ? "Открыт буфер обмена (3 файла). Зажмите «⇅ В Dock (3)» и перетащите в иконку Telegram или Finder внизу."
      : "Панель файлового буфера свёрнута.";
  });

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
    stageFeedback.textContent = `Стопка из 3 файлов передана через NSDraggingSession прямо в ${targetName} в Dock!`;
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

    if (wasMoved) {
      deliverFilesToDock(hitApp || "Telegram");
    }
  }

  dragHandle.addEventListener("pointerup", finishPointerDrag);
  dragHandle.addEventListener("pointercancel", finishPointerDrag);
  // Доступный фолбэк для клавиатуры (Enter/Space) и одиночного тапа на смартфоне (R-32 / R-03)
  dragHandle.addEventListener("click", () => {
    deliverFilesToDock("Telegram");
  });

  dockApps.forEach((btn) => {
    btn.addEventListener("click", () => {
      const app = btn.dataset.dockApp;
      if (!drawerClip.hidden && (app === "Telegram" || app === "Finder")) {
        deliverFilesToDock(app);
      } else {
        stageFeedback.textContent = `${app} в Dock готов принимать файлы, перетащенные прямо из буфера обмена MyNotch.`;
      }
    });
  });

  // Локальные порты с иконкой приложения + пустое состояние (R-27 Empty State)
  const portsGroup = document.getElementById("ports-inline-group");
  const portsRestoreBtn = document.getElementById("ports-restore-chip");

  function bindPortChips() {
    portsGroup.querySelectorAll(".isl-port-chip").forEach((chip) => {
      const port = chip.dataset.port;
      const appName = chip.dataset.app;
      const openBtn = chip.querySelector(".port-open-part");
      const killBtn = chip.querySelector(".port-kill-part");

      openBtn.addEventListener("click", () => {
        stageFeedback.textContent = `Открыт http://localhost:${port} (${appName}, иконка извлечена через proc_pidpath и NSWorkspace).`;
      });

      killBtn.addEventListener("click", () => {
        chip.hidden = true;
        const anyVisible = Array.from(portsGroup.querySelectorAll(".isl-port-chip")).some((c) => !c.hidden);
        portsRestoreBtn.hidden = anyVisible;
        stageFeedback.textContent = anyVisible
          ? `Процесс ${appName} на порту :${port} остановлен (SIGTERM).`
          : "Все локальные серверы остановлены. Нажмите «Запустить демо :3000/:3001», чтобы вернуть их.";
      });
    });
  }
  bindPortChips();

  portsRestoreBtn.addEventListener("click", () => {
    portsGroup.querySelectorAll(".isl-port-chip").forEach((c) => { c.hidden = false; });
    portsRestoreBtn.hidden = true;
    stageFeedback.textContent = "Демо-порты Dolphin Anty :3001 и Next.js · web :3000 снова запущены.";
  });

  // Синхронизация квоты API с состояниями Loading -> Ready / Error (R-27 UI States)
  const quotaBtn = document.getElementById("chip-quota-sync");
  const quotaDot = document.getElementById("quota-dot");
  const quotaLabel = document.getElementById("chip-quota-label");
  let quotaCycle = 0;

  quotaBtn.addEventListener("click", () => {
    quotaCycle += 1;
    quotaDot.className = "quota-status-dot is-loading";
    quotaLabel.textContent = "OpenRouter · запрос API…";
    stageFeedback.textContent = "Запрос свежего баланса OpenRouter по ключу из macOS Keychain…";

    setTimeout(() => {
      if (quotaCycle % 3 === 2) {
        quotaDot.className = "quota-status-dot is-error";
        quotaLabel.textContent = "OpenRouter · таймаут (повторить)";
        stageFeedback.textContent = "Состояние ошибки сети: ключ в безопасности, нажмите чип ещё раз для повторной синхронизации.";
      } else {
        quotaDot.className = "quota-status-dot is-ok";
        const spent = (14.2 + (quotaCycle * 0.3)).toFixed(1);
        quotaLabel.textContent = `OpenRouter · ${spent}$ / 50$`;
        stageFeedback.textContent = `Квота OpenRouter обновлена: израсходовано ${spent}$ из лимита 50$.`;
      }
    }, 520);
  });

  // Гибкий таймер Помодоро
  const pomoBtn = document.getElementById("chip-pomo-toggle");
  const pomoLabel = document.getElementById("chip-pomo-label");
  let pomoActive = false;
  let pomoLeft = 25 * 60;

  pomoBtn.addEventListener("click", () => {
    pomoActive = !pomoActive;
    stageFeedback.textContent = pomoActive
      ? "Таймер Помодоро запущен (в приложении настраивается от 1 до 240 минут)."
      : "Таймер Помодоро поставлен на паузу.";
  });

  setInterval(() => {
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    const ss = String(now.getSeconds()).padStart(2, "0");
    document.getElementById("mb-clock").textContent = `${hh}:${mm}`;
    document.getElementById("isl-clock").textContent = `${hh}:${mm}:${ss}`;

    if (pomoActive && pomoLeft > 0) {
      pomoLeft -= 1;
      const pm = String(Math.floor(pomoLeft / 60)).padStart(2, "0");
      const ps = String(pomoLeft % 60).padStart(2, "0");
      pomoLabel.textContent = `Помодоро ${pm}:${ps}`;
    }
  }, 1000);

  // 5. Живой 60-FPS синтезатор спектра + интерактивные питомцы вокруг выреза (поглаживание с сердечками и бросок мяча)
  const wingBars = Array.from(document.querySelectorAll("#wing-eq span"));
  const mainBars = Array.from(document.querySelectorAll("#main-eq-bars span"));
  const petsCanvas = document.getElementById("pets-canvas");
  const pCtx = petsCanvas ? petsCanvas.getContext("2d") : null;

  const hearts = [];
  const ball = { x: 775, y: 36, vx: 0.7, r: 4.8 };
  let dogPos = { x: 185, y: 36 };
  let catPos = { x: 745, y: 36 };

  if (petsCanvas) {
    petsCanvas.addEventListener("click", (e) => {
      const rect = petsCanvas.getBoundingClientRect();
      const cx = ((e.clientX - rect.left) / rect.width) * petsCanvas.width;
      const cy = ((e.clientY - rect.top) / rect.height) * petsCanvas.height;

      if (Math.hypot(cx - dogPos.x, cy - (dogPos.y - 10)) < 38) {
        hearts.push({ x: dogPos.x, y: dogPos.y - 22, life: 1.0 });
        stageFeedback.textContent = "Вы погладили корги у выреза камеры! В приложении питомцы откликаются сердечками на курсор.";
      } else if (Math.hypot(cx - catPos.x, cy - (catPos.y - 10)) < 38) {
        hearts.push({ x: catPos.x, y: catPos.y - 22, life: 1.0 });
        stageFeedback.textContent = "Вы погладили кота! Ночью в тихие часы у их будки зажигается тёплый фонарик.";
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
        const baseH = eqStyle === "dots" ? 4 : 4;
        const h = Math.round(baseH + Math.min(1, bands[i]) * maxH);
        bar.style.height = `${h}px`;
        bar.style.opacity = eqStyle === "dots" ? (0.4 + bands[i] * 0.6).toFixed(2) : "1";
      });

      const wingPick = [bands[0], bands[2], bands[3], bands[4], bands[6], bands[8]];
      wingBars.forEach((bar, i) => {
        bar.style.height = `${Math.round(3.5 + Math.min(1, wingPick[i]) * 13)}px`;
      });

      mainEqRing.style.transform = `scale(${(0.88 + kick * 0.38).toFixed(3)})`;
    }

    // Отрисовка корги, кота, будки, когтеточки, мячика и сердечек вокруг острова
    if (pCtx && petsCanvas) {
      pCtx.clearRect(0, 0, petsCanvas.width, petsCanvas.height);
      const halfW = (liveIsland.offsetWidth || 520) * 0.5;
      const centerX = 480;
      const leftShoulderEnd = Math.max(95, centerX - halfW - 18);
      const rightShoulderStart = Math.min(865, centerX + halfW + 18);
      const floorY = 36;
      const hop = isPlaying && !prefersReducedMotion ? -beatKick * 2.8 : 0;

      // Будка слева с тёплым фонариком (в свободном промежутке строки меню)
      const houseX = Math.max(156, leftShoulderEnd - 44);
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

      // Корги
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

      // Когтеточка справа
      const postX = Math.min(912, rightShoulderStart + 76);
      pCtx.fillStyle = "#4b5162";
      pCtx.fillRect(postX - 10, floorY - 3, 20, 3);
      pCtx.fillStyle = "#b5966b";
      pCtx.fillRect(postX - 2, floorY - 22, 4, 19);
      pCtx.fillStyle = "#59d499";
      pCtx.beginPath();
      pCtx.arc(postX + 6, floorY - 13, 2.6, 0, Math.PI * 2);
      pCtx.fill();

      // Мячик с инерцией и отскоком от границ правого плеча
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

      // Кот преследует мячик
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

      // Сердечки при поглаживании
      for (let i = hearts.length - 1; i >= 0; i--) {
        const h = hearts[i];
        h.y -= 0.45;
        h.life -= 0.02;
        if (h.life <= 0) {
          hearts.splice(i, 1);
          continue;
        }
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

  // 6. Секция горячих клавиш (0 мс задержки по правилу 100x/день) + CLI переключатель для агентов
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
    hwKeycaps.forEach((k) => {
      k.classList.toggle("is-lit", lit.has(k.dataset.key));
    });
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

  hwKeycaps.forEach((k) => {
    k.addEventListener("click", toggleShortcutInstant);
  });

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

  // Глобальные клавиши страницы: Escape закрывает модалку/меню, ⌥⌘N переключает остров без анимационной задержки
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
      closeModal();
      closeMobileNav();
    }
    if (e.altKey && (e.metaKey || e.ctrlKey) && e.code === "KeyN") {
      e.preventDefault();
      setExpanded(!islandExpanded);
      toggleShortcutInstant();
    }
  });

  // 7. На localhost подменяем серверный редирект /api/download на локальный архив /downloads/MyNotch.zip,
  // а на продакшене отправляем анонимный first-party пинг входа (без куки и без сохранения IP)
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
