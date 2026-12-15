(() => {
  const TRACKS = [
    {
      title: "Fake",
      artist: "Lo-Pro",
      player: "Spotify",
      wave: "#f06449",
      gradient: "linear-gradient(135deg, #f06449 0%, #8c2314 58%, #1a0b0e 100%)"
    },
    {
      title: "Starlight",
      artist: "Muse",
      player: "Apple Music",
      wave: "#38bdf8",
      gradient: "linear-gradient(135deg, #38bdf8 0%, #1d4ed8 58%, #0b132b 100%)"
    },
    {
      title: "Emerald Rush",
      artist: "Jon Hopkins",
      player: "Spotify",
      wave: "#22c55e",
      gradient: "linear-gradient(135deg, #22c55e 0%, #14532d 58%, #07170e 100%)"
    }
  ];

  const RUB_RATES = { RUB: 1, USD: 96, EUR: 104, GBP: 122 };
  const SYMBOLS = { RUB: "₽", USD: "$", EUR: "€", GBP: "£" };

  // 1. Тема (Светлая / Тёмная, R-21 и R-34)
  const root = document.documentElement;
  const themeBtn = document.getElementById("theme-toggle");

  function applyTheme(theme) {
    root.setAttribute("data-theme", theme);
    const isLight = theme === "light";
    themeBtn.setAttribute("aria-pressed", String(isLight));
    themeBtn.textContent = isLight ? "Тёмная тема" : "Светлая тема";
    try {
      localStorage.setItem("mynotch-theme", theme);
    } catch (_) {}
  }

  const savedTheme = (() => {
    try {
      return localStorage.getItem("mynotch-theme");
    } catch (_) {
      return null;
    }
  })();
  applyTheme(savedTheme === "light" ? "light" : "dark");

  themeBtn.addEventListener("click", () => {
    const next = root.getAttribute("data-theme") === "light" ? "dark" : "light";
    applyTheme(next);
  });

  // 2. Мобильное меню с поддержкой Escape и возвратом фокуса (R-32, R-39)
  const menuBtn = document.getElementById("menu-toggle");
  const siteNav = document.getElementById("site-nav");

  function setMenuOpen(open) {
    siteNav.classList.toggle("is-open", open);
    menuBtn.setAttribute("aria-expanded", String(open));
  }

  menuBtn.addEventListener("click", () => {
    const isOpen = menuBtn.getAttribute("aria-expanded") === "true";
    setMenuOpen(!isOpen);
  });

  siteNav.querySelectorAll("a").forEach((link) => {
    link.addEventListener("click", () => setMenuOpen(false));
  });

  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && menuBtn.getAttribute("aria-expanded") === "true") {
      setMenuOpen(false);
      menuBtn.focus();
    }
  });

  // 3. Копирование команды установки
  const copyInstallBtn = document.getElementById("copy-install-btn");
  const installInput = document.getElementById("install-cmd-input");
  const copyFeedback = document.getElementById("copy-feedback");

  async function copyText(text, statusNode, label) {
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        await navigator.clipboard.writeText(text);
      } else {
        installInput.select();
        document.execCommand("copy");
      }
      if (statusNode) statusNode.textContent = label;
    } catch (_) {
      if (statusNode) statusNode.textContent = "Выделите строку выше и нажмите Command+C";
    }
  }

  copyInstallBtn.addEventListener("click", () => {
    copyText(installInput.value, copyFeedback, "Команда скопирована в буфер обмена");
  });

  // 4. Интерактивный симулятор выреза MacBook M3 Pro
  const island = document.getElementById("notch-island");
  const simScreen = document.getElementById("sim-screen");
  const compactWings = document.getElementById("compact-wings");
  const expandedBody = document.getElementById("expanded-body");
  const captionText = document.getElementById("sim-caption-text");
  const modeBtns = Array.from(document.querySelectorAll(".mode-btn"));
  const waveMotionBtn = document.getElementById("wave-motion-btn");
  const trackCycleBtn = document.getElementById("track-cycle-btn");

  const miniCover = document.getElementById("mini-cover");
  const fullCover = document.getElementById("full-cover");
  const trackTitle = document.getElementById("sim-track-title");
  const trackArtist = document.getElementById("sim-track-artist");
  const playerPill = document.getElementById("sim-player-pill");
  const playBtn = document.getElementById("sim-play-btn");
  const playIcon = document.getElementById("sim-play-icon");
  const prevBtn = document.getElementById("sim-prev-btn");
  const nextBtn = document.getElementById("sim-next-btn");
  const pomoChip = document.getElementById("sim-pomo-chip");
  const pomoLabel = document.getElementById("sim-pomo-label");
  const simClock = document.getElementById("sim-clock");
  const menubarClock = document.getElementById("menubar-clock");

  const prefersReduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  let wavePaused = prefersReduced;
  let isPlaying = true;
  let trackIndex = 0;
  let pomoRunning = false;
  let pomoSeconds = 25 * 60;

  function syncWaveAnimation() {
    const shouldAnimate = isPlaying && !wavePaused;
    simScreen.classList.toggle("wave-running", shouldAnimate);
    waveMotionBtn.setAttribute("aria-pressed", String(wavePaused));
    waveMotionBtn.textContent = wavePaused ? "Пуск волны" : "Пауза волны";
    playBtn.setAttribute("aria-pressed", String(isPlaying));
    playIcon.innerHTML = isPlaying
      ? '<path d="M5.5 3.5A1.5 1.5 0 0 1 7 5v6a1.5 1.5 0 0 1-3 0V5a1.5 1.5 0 0 1 1.5-1.5zm5 0A1.5 1.5 0 0 1 12 5v6a1.5 1.5 0 0 1-3 0V5a1.5 1.5 0 0 1 1.5-1.5z"/>'
      : '<path d="m11.596 8.697-6.363 3.692c-.54.313-1.233-.066-1.233-.697V4.308c0-.63.692-1.01 1.233-.696l6.363 3.692a.802.802 0 0 1 0 1.393z"/>';
  }

  function applyTrack(idx) {
    trackIndex = (idx + TRACKS.length) % TRACKS.length;
    const t = TRACKS[trackIndex];
    island.style.setProperty("--wave-color", t.wave);
    miniCover.style.background = t.gradient;
    fullCover.style.background = t.gradient;
    trackTitle.textContent = t.title;
    trackArtist.textContent = t.artist;
    playerPill.textContent = t.player;
  }

  function setIslandMode(mode) {
    modeBtns.forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.mode === mode)));
    island.classList.remove("is-idle", "is-wings", "is-expanded");

    if (mode === "idle") {
      island.classList.add("is-idle");
      compactWings.hidden = false;
      expandedBody.hidden = true;
      captionText.textContent = "Режим покоя без музыки: окно совпадает по ширине с аппаратным вырезом камеры.";
    } else if (mode === "wings") {
      island.classList.add("is-wings");
      compactWings.hidden = false;
      expandedBody.hidden = true;
      captionText.textContent = "Свёрнутый режим iPhone 16 Pro Max: обложка слева от чёлки и 6-полосная волна в цвет обложки справа.";
    } else if (mode === "pomodoro") {
      island.classList.add("is-expanded");
      compactWings.hidden = true;
      expandedBody.hidden = false;
      pomoRunning = true;
      captionText.textContent = "Режим фокуса: таймер Помодоро тикает прямо внутри острова, а по завершении пришлёт уведомление о перерыве.";
    } else {
      island.classList.add("is-expanded");
      compactWings.hidden = true;
      expandedBody.hidden = false;
      captionText.textContent = "Раскрытый вид: управление Spotify и Apple Music, заряд AirPods и Apple Watch, ближайшая подписка и часы.";
    }
  }

  modeBtns.forEach((btn) => {
    btn.addEventListener("click", () => setIslandMode(btn.dataset.mode));
  });

  waveMotionBtn.addEventListener("click", () => {
    wavePaused = !wavePaused;
    syncWaveAnimation();
  });

  trackCycleBtn.addEventListener("click", () => applyTrack(trackIndex + 1));
  prevBtn.addEventListener("click", () => applyTrack(trackIndex - 1));
  nextBtn.addEventListener("click", () => applyTrack(trackIndex + 1));
  playBtn.addEventListener("click", () => {
    isPlaying = !isPlaying;
    syncWaveAnimation();
  });

  pomoChip.addEventListener("click", () => {
    pomoRunning = !pomoRunning;
    renderPomo();
  });

  function renderPomo() {
    const mm = String(Math.floor(pomoSeconds / 60)).padStart(2, "0");
    const ss = String(pomoSeconds % 60).padStart(2, "0");
    pomoLabel.textContent = (pomoRunning ? "Пауза " : "Помодоро ") + `${mm}:${ss}`;
  }

  function updateClocks() {
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");
    const ss = String(now.getSeconds()).padStart(2, "0");
    simClock.textContent = `${hh}:${mm}:${ss}`;
    menubarClock.textContent = `${hh}:${mm}`;
    if (pomoRunning && pomoSeconds > 0) {
      pomoSeconds -= 1;
      renderPomo();
    }
  }

  applyTrack(0);
  syncWaveAnimation();
  updateClocks();
  setInterval(updateClocks, 1000);

  // 5. Конфигуратор subscriptions.json с поддержкой Empty / Loading / Error (R-27)
  const subForm = document.getElementById("sub-form");
  const subNameInput = document.getElementById("sub-name");
  const subPriceInput = document.getElementById("sub-price");
  const subCurrencyInput = document.getElementById("sub-currency");
  const subCycleInput = document.getElementById("sub-cycle");
  const subNextInput = document.getElementById("sub-next");
  const budgetInput = document.getElementById("budget-limit");

  const formError = document.getElementById("form-error");
  const subsLoading = document.getElementById("subs-loading");
  const subsEmpty = document.getElementById("subs-empty");
  const subsList = document.getElementById("subs-list");
  const budgetSummary = document.getElementById("budget-summary");
  const simSubBadge = document.getElementById("sim-sub-badge");
  const cliCode = document.getElementById("cli-code");

  const loadPresetBtn = document.getElementById("load-preset-btn");
  const importJsonInput = document.getElementById("import-json-input");
  const downloadJsonBtn = document.getElementById("download-json-btn");
  const clearSubsBtn = document.getElementById("clear-subs-btn");
  const copyCliBtn = document.getElementById("copy-cli-btn");

  const defaultTomorrow = new Date(Date.now() + 86400 * 1000).toISOString().slice(0, 10);
  subNextInput.value = defaultTomorrow;

  let subs = [
    { name: "Claude Pro", price: 20, currency: "USD", cycle: "month", next: defaultTomorrow, note: "", source: "Claude Code" },
    { name: "ChatGPT Plus", price: 20, currency: "USD", cycle: "month", next: "2026-12-24", note: "", source: "Codex" }
  ];

  function showError(msg) {
    if (!msg) {
      formError.hidden = true;
      formError.textContent = "";
    } else {
      formError.hidden = false;
      formError.textContent = "Ошибка проверки: " + msg;
    }
  }

  function perMonthRub(item) {
    const rate = RUB_RATES[item.currency] || 1;
    const mult = item.cycle === "week" ? 52 / 12 : item.cycle === "year" ? 1 / 12 : 1;
    return item.price * mult * rate;
  }

  function renderSubs() {
    subsList.innerHTML = "";
    const hasItems = subs.length > 0;
    subsEmpty.hidden = hasItems;
    downloadJsonBtn.disabled = !hasItems;
    clearSubsBtn.disabled = !hasItems;

    const totalRub = Math.round(subs.reduce((acc, s) => acc + perMonthRub(s), 0));
    const limitRub = Number(budgetInput.value) || 0;
    const isOver = limitRub > 0 && totalRub > limitRub;

    budgetSummary.classList.toggle("is-over", isOver);
    if (limitRub > 0) {
      budgetSummary.textContent = isOver
        ? `Расход за месяц: ${totalRub} ₽ из ${limitRub} ₽ (лимит превышен на ${totalRub - limitRub} ₽)`
        : `Расход за месяц: ${totalRub} ₽ из ${limitRub} ₽`;
    } else {
      budgetSummary.textContent = `Расход за месяц: ${totalRub} ₽ (лимит не задан)`;
    }

    if (!hasItems) {
      simSubBadge.textContent = "Подписок нет";
      simSubBadge.classList.remove("is-over");
      return;
    }

    const sorted = [...subs].sort((a, b) => a.next.localeCompare(b.next));
    const nearest = sorted[0];
    const sym = SYMBOLS[nearest.currency] || nearest.currency;
    simSubBadge.textContent = (isOver ? "⚠︎ " : "") + `${nearest.name} · ${nearest.price}${sym} · ${nearest.next}`;
    simSubBadge.classList.toggle("is-over", isOver);

    const last = subs[subs.length - 1];
    cliCode.textContent = `tools/mynotch-sub add "${last.name}" ${last.price} --currency ${last.currency} --cycle ${last.cycle} --next ${last.next} --by "Claude Code"`;

    sorted.forEach((item) => {
      const li = document.createElement("li");
      li.className = "sub-item";

      const meta = document.createElement("div");
      meta.className = "sub-item-meta";

      const title = document.createElement("span");
      title.className = "sub-item-title";
      const cycleRu = item.cycle === "week" ? "нед" : item.cycle === "year" ? "год" : "мес";
      title.textContent = `${item.name} · ${item.price} ${SYMBOLS[item.currency] || item.currency} / ${cycleRu}`;

      const detail = document.createElement("span");
      detail.className = "sub-item-detail";
      detail.textContent = `Следующее списание: ${item.next} · источник: ${item.source || "вручную"}`;

      meta.appendChild(title);
      meta.appendChild(detail);

      const rmBtn = document.createElement("button");
      rmBtn.type = "button";
      rmBtn.className = "control-btn sub-remove-btn";
      rmBtn.setAttribute("aria-label", `Удалить подписку ${item.name}`);
      rmBtn.textContent = "Удалить";
      rmBtn.addEventListener("click", () => {
        subs = subs.filter((x) => x.name.toLowerCase() !== item.name.toLowerCase());
        renderSubs();
      });

      li.appendChild(meta);
      li.appendChild(rmBtn);
      subsList.appendChild(li);
    });
  }

  subForm.addEventListener("submit", (e) => {
    e.preventDefault();
    const name = subNameInput.value.trim();
    const price = Number(subPriceInput.value);
    const currency = subCurrencyInput.value;
    const cycle = subCycleInput.value;
    const next = subNextInput.value;

    if (!name) {
      showError("укажите название сервиса (например, Cursor Pro).");
      subNameInput.focus();
      return;
    }
    if (!Number.isFinite(price) || price <= 0) {
      showError("стоимость должна быть положительным числом больше нуля.");
      subPriceInput.focus();
      return;
    }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(next)) {
      showError("выберите дату следующего списания в формате ГГГГ-ММ-ДД.");
      subNextInput.focus();
      return;
    }

    showError("");
    const existingIdx = subs.findIndex((s) => s.name.toLowerCase() === name.toLowerCase());
    const record = { name, price, currency, cycle, next, note: "", source: "сайт" };
    if (existingIdx >= 0) {
      subs[existingIdx] = record;
    } else {
      subs.push(record);
    }
    subNameInput.value = "";
    subPriceInput.value = "";
    renderSubs();
  });

  budgetInput.addEventListener("input", renderSubs);

  loadPresetBtn.addEventListener("click", () => {
    showError("");
    subsLoading.hidden = false;
    subsList.hidden = true;
    subsEmpty.hidden = true;
    setTimeout(() => {
      subs = [
        { name: "Claude Pro", price: 20, currency: "USD", cycle: "month", next: defaultTomorrow, note: "", source: "Claude Code" },
        { name: "ChatGPT Plus", price: 20, currency: "USD", cycle: "month", next: "2026-12-24", note: "", source: "Codex" },
        { name: "Cursor Pro", price: 20, currency: "USD", cycle: "month", next: "2026-12-28", note: "", source: "Gemini CLI" }
      ];
      subsLoading.hidden = true;
      subsList.hidden = false;
      renderSubs();
    }, 260);
  });

  importJsonInput.addEventListener("change", () => {
    const file = importJsonInput.files && importJsonInput.files[0];
    if (!file) return;
    showError("");
    subsLoading.hidden = false;
    const reader = new FileReader();
    reader.onload = () => {
      subsLoading.hidden = true;
      try {
        const parsed = JSON.parse(String(reader.result || ""));
        const arr = Array.isArray(parsed) ? parsed : parsed.subscriptions;
        if (!Array.isArray(arr)) {
          throw new Error("ожидался JSON-массив подписок или резервная копия MyNotch.");
        }
        const cleaned = arr.map((item, idx) => {
          if (!item || typeof item.name !== "string" || !item.name.trim()) {
            throw new Error(`запись #${idx + 1} не содержит поля name.`);
          }
          const pr = Number(item.price);
          if (!Number.isFinite(pr) || pr < 0) {
            throw new Error(`у записи «${item.name}» некорректная цена.`);
          }
          const nx = String(item.next || defaultTomorrow);
          if (!/^\d{4}-\d{2}-\d{2}$/.test(nx)) {
            throw new Error(`у записи «${item.name}» дата должна быть в формате YYYY-MM-DD.`);
          }
          return {
            name: item.name.trim(),
            price: pr,
            currency: String(item.currency || "USD").toUpperCase(),
            cycle: ["week", "month", "year"].includes(item.cycle) ? item.cycle : "month",
            next: nx,
            note: String(item.note || ""),
            source: String(item.source || "импорт")
          };
        });
        subs = cleaned;
        renderSubs();
      } catch (err) {
        showError(err.message || "файл не является корректным JSON. Исправьте синтаксис и попробуйте снова.");
      }
      importJsonInput.value = "";
    };
    reader.onerror = () => {
      subsLoading.hidden = true;
      showError("не удалось прочитать выбранный файл.");
    };
    reader.readAsText(file);
  });

  clearSubsBtn.addEventListener("click", () => {
    showError("");
    subs = [];
    renderSubs();
  });

  downloadJsonBtn.addEventListener("click", () => {
    if (!subs.length) return;
    const blob = new Blob([JSON.stringify(subs, null, 2) + "\n"], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = "subscriptions.json";
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
  });

  copyCliBtn.addEventListener("click", () => {
    copyText(cliCode.textContent, null, "");
    copyCliBtn.textContent = "Скопировано";
    setTimeout(() => {
      copyCliBtn.textContent = "Скопировать CLI";
    }, 1600);
  });

  renderSubs();
})();
