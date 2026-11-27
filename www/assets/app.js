// ShaDNS portal helpers (CSP-safe: no inline handlers).
document.addEventListener("change", (e) => {
  const el = e.target;
  if (el.matches("[data-autosubmit]")) el.form.requestSubmit ? el.form.requestSubmit() : el.form.submit();
});
document.addEventListener("click", (e) => {
  const copy = e.target.closest("[data-copy]");
  if (copy) {
    const text = copy.getAttribute("data-copy");
    navigator.clipboard && navigator.clipboard.writeText(text).then(() => {
      const old = copy.textContent;
      copy.textContent = "Copied";
      setTimeout(() => (copy.textContent = old), 1200);
    });
  }
  const conf = e.target.closest("[data-confirm]");
  if (conf && !window.confirm(conf.getAttribute("data-confirm"))) e.preventDefault();
});
// Toggle all checkboxes in a table
document.addEventListener("change", (e) => {
  const all = e.target.closest("[data-check-all]");
  if (!all) return;
  const scope = document.querySelector(all.getAttribute("data-check-all"));
  scope && scope.querySelectorAll("input[type=checkbox][name]").forEach((c) => (c.checked = all.checked));
});
