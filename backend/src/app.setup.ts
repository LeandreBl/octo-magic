import { existsSync } from "node:fs";
import { extname, join, resolve } from "node:path";
import type { NestExpressApplication } from "@nestjs/platform-express";
import { json, raw, type NextFunction, type Request, type Response } from "express";
import { HttpExceptionFilter } from "./common/http-exception.filter";

const MAX_JSON = "512kb";
// The game's files the image precompresses (Dockerfile), by extension.
const PRECOMPRESSED: Record<string, string> = {
  ".wasm": "application/wasm",
  ".pck": "application/octet-stream",
  ".js": "text/javascript; charset=UTF-8",
};
const MAX_BUNDLE = "4mb";
// Nest routes served outside the /api prefix.
const ROOT_ROUTES = ["health", "api/config"];

/** Everything main.ts and the tests share: routes, bodies, errors. */
export function setupApp(app: NestExpressApplication, webDir?: string, adminDir?: string, adminHost?: string) {
  app.setGlobalPrefix("api", { exclude: ROOT_ROUTES });
  app.useGlobalFilters(new HttpExceptionFilter());
  app.enableCors();

  // Bodies per route, whatever the Content-Type the game sends: the profile
  // is JSON, spells are zips, the forge's requests pass through untouched.
  const any = () => true;
  app.use("/api/characters", json({ limit: MAX_JSON, type: any }));
  app.use("/api/admin", json({ limit: MAX_JSON, type: any }));
  app.use("/api/forge", raw({ limit: MAX_JSON, type: any }));
  app.use("/api/spells", raw({ limit: MAX_BUNDLE, type: any }));
  app.use((err: { status?: number; type?: string }, _req: Request, res: Response, next: NextFunction) => {
    if (!err.type) return next(err);
    const tooLarge = err.type === "entity.too.large";
    res.status(err.status ?? 400).json({ error: tooLarge ? "body too large" : "invalid JSON" });
  });

  // The admin panel's own host (ADMIN_HOST): its page on every route but the
  // API's (and /health), the panel's files (/admin/assets) and the site's (/assets).
  const admin = adminDir || resolve(__dirname, "../../admin/dist");
  app.use((req: Request, res: Response, next: NextFunction) => {
    if (!adminHost || req.hostname !== adminHost || req.method !== "GET" || /^\/(api|admin|assets|health)(\/|$)/.test(req.path)) return next();
    res.sendFile("index.html", { root: admin }, (err) => err && next(err));
  });

  // The website (web/: landing, account, /terms, /privacy, the game page)
  // and, in the image, the game's web export under /godot. Locally (no
  // WEB_DIR) the repository's web/ and assets/, from src/ or dist/ alike.
  const web = webDir || resolve(__dirname, "../../web");
  // The game's files precompressed at build (Dockerfile: .br, .gz beside
  // them): served compressed to the browsers that take it, the wasm 39 -> 7 MB.
  app.use("/godot", (req: Request, res: Response, next: NextFunction) => {
    const type = PRECOMPRESSED[extname(req.path)];
    if ((req.method !== "GET" && req.method !== "HEAD") || !type) return next();
    // Accepted encodings, but those refused with q=0.
    const accepts = String(req.headers["accept-encoding"] ?? "").split(",")
      .map((e) => e.trim().split(/\s*;\s*q=/))
      .filter(([, q]) => q === undefined || Number(q) > 0)
      .map(([e]) => e);
    const root = join(web, "godot");
    for (const [encoding, ext] of [["br", ".br"], ["gzip", ".gz"]]) {
      if (!accepts.includes(encoding) || !existsSync(join(root, req.path + ext))) continue;
      // Headers set only when the file goes out (an error page is not compressed).
      const headers = { "Content-Encoding": encoding, "Content-Type": type, Vary: "Accept-Encoding" };
      return res.sendFile(req.path + ext, { root, headers }, (err) => err && next(err));
    }
    next();
  });
  app.useStaticAssets(web, { extensions: ["html"] });
  app.useStaticAssets(resolve(__dirname, "../../assets"), { prefix: "/assets" });

  // The admin panel (admin/, a single page app) on /admin of every host too:
  // its files, else its page for any of its routes. Locally (no ADMIN_DIR),
  // the repository's build.
  app.useStaticAssets(admin, { prefix: "/admin" });
  app.use("/admin", (req: Request, res: Response, next: NextFunction) => {
    if (req.method !== "GET" || !existsSync(join(admin, "index.html"))) return next();
    res.sendFile("index.html", { root: admin });
  });

  // Any other page: the site's 404 (English under /en). Express runs this
  // before Nest's routes, registered at init, so those are let through; an
  // unknown /api route keeps Nest's JSON 404.
  app.use((req: Request, res: Response, next: NextFunction) => {
    const route = req.path.slice(1);
    if (req.method !== "GET" || route === "api" || route.startsWith("api/") || ROOT_ROUTES.includes(route)) return next();
    res.status(404).sendFile(/^en(\/|$)/.test(route) ? "en/404.html" : "404.html", { root: web });
  });
}
