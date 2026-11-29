(() => {
  const form = document.getElementById("sign-out-form");
  const dialog = document.getElementById("sign-out-dialog");
  // Without dialog support the form signs out directly.
  if (!form || !dialog?.showModal) return;

  form.addEventListener("submit", (event) => {
    if (dialog.contains(event.submitter)) return;
    event.preventDefault();
    dialog.showModal();
  });
  dialog.querySelector("[data-cancel]").addEventListener("click", () => dialog.close());
  let pressedBackdrop = false;
  dialog.addEventListener("pointerdown", (event) => { pressedBackdrop = event.target === dialog; });
  dialog.addEventListener("click", (event) => {
    if (pressedBackdrop && event.target === dialog) dialog.close();
  });
})();
