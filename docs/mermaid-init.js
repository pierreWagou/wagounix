// Render ```mermaid blocks in mdBook pages (client-side, pinned CDN build).
window.addEventListener("DOMContentLoaded", async () => {
  const blocks = [...document.querySelectorAll("code.language-mermaid")];
  if (!blocks.length || window.mermaid) return;
  try {
    await new Promise((resolve, reject) => {
      const s = document.createElement("script");
      s.src = "https://cdn.jsdelivr.net/npm/mermaid@10.9.3/dist/mermaid.min.js";
      s.onload = resolve;
      s.onerror = reject;
      document.head.appendChild(s);
    });
    const dark = window.matchMedia("(prefers-color-scheme: dark)").matches;
    window.mermaid.initialize({ startOnLoad: false, theme: dark ? "dark" : "default" });
    blocks.forEach((code) => {
      const div = document.createElement("div");
      div.className = "mermaid";
      div.textContent = code.textContent;
      code.parentElement.replaceWith(div);
    });
    await window.mermaid.run({ querySelector: ".mermaid" });
  } catch (e) {
    console.warn("mermaid rendering failed:", e);
  }
});
