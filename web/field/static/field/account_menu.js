// The account menu: a native popover, so opening, Escape and outside clicks work without this file.
(() => {
  const form = document.getElementById("sign-out-form");
  const dialog = document.getElementById("sign-out-dialog");
  const trigger = document.querySelector(".account-trigger");
  const menu = document.getElementById("account-menu");
  if (!form || !dialog || !trigger || !menu) return;

  if (menu.hidePopover) {
    trigger.setAttribute("aria-expanded", "false");
    menu.addEventListener("toggle", (event) => {
      trigger.setAttribute("aria-expanded", String(event.newState === "open"));
    });
    // Tabbing past either end closes the menu, so it never covers the focused element.
    trigger.closest(".account").addEventListener("focusout", ({ relatedTarget }) => {
      if (relatedTarget && relatedTarget !== trigger && !menu.contains(relatedTarget)) menu.hidePopover();
    });
  }

  // Without dialog support the form signs out directly.
  if (!dialog.showModal) return;
  form.addEventListener("submit", (event) => {
    if (dialog.contains(event.submitter)) return;
    event.preventDefault();
    menu.hidePopover?.();
    trigger.focus(); // Cancelling returns here; the sign-out button is hidden again by then.
    dialog.showModal();
  });
  dialog.querySelector("[data-cancel]").addEventListener("click", () => dialog.close());
  let pressedBackdrop = false;
  dialog.addEventListener("pointerdown", (event) => { pressedBackdrop = event.target === dialog; });
  dialog.addEventListener("click", (event) => {
    if (pressedBackdrop && event.target === dialog) dialog.close();
  });
})();
