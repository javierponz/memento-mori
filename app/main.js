import {
  BASELINES,
  DEFAULT_FACTORS,
  FACTOR_KEYS,
  WEB_DEFAULT_PROFILE,
  calculateEstimate,
  clamp,
  formatDuration,
  getPerspectiveRange,
  validateBirthDate
} from "./memento-core.js?v=2.0.0-racks.5";
import { countryLabel, getLang, setLang, t } from "./i18n.js?v=2.0.0-racks.5";

const PROFILE_STORAGE_KEY = "memento-mori.web-profile.v2";
const INTENTION_STORAGE_KEY = "memento-mori.daily-intention.v1";
const DAY_MS = 24 * 60 * 60 * 1000;
const WEEK_MS = 7 * DAY_MS;
const MONTH_MS = 365.2425 / 12 * DAY_MS;

function required(selector) {
  const element = document.querySelector(selector);
  if (!element) {
    throw new Error(`Missing required interface element: ${selector}`);
  }
  return element;
}

const elements = {
  profileForm: required("#profile-form"),
  birthDate: required("#birth-date"),
  birthError: required("#birth-error"),
  birthCountry: required("#birth-country"),
  movedCountry: required("#moved-country"),
  moveFields: required("[data-move-fields]"),
  currentCountry: required("#current-country"),
  moveAge: required("#move-age"),
  factors: Object.fromEntries(FACTOR_KEYS.map((key) => [key, required(`#factor-${key}`)])),
  reset: required("[data-reset]"),
  emptyResult: required("[data-empty-result]"),
  result: required("[data-result]"),
  horizonDate: required("[data-horizon-date]"),
  rangeStart: required("[data-range-start]"),
  rangeEnd: required("[data-range-end]"),
  yearsLeft: required("[data-years-left]"),
  weeksLeft: required("[data-weeks-left]"),
  daysLeft: required("[data-days-left]"),
  progressRing: required("[data-progress-ring]"),
  progressNumber: required("[data-progress-number]"),
  progressCopy: required("[data-progress-copy]"),
  liveReadout: required("[data-live-readout]"),
  perspective: required("[data-perspective]"),
  lifeGrid: required("[data-life-grid]"),
  gridCaption: required("[data-grid-caption]"),
  afternoons: required("[data-free-afternoons]"),
  meetings: required("[data-monthly-meetings]"),
  intentionSection: required("[data-intention-section]"),
  intentionForm: required("#intention-form"),
  intention: required("#intention"),
  characterCount: required("[data-character-count]"),
  savedIntention: required("[data-saved-intention]"),
  intentionText: required("[data-intention-text]"),
  complete: required("[data-complete]"),
  clearIntention: required("[data-clear-intention]"),
  copy: required("[data-copy]"),
  toast: required("[data-toast]"),
  storageStatus: required("[data-storage-status]")
};

const metaDescription = document.querySelector('meta[name="description"]');
const langToggleButtons = document.querySelectorAll(".lang-toggle [data-lang]");

let storageAvailable = true;
let currentEstimate = null;
let toastTimer = null;
let currentLang = getLang();

// Tiny {placeholder} substitution so translated strings can carry a computed
// number or date without turning into template-literal soup at every call
// site — matching the spirit of the widget's own key-based L(_:), not a
// general-purpose templating engine this page doesn't need.
function tf(key, vars = {}) {
  let text = t(key, currentLang);
  for (const [name, value] of Object.entries(vars)) {
    text = text.replaceAll(`{${name}}`, String(value));
  }
  return text;
}

function localeTag() {
  return currentLang === "es" ? "es-ES" : "en-US";
}

function readStorage(key, fallback) {
  try {
    const raw = window.localStorage.getItem(key);
    return raw ? JSON.parse(raw) : fallback;
  } catch {
    storageAvailable = false;
    return fallback;
  }
}

function writeStorage(key, value) {
  try {
    window.localStorage.setItem(key, JSON.stringify(value));
    return true;
  } catch {
    storageAvailable = false;
    updateStorageStatus();
    showToast(t("js.toast.storageUnavailable", currentLang));
    return false;
  }
}

function removeStorage(key) {
  try {
    window.localStorage.removeItem(key);
  } catch {
    storageAvailable = false;
  }
}

function updateStorageStatus() {
  elements.storageStatus.textContent = storageAvailable
    ? t("js.storageStatus.local", currentLang)
    : t("js.storageStatus.unavailable", currentLang);
}

