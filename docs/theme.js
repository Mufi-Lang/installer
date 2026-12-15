(() => {
  const storageKey = "mufiz-theme";
  const system = matchMedia("(prefers-color-scheme: dark)");
  const root = document.documentElement;
  let preference = readPreference();
  let selector;
  let logo;
  let lightLogo;

  function readPreference() {
    try {
      const value = localStorage.getItem(storageKey);
      if (value === "light" || value === "dark") return value;
    } catch {
      // Follow the system when storage is unavailable.
    }
    return "system";
  }

  function applyTheme() {
    const theme = preference === "system" ? (system.matches ? "dark" : "light") : preference;
    root.dataset.theme = theme;
    if (logo) logo.src = theme === "dark" ? logo.dataset.darkSrc : lightLogo;
    if (selector) selector.value = preference;
  }

  applyTheme();
  system.addEventListener("change", applyTheme);
  window.addEventListener("storage", (event) => {
    if (event.key === storageKey || event.key === null) {
      preference = readPreference();
      applyTheme();
    }
  });

  document.addEventListener("DOMContentLoaded", () => {
    logo = document.querySelector("#site-logo");
    lightLogo = logo?.getAttribute("src");
    selector = document.querySelector("#site-theme");
    applyTheme();
    if (!selector) return;
    selector.addEventListener("change", () => {
      preference = selector.value;
      try {
        if (preference === "system") localStorage.removeItem(storageKey);
        else localStorage.setItem(storageKey, preference);
      } catch {
        // The selection still applies for this page.
      }
      applyTheme();
    });
    selector.closest(".theme-control").hidden = false;
  });
})();
