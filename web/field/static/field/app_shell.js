// Shared small-screen behaviour: the navigation drawer, collapsible sections, long lists and option panels.
// CSS decides what is hidden at each width; this file only keeps state and accessibility in step.
(() => {
  const compact = window.matchMedia("(max-width: 67.99rem)"); // Below this the sidebar is a drawer.
  const phone = window.matchMedia("(max-width: 47.99rem)");

  // Navigation drawer
  const drawer = document.getElementById("site-nav");
  const opener = document.querySelector("[data-nav-open]");
  if (drawer && opener) {
    const root = document.documentElement;
    const close = drawer.querySelector("[data-nav-close]");
    const menu = drawer.querySelector("[popover]"); // Account menu
    const menuIsOpen = () => Boolean(menu?.hidePopover) && menu.matches(":popover-open");
    const isOpen = () => root.classList.contains("nav-open");

    const setOpen = (open, moveFocus = true) => {
      if (open === isOpen()) return;
      if (!open && menuIsOpen()) menu.hidePopover();
      root.classList.toggle("nav-open", open);
      opener.setAttribute("aria-expanded", String(open));
      // Everything behind the drawer is out of reach while it is open.
      for (const element of document.querySelectorAll(".skip-link, .topbar, .workspace > .content, #container > nav, #container > .main, #footer")) {
        element.inert = open;
      }
      if (open) {
        drawer.setAttribute("role", "dialog");
        drawer.setAttribute("aria-modal", "true");
        drawer.querySelector("nav").scrollTop = 0;
        close.focus();
      } else {
        drawer.removeAttribute("role");
        drawer.removeAttribute("aria-modal");
        if (moveFocus) opener.focus();
      }
    };

    opener.addEventListener("click", () => setOpen(true));
    close.addEventListener("click", () => setOpen(false));
    document.querySelector("[data-nav-backdrop]").addEventListener("click", () => setOpen(false));
    document.addEventListener("keydown", (event) => {
      if (!isOpen() || document.querySelector("dialog[open]")) return;
      // The first Escape closes the account menu, the next one the drawer.
      if (event.key === "Escape" && !menuIsOpen()) setOpen(false);
      if (event.key !== "Tab") return;
      const stops = [...drawer.querySelectorAll("a[href], button")].filter((element) => element.getClientRects().length);
      const edge = event.shiftKey ? stops[0] : stops.at(-1);
      if (document.activeElement === edge) {
        event.preventDefault();
        (event.shiftKey ? stops.at(-1) : stops[0]).focus();
      }
    });
    compact.addEventListener("change", () => setOpen(false, false));
    // A page restored by the back button must not come back with the drawer open.
    window.addEventListener("pagehide", () => setOpen(false, false));
  }

  // Panels that fold away behind a button on phones (list filters and sorting).
  for (const button of document.querySelectorAll("[data-toggle]")) {
    const panel = document.getElementById(button.dataset.toggle);
    button.addEventListener("click", () => {
      button.setAttribute("aria-expanded", String(panel.classList.toggle("is-open")));
    });
  }

  // Sections marked data-collapse: on phones the heading becomes a button that opens the section.
  const sections = [...document.querySelectorAll("[data-collapse]")];
  const setSection = (section, open) => {
    section.classList.toggle("is-open", open);
    section.querySelector(".collapse-button")?.setAttribute("aria-expanded", String(open));
  };
  // Links to a section (the report briefing) open it before the browser scrolls there.
  const openTarget = (hash) => {
    const section = hash.length > 1 ? document.getElementById(hash.slice(1))?.closest("[data-collapse]") : null;
    if (section) setSection(section, true);
    return section;
  };
  const layoutSections = () => {
    for (const section of sections) {
      const heading = section.querySelector(".surface-head :is(h2, h3)");
      const button = heading.querySelector(".collapse-button");
      if (phone.matches && !button) {
        const toggle = document.createElement("button");
        toggle.type = "button";
        toggle.className = "collapse-button";
        toggle.setAttribute("aria-expanded", String(section.classList.contains("is-open")));
        toggle.append(...heading.childNodes);
        toggle.addEventListener("click", () => setSection(section, !section.classList.contains("is-open")));
        heading.append(toggle);
      } else if (!phone.matches && button) {
        button.replaceWith(...button.childNodes);
      }
    }
  };
  if (sections.length) {
    layoutSections();
    phone.addEventListener("change", layoutSections);
    document.addEventListener("click", (event) => {
      const link = event.target.closest('a[href^="#"]');
      if (link) openTarget(link.hash);
    });
    openTarget(window.location.hash)?.scrollIntoView();
  }

  // Long lists marked data-limit: phones start with the first few rows and a button for the rest.
  for (const list of document.querySelectorAll("[data-limit]")) {
    const limit = Number(list.dataset.limit);
    const rows = [...list.children];
    if (rows.length <= limit) continue;
    rows.slice(limit).forEach((row) => row.classList.add("over-limit"));
    const more = document.createElement("button");
    more.type = "button";
    more.className = "button show-all";
    more.textContent = `Show all ${rows.length}`;
    more.addEventListener("click", () => {
      rows.forEach((row) => row.classList.remove("over-limit"));
      more.remove();
      rows[limit].querySelector("a")?.focus({ preventScroll: true });
    });
    (list.closest("table") || list).after(more);
  }
})();
