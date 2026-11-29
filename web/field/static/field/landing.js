// Sign-in page: reveal-password toggle and a busy state while the form submits.
document.addEventListener("DOMContentLoaded", () => {
  const form = document.querySelector("[data-signin-form]");
  if (!form) return;

  const toggle = form.querySelector(".password-toggle");
  const password = toggle && document.getElementById(toggle.getAttribute("aria-controls"));
  if (toggle && password) {
    toggle.hidden = false;
    toggle.addEventListener("click", () => {
      const showing = password.type === "text";
      password.type = showing ? "password" : "text";
      toggle.textContent = showing ? "Show" : "Hide";
      toggle.setAttribute("aria-pressed", String(!showing));
      toggle.setAttribute("aria-label", showing ? "Show password" : "Hide password");
    });
    toggle.setAttribute("aria-label", "Show password");
  }

  form.addEventListener("submit", (event) => {
    const button = form.querySelector('button[type="submit"]');
    if (button.classList.contains("is-busy")) {
      event.preventDefault();  // Ignore a second click while the first sign-in is in flight.
      return;
    }
    if (password) password.type = "password";
    button.setAttribute("aria-disabled", "true");
    button.classList.add("is-busy");
    button.querySelector("span").textContent = "Signing in…";
  });
});
