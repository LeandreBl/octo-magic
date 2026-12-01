// Drives tests/bench_web.gd in headless Chromium (GPU through ANGLE/Vulkan) and
// prints its BENCH lines. usage: node tools/bench_web.mjs <url> [seconds]
// (serve the export, e.g. python3 -m http.server). Env: CHROME (its binary;
// default: Playwright's), SHADERLOG=1 logs each shader compiled after
// "BENCH start" (a freeze on some browsers: View.warm should have drawn it),
// SHADERALL=1 from the page's load, ALL=1 every console line.
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const [url, secs = 120] = process.argv.slice(2);
const chrome = process.env.CHROME || process.env.HOME + "/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome";
const profile = mkdtempSync(join(tmpdir(), "bench-"));  // ~120 MB: removed at the end
const ch = spawn(chrome, ["--no-sandbox", "--headless=new", "--use-angle=vulkan", "--enable-features=Vulkan",
  "--ignore-gpu-blocklist", "--window-size=1280,720", "--user-data-dir=" + profile,
  "--remote-debugging-port=9339", "--autoplay-policy=no-user-gesture-required", "about:blank"], { stdio: "ignore" });
const kill = () => { ch.kill("SIGKILL"); setTimeout(() => { rmSync(profile, { recursive: true, force: true }); process.exit(0); }, 500); };
setTimeout(kill, secs * 1000);
let list;
for (let i = 0; i < 50; i++) {
  try { list = await (await fetch("http://127.0.0.1:9339/json")).json(); break; } catch { await new Promise(r => setTimeout(r, 200)); }
}
const page = list.find(t => t.type === "page");
const ws = new WebSocket(page.webSocketDebuggerUrl);
let id = 0;
const send = (method, params = {}) => ws.send(JSON.stringify({ id: ++id, method, params }));
ws.onmessage = (m) => {
  const d = JSON.parse(m.data);
  if (d.method === "Runtime.exceptionThrown") console.log("EXC", JSON.stringify(d.params).slice(0, 500));
  if (d.method === "Runtime.consoleAPICalled") {
    const s = d.params.args.map(a => a.value ?? a.description).join(" ");
    if (process.env.ALL || /BENCH|ERROR|WARNING/.test(s)) console.log(s);
    if (/BENCH done/.test(s)) kill();
  }
};
// Each fragment shader compiled after "BENCH start": its material's uniforms and its variant's defines.
const SHADERLOG = `(() => {
  const P = WebGL2RenderingContext.prototype, ss = P.shaderSource, t0 = performance.now(); window.__all = SHADERALL;
  P.shaderSource = function (sh, src) {
    if ((window.__benchOn || window.__all) && (!/gl_Position\\s*=/.test(src) || /out_velocity|PARTICLE|userdata/i.test(src) && !/frag_color/.test(src))) { const kind = /gl_Position\\s*=/.test(src) ? "PROCESS " : "";
      const L = src.split("\\n");
      const i = L.findIndex(l => /uniform MaterialUniforms/.test(l));
      const mu = i >= 0 ? L.slice(i + 1, L.findIndex((l, j) => j > i && /};/.test(l))).map(l => l.trim().split(" ").pop().replace(/^m_/, "").replace(";", "")).join(",") : "-";
      const defs = L.filter(l => /^#define /.test(l) && !/MAX_|samplerExt|ViewIndex|MULTIVIEW|SHADER_IS|_USED/.test(l)).map(l => l.replace("#define", "").trim())
        .filter(d => !/^(MATERIAL_UNIFORMS_USED|VERTEX_CODE_USED|FRAGMENT_CODE_USED|DIFFUSE_BURLEY|SPECULAR_SCHLICK_GGX)$/.test(d)).join(" ");
      console.log("BENCH shader " + ((performance.now() - t0) / 1000).toFixed(1) + "s " + kind + "[" + mu.slice(0, 200) + "] " + defs.slice(0, 4000));
    }
    return ss.call(this, sh, src);
  };
  const cl = console.log;
  console.log = function (...a) { if (String(a[0]).startsWith("BENCH start")) window.__benchOn = true; return cl.apply(this, a); };
})();`;
ws.onopen = () => {
  send("Runtime.enable");
  send("Page.enable");
  if (process.env.SHADERLOG) send("Page.addScriptToEvaluateOnNewDocument", { source: SHADERLOG.replace("SHADERALL", process.env.SHADERALL ? "true" : "false") });
  send("Page.navigate", { url });
};
