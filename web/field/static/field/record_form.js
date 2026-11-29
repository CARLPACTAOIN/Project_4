// Record screens: say when the form has changes that aren't saved yet.
(() => {
  const form = document.querySelector("#content-main > form");
  const state = form && form.querySelector(".save-state");
  if (!state) return;
  const snapshot = () => new URLSearchParams(new FormData(form)).toString();
  const saved = snapshot();
  const update = () => {
    const dirty = snapshot() !== saved;
    form.classList.toggle("is-dirty", dirty);
    state.textContent = dirty ? "Unsaved changes" : "";
  };
  form.addEventListener("input", update);
  form.addEventListener("change", update);
})();
