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
// File inputs with data-b64="field": read the file into a hidden base64 field
// so uploads are ordinary urlencoded form posts (with the CSRF token).
document.addEventListener("change", (e) => {
  const input = e.target;
  if (!input.matches("input[type=file][data-b64]")) return;
  const field = input.form && input.form.elements[input.getAttribute("data-b64")];
  const file = input.files && input.files[0];
  if (!field) return;
  field.value = "";
  if (!file) return;
  const max = parseInt(input.getAttribute("data-max") || "0", 10);
  if (max && file.size > max) {
    window.alert("File is too large (max " + Math.round(max / 1024) + " KB).");
    input.value = "";
    return;
  }
  const reader = new FileReader();
  reader.onload = () => {
    const s = String(reader.result || "");
    field.value = s.slice(s.indexOf(",") + 1);
  };
  reader.readAsDataURL(file);
});
