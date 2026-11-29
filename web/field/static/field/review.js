// Phones: the decision buttons stay docked at the bottom, and the note opens only when returning an observation.
// Without JavaScript the note field simply stays visible (see the scripting media query in workspace.css).
(() => {
  const form = document.querySelector("form.decision");
  if (!form) return;
  const phone = window.matchMedia("(max-width: 47.99rem)");
  const note = form.querySelector("textarea");
  const returning = form.querySelector('[value="needs_correction"]');

  if (note.value) form.classList.add("is-returning");
  returning.addEventListener("click", (event) => {
    if (!phone.matches || form.classList.contains("is-returning")) return;
    event.preventDefault();
    form.classList.add("is-returning");
    note.focus({ preventScroll: true });
    form.scrollIntoView({ block: "end" });
  });
  form.querySelector("[data-cancel-return]").addEventListener("click", () => {
    form.classList.remove("is-returning");
    returning.focus({ preventScroll: true });
  });
  if (phone.matches && form.querySelector(".alert")) form.scrollIntoView({ block: "end" });
})();