function toInputDate(date) {
  const year = date.getFullYear();
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

function formatDate(date) {
  return new Intl.DateTimeFormat(localeTag(), {
    day: "numeric",
    month: "long",
    year: "numeric",
    timeZone: "UTC"
  }).format(date);
}

function formatNumber(value) {
  return Math.max(0, Math.round(value)).toLocaleString(localeTag());
}

function showToast(message) {
  window.clearTimeout(toastTimer);
  elements.toast.textContent = message;
  elements.toast.hidden = false;
  toastTimer = window.setTimeout(() => {
    elements.toast.hidden = true;
  }, 4200);
}

function hydrateCountries() {
  for (const select of [elements.birthCountry, elements.currentCountry]) {
    const previousValue = select.value;
    select.replaceChildren();
    for (const [code, baseline] of Object.entries(BASELINES)) {
      const option = document.createElement("option");
      option.value = code;
      option.textContent = `${countryLabel(code, baseline, currentLang)} · ${baseline.years.toFixed(1)} ${t("countries.yearsUnit", currentLang)}`;
      select.append(option);
    }
    if (previousValue) {
      select.value = previousValue;
    }
  }
}

// The country of residence and the age of moving only matter if they really
// differ from the country of birth; hiding them by default avoids offering a
// lever that is not connected to anything (same decision as in the widget).
function updateMoveFieldsVisibility() {
  elements.moveFields.hidden = !elements.movedCountry.checked;
}

function profileForEstimate() {
  const birthCountry = elements.birthCountry.value || WEB_DEFAULT_PROFILE.birthCountry;
  const movedCountry = elements.movedCountry.checked;
  const currentCountry = movedCountry ? elements.currentCountry.value || birthCountry : birthCountry;
  const moveAge = movedCountry ? Number.parseFloat(elements.moveAge.value) || 0 : 0;
  const factors = Object.fromEntries(
    FACTOR_KEYS.map((key) => [key, elements.factors[key].value || DEFAULT_FACTORS[key]])
  );
  return {
    birthDate: elements.birthDate.value,
    country: birthCountry,
    birthCountry,
    currentCountry,
    moveAge,
    ...factors
  };
}

function validateForm(now = new Date()) {
  const validation = validateBirthDate(elements.birthDate.value, now);
  elements.birthError.hidden = validation.valid;
  elements.birthError.textContent = validation.valid ? "" : t(validation.messageKey, currentLang);
  elements.birthDate.setAttribute("aria-invalid", String(!validation.valid));
  return validation.valid;
}

function renderLifeGrid(estimate) {
  const livedYears = clamp(Math.floor(estimate.ageYears), 0, 100);
  const centralYears = clamp(Math.ceil(estimate.lifeExpectancyYears), 0, 100);
  const rangeEndYears = clamp(Math.ceil(estimate.lifeExpectancyYears + 7), 0, 100);
  const fragment = document.createDocumentFragment();

  for (let year = 1; year <= 100; year += 1) {
    const cell = document.createElement("span");
    cell.className = "life-year";
    if (year <= livedYears) {
      cell.classList.add("lived");
    } else if (year <= centralYears) {
      cell.classList.add("remaining");
    } else if (year <= rangeEndYears) {
      cell.classList.add("range");
    }
    fragment.append(cell);
  }

  elements.lifeGrid.replaceChildren(fragment);
  elements.lifeGrid.setAttribute(
    "aria-label",
    tf("js.gridAria", { lived: livedYears, central: Math.round(estimate.lifeExpectancyYears) })
  );
  elements.gridCaption.textContent = tf("js.gridCaption", {
    lived: livedYears,
    central: Math.round(estimate.lifeExpectancyYears),
    range: Math.round(estimate.lifeExpectancyYears + 7)
  });
}

function renderEstimate(estimate, now) {
  const range = getPerspectiveRange(estimate);
  const remainingMs = Math.max(0, estimate.remainingMs);
  const exactYears = remainingMs / (365.2425 * DAY_MS);
  const progressPercent = Math.round(estimate.progress * 100);

  currentEstimate = estimate;
  elements.emptyResult.hidden = true;
  elements.result.hidden = false;
  elements.reset.hidden = false;
  elements.perspective.hidden = false;
  elements.intentionSection.hidden = false;
  elements.horizonDate.textContent = formatDate(estimate.deathDate);
  elements.rangeStart.textContent = formatDate(range.start);
  elements.rangeEnd.textContent = formatDate(range.end);
  elements.yearsLeft.textContent = exactYears.toLocaleString(localeTag(), {
    maximumFractionDigits: 1,
    minimumFractionDigits: 1
  });
  elements.weeksLeft.textContent = formatNumber(remainingMs / WEEK_MS);
  elements.daysLeft.textContent = formatNumber(remainingMs / DAY_MS);
  elements.progressRing.style.setProperty("--progress", `${progressPercent * 3.6}deg`);
  elements.progressNumber.textContent = `${progressPercent}%`;
  elements.progressCopy.textContent = `${progressPercent}%`;
  elements.liveReadout.textContent = tf("js.liveReadout", {
    date: new Intl.DateTimeFormat(localeTag(), { day: "2-digit", month: "2-digit", year: "numeric" }).format(now)
  });
  elements.afternoons.textContent = formatNumber(remainingMs / WEEK_MS);
  elements.meetings.textContent = formatNumber(remainingMs / MONTH_MS);
  renderLifeGrid(estimate);
}

function clearEstimate() {
  currentEstimate = null;
  elements.emptyResult.hidden = false;
  elements.result.hidden = true;
  elements.reset.hidden = true;
  elements.perspective.hidden = true;
  elements.intentionSection.hidden = true;
  elements.lifeGrid.replaceChildren();
}

function calculateAndRender({ persist = true, announce = false } = {}) {
  const now = new Date();
  if (!validateForm(now)) {
    clearEstimate();
    elements.birthDate.focus();
    return false;
  }

  const profile = profileForEstimate();
  const estimate = calculateEstimate(profile, now);
  renderEstimate(estimate, now);
  if (persist) {
    writeStorage(PROFILE_STORAGE_KEY, profile);
  }
  if (announce) {
    showToast(t("js.toast.calculated", currentLang));
  }
  return true;
}

function renderIntention(value) {
  const text = typeof value?.text === "string" ? value.text.trim() : "";
  const completed = Boolean(value?.completed);
  elements.intention.value = text;
  elements.characterCount.value = String(text.length);
  elements.savedIntention.hidden = !text;
  elements.intentionText.textContent = text;
  elements.complete.setAttribute("aria-pressed", String(completed));
  elements.complete.setAttribute(
    "aria-label",
    completed ? t("js.intention.markPending", currentLang) : t("js.intention.markComplete", currentLang)
  );
}

function applyProfileToForm(storedProfile) {
  elements.birthDate.value = typeof storedProfile.birthDate === "string" ? storedProfile.birthDate : "";
  elements.birthCountry.value = BASELINES[storedProfile.birthCountry]
    ? storedProfile.birthCountry
    : WEB_DEFAULT_PROFILE.birthCountry;
  const movedCountry = Boolean(
    storedProfile.currentCountry && storedProfile.currentCountry !== storedProfile.birthCountry
  );
  elements.movedCountry.checked = movedCountry;
  elements.currentCountry.value = BASELINES[storedProfile.currentCountry]
    ? storedProfile.currentCountry
    : elements.birthCountry.value;
  elements.moveAge.value = String(Number.parseFloat(storedProfile.moveAge) || 0);
  updateMoveFieldsVisibility();
  for (const key of FACTOR_KEYS) {
    elements.factors[key].value = storedProfile[key] || DEFAULT_FACTORS[key];
  }
}

// "1992-06-19" is the same example birth date the native widget starts with
// on first install (defaultBirthDate in MementoMoriMenuBar.swift): the preview
// is not a made-up figure for the web, it is literally the first thing someone
// would see after installing it.
function startPreviewCountdown() {
  const chips = document.querySelectorAll("[data-preview-countdown]");
  if (!chips.length) {
    return;
  }
  const previewProfile = {
    birthDate: "1992-06-19",
    birthCountry: "WLD",
    currentCountry: "WLD",
    moveAge: 0,
    ...DEFAULT_FACTORS
  };
  const tick = () => {
    const estimate = calculateEstimate(previewProfile, new Date());
    const text = formatDuration(estimate.remainingMs, "full");
    for (const chip of chips) {
      chip.textContent = text;
    }
  };
  tick();
  window.setInterval(tick, 1000);
}

// Applies the current language to everything that doesn't recalculate itself:
// the static text marked with data-i18n*, the <title>/meta description, the
// country labels (they depend on the language) and, if a result is already on
// screen, its formatted dates and texts -if the latter isn't retranslated, the
// result ends up halfway between the two languages.
function applyTranslations(lang) {
  currentLang = lang;
  document.documentElement.lang = lang;
  document.title = t("meta.title", lang);
  if (metaDescription) {
    metaDescription.setAttribute("content", t("meta.description", lang));
  }

  for (const el of document.querySelectorAll("[data-i18n]")) {
    el.textContent = t(el.getAttribute("data-i18n"), lang);
  }
  for (const el of document.querySelectorAll("[data-i18n-html]")) {
    el.innerHTML = t(el.getAttribute("data-i18n-html"), lang);
  }
  for (const el of document.querySelectorAll("[data-i18n-aria-label]")) {
    el.setAttribute("aria-label", t(el.getAttribute("data-i18n-aria-label"), lang));
  }
  for (const el of document.querySelectorAll("[data-i18n-placeholder]")) {
    el.setAttribute("placeholder", t(el.getAttribute("data-i18n-placeholder"), lang));
  }
  for (const button of langToggleButtons) {
    button.setAttribute("aria-pressed", String(button.dataset.lang === lang));
  }

  hydrateCountries();
  updateStorageStatus();
  if (!elements.birthError.hidden) {
    validateForm();
  }
  if (currentEstimate) {
    renderEstimate(currentEstimate, new Date());
  }
}

function loadInitialState() {
  applyTranslations(currentLang);
  const storedProfile = readStorage(PROFILE_STORAGE_KEY, WEB_DEFAULT_PROFILE);
  const storedIntention = readStorage(INTENTION_STORAGE_KEY, { text: "", completed: false });
  elements.birthDate.max = toInputDate(new Date());
  applyProfileToForm(storedProfile);
  renderIntention(storedIntention);

  if (elements.birthDate.value && validateBirthDate(elements.birthDate.value).valid) {
    calculateAndRender({ persist: false });
  } else {
    clearEstimate();
  }
}

elements.profileForm.addEventListener("submit", (event) => {
  event.preventDefault();
  calculateAndRender({ announce: true });
});

elements.birthDate.addEventListener("input", () => {
  if (!elements.birthError.hidden) {
    validateForm();
  }
});

elements.movedCountry.addEventListener("change", updateMoveFieldsVisibility);

for (const button of langToggleButtons) {
  button.addEventListener("click", () => {
    if (button.dataset.lang === currentLang) {
      return;
    }
    setLang(button.dataset.lang);
    applyTranslations(button.dataset.lang);
  });
}

elements.reset.addEventListener("click", () => {
  const confirmed = window.confirm(t("js.resetConfirm", currentLang));
  if (!confirmed) {
    return;
  }
  removeStorage(PROFILE_STORAGE_KEY);
  removeStorage(INTENTION_STORAGE_KEY);
  applyProfileToForm(WEB_DEFAULT_PROFILE);
  elements.birthError.hidden = true;
  elements.birthDate.setAttribute("aria-invalid", "false");
  renderIntention({ text: "", completed: false });
  clearEstimate();
  showToast(t("js.toast.dataDeleted", currentLang));
});

elements.intention.addEventListener("input", () => {
  elements.characterCount.value = String(elements.intention.value.length);
});

elements.intentionForm.addEventListener("submit", (event) => {
  event.preventDefault();
  const text = elements.intention.value.trim();
  if (!text) {
    showToast(t("js.toast.intentionRequired", currentLang));
    elements.intention.focus();
    return;
  }
  const value = { text, completed: false, savedAt: new Date().toISOString() };
  writeStorage(INTENTION_STORAGE_KEY, value);
  renderIntention(value);
  showToast(t("js.toast.intentionSaved", currentLang));
});

elements.complete.addEventListener("click", () => {
  const value = {
    text: elements.intentionText.textContent.trim(),
    completed: elements.complete.getAttribute("aria-pressed") !== "true",
    savedAt: new Date().toISOString()
  };
  writeStorage(INTENTION_STORAGE_KEY, value);
  renderIntention(value);
});

elements.clearIntention.addEventListener("click", () => {
  removeStorage(INTENTION_STORAGE_KEY);
  renderIntention({ text: "", completed: false });
  showToast(t("js.toast.intentionDeleted", currentLang));
});

elements.copy.addEventListener("click", async () => {
  if (!currentEstimate) {
    return;
  }
  const range = getPerspectiveRange(currentEstimate);
  const summary = [
    t("js.copySummary.title", currentLang),
    `${t("js.copySummary.horizon", currentLang)} ${formatDate(currentEstimate.deathDate)}`,
    `${t("js.copySummary.range", currentLang)} ${formatDate(range.start)} — ${formatDate(range.end)}`,
    t("js.copySummary.disclaimer", currentLang)
  ].join("\n");

  try {
    await navigator.clipboard.writeText(summary);
    showToast(t("js.toast.copied", currentLang));
  } catch {
    showToast(t("js.toast.copyFailed", currentLang));
  }
});

loadInitialState();
startPreviewCountdown();
