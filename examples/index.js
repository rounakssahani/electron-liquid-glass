// Renderer side for examples – tweak liquid glass
const { ipcRenderer } = require("electron");
const liquidGlass = require("../dist/index").default;

let viewId = null;
let controlsSubviewId = null;
let controlsObserver = null;

ipcRenderer.on("glass-ready", async (_event, { viewId: id }) => {
  viewId = id;
  await ensureControlsSubview();
});

function send(type, value) {
  if (viewId == null) return;
  ipcRenderer.send("glass-set", { type, value });
}

function buildButtons(containerId, type, values) {
  const container = document.getElementById(containerId);
  values.forEach((v) => {
    const btn = document.createElement("button");
    btn.textContent = typeof v === "object" && v.name !== undefined ? v.name : String(v);
    btn.addEventListener("click", () => {
      const value = typeof v === "object" && v.value !== undefined ? v.value : v;
      send(type, value);
      [...container.children].forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");
    });
    container.appendChild(btn);
  });
}

function measureElementFrame(element) {
  const rect = element.getBoundingClientRect();
  return {
    x: rect.x,
    y: rect.y,
    width: rect.width,
    height: rect.height,
  };
}

async function ensureControlsSubview() {
  const controls = document.getElementById("controls");
  if (!controls || typeof ipcRenderer.invoke !== "function") return;

  const frame = measureElementFrame(controls);
  const id = await ipcRenderer.invoke("glass-add-subview", {
    frame,
    options: {
      cornerRadius: 18,
      tintColor: "#20000010",
    },
  });

  if (typeof id !== "number" || id < 0) return;
  controlsSubviewId = id;

  const update = () => {
    if (controlsSubviewId == null) return;
    const nextFrame = measureElementFrame(controls);
    ipcRenderer.send("glass-update-frame", {
      id: controlsSubviewId,
      frame: nextFrame,
    });
  };

  update();

  if (typeof ResizeObserver !== "undefined") {
    controlsObserver?.disconnect();
    controlsObserver = new ResizeObserver(() => update());
    controlsObserver.observe(controls);
  }

  window.addEventListener("resize", update, { passive: true });
  window.addEventListener("scroll", update, { passive: true });
}

// Only expose production-safe settings
buildButtons(
  "variant-buttons",
  "variant",
  Object.entries(liquidGlass.GlassMaterialVariant).map(([name, value]) => {
    return { name, value };
  })
);
buildButtons("scrim-buttons", "scrim", [0, 1]);
buildButtons("subdued-buttons", "subdued", [0, 1]);
