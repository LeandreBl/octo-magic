import "./env";
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { createHmac } from "node:crypto";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import type { AddressInfo } from "node:net";
import path from "node:path";
import { after, before, test } from "node:test";
import { brotliCompressSync } from "node:zlib";
import { Test } from "@nestjs/testing";
import type { NestExpressApplication } from "@nestjs/platform-express";
import { AppModule } from "../src/app.module";
import { setupApp } from "../src/app.setup";
import { FirebaseService } from "../src/auth/firebase.service";
import { iceServers } from "../src/lobby/ice";
import { PrismaService } from "../src/prisma/prisma.service";

// Tokens are "token-<uid>"; characters and spells live in Maps.
const firebase = {
  verifyToken: async (t: string) => {
    if (!t.startsWith("token-")) throw new Error("bad token");
    const uid = t.slice(6);
    return { uid, email: `${uid}@x.org`, email_verified: !uid.startsWith("unverified") };
  },
};
type Where = { where: { uid?: string; id?: string; uid_id?: { uid: string; id: string } } };
type Row = { id: string; uid: string; name: string; spell: string; profile: unknown; updatedAt: Date };
const characters: Row[] = [];
const spells = new Map<string, Uint8Array>();
const accounts = new Map<string, { email: string | null }>();
const samples: { metric: string; value: number }[] = [];
const key = ({ where }: Where) => `${where.uid_id!.uid}/${where.uid_id!.id}`;
const mine = ({ where }: Where) =>
  characters.filter((c) => c.uid === where.uid && (where.id === undefined || c.id === where.id));
const pick = ({ id, name, spell, updatedAt }: Row) => ({ id, name, spell, updatedAt });
const drop = (q: Where) => {
  const gone = mine(q);
  gone.forEach((c) => characters.splice(characters.indexOf(c), 1));
  return { count: gone.length };
};
const prisma = {
  character: {
    findMany: async (q: Where) => mine(q).map(pick),
    findFirst: async (q: Where) => mine(q)[0] ?? null,
    findUnique: async ({ where }: Where) => characters.find((c) => c.id === where.id) ?? null,
    count: async (q?: Where) => (q ? mine(q).length : characters.length),
    create: async ({ data }: { data: Omit<Row, "id" | "updatedAt"> }) => {
      const c = { ...data, id: `c${characters.length + 1}-${data.uid}`, updatedAt: new Date() };
      characters.push(c);
      return pick(c);
    },
    updateMany: async (q: Where & { data: Partial<Row> }) => {
      mine(q).forEach((c) => Object.assign(c, q.data));
      return { count: mine(q).length };
    },
    deleteMany: async (q: Where) => drop(q),
  },
  spell: {
    count: async () => spells.size,
    findUnique: async (q: Where) => (spells.has(key(q)) ? { bundle: spells.get(key(q)) } : null),
    upsert: async (q: Where & { create: { bundle: Uint8Array } }) => spells.set(key(q), q.create.bundle),
    deleteMany: async ({ where }: Where) => {
      const gone = [...spells.keys()].filter((k) => where.id === undefined ? k.startsWith(`${where.uid}/`) : k === `${where.uid}/${where.id}`);
      gone.forEach((k) => spells.delete(k));
      return { count: gone.length };
    },
  },
  metricSample: {
    createMany: async ({ data }: { data: { metric: string; value: number }[] }) => samples.push(...data),
  },
  // The metrics' history: every sample in one bucket.
  $queryRaw: async () => samples.map(({ metric, value }) => ({ metric, at: new Date(0), value })),
  account: {
    count: async () => accounts.size,
    upsert: async ({ where, update }: Where & { update: { email: string | null } }) => accounts.set(where.uid!, update),
    deleteMany: async ({ where }: Where) => ({ count: Number(accounts.delete(where.uid!)) }),
  },
  $transaction: (ops: Promise<unknown>[]) => Promise.all(ops),
};

async function start(adminDir?: string, adminHost?: string): Promise<[NestExpressApplication, string]> {
  const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
    .overrideProvider(FirebaseService)
    .useValue(firebase)
    .overrideProvider(PrismaService)
    .useValue(prisma)
    .compile();
  const app = moduleRef.createNestApplication<NestExpressApplication>({ bodyParser: false, logger: false });
  setupApp(app, undefined, adminDir, adminHost);
  await app.listen(0, "127.0.0.1");
  return [app, `http://127.0.0.1:${(app.getHttpServer().address() as AddressInfo).port}`];
}

let app: NestExpressApplication;
let base = "";

before(async () => {
  [app, base] = await start();
});
after(() => app.close());

const api = (p: string, uid: string | null, init: RequestInit = {}) =>
  fetch(base + p, { ...init, headers: uid ? { Authorization: `Bearer token-${uid}` } : init.headers });

const post = (uid: string, body: unknown) =>
  api("/api/characters", uid, { method: "POST", body: JSON.stringify(body) });

test("characters, their profiles and spells are kept per player", async () => {
  assert.equal((await api("/api/characters", null)).status, 401);
  const bad = await api("/api/characters", null, { headers: { Authorization: "Bearer nope" } });
  assert.equal(bad.status, 401);
  assert.deepEqual(await bad.json(), { error: "invalid token" });
  assert.deepEqual(await (await api("/api/characters", "ann")).json(), []);
  assert.deepEqual(accounts.get("ann")?.email, "ann@x.org");

  const made = await post("ann", { name: " Zed ", spell: "fireball", profile: { gold: 42 } });
  assert.equal(made.status, 201);
  const zed = await made.json();
  assert.equal(zed.name, "Zed");
  assert.equal(zed.spell, "fireball");
  const kim = await (await post("ann", { name: "Kim", spell: "frost" })).json();
  const list = await (await api("/api/characters", "ann")).json();
  assert.deepEqual(list.map((c: { name: string }) => c.name), ["Zed", "Kim"]);
  for (const body of [{ spell: "x" }, { name: "a".repeat(25), spell: "x" }, { name: "a", spell: "../x" },
    { name: "a", spell: "x", profile: [1] }, [1]]) {
    assert.equal((await post("ann", body)).status, 400, JSON.stringify(body));
  }

  const profile = (uid: string, id: string, init?: RequestInit) => api(`/api/characters/${id}/profile`, uid, init);
  assert.deepEqual(await (await profile("ann", zed.id)).json(), { gold: 42 });
  assert.deepEqual(await (await profile("ann", kim.id)).json(), {});
  assert.equal((await profile("ann", kim.id, { method: "PUT", body: '{"gold": 7}' })).status, 200);
  assert.deepEqual(await (await profile("ann", kim.id)).json(), { gold: 7 });
  assert.deepEqual(await (await profile("ann", zed.id)).json(), { gold: 42 });
  assert.equal((await profile("bob", zed.id)).status, 404);
  assert.equal((await profile("bob", zed.id, { method: "PUT", body: "{}" })).status, 404);
  assert.equal((await api(`/api/characters/${zed.id}`, "bob", { method: "DELETE" })).status, 404);
  assert.equal((await profile("ann", zed.id, { method: "PUT", body: "[1]" })).status, 400);
  assert.equal((await profile("ann", zed.id, { method: "PUT", body: "{" })).status, 400);
  const big = await profile("ann", zed.id, { method: "PUT", body: `{"x": "${"a".repeat(600_000)}"}` });
  assert.equal(big.status, 413);

  const rename = (uid: string, id: string, body: string) => api(`/api/characters/${id}`, uid, { method: "PATCH", body });
  assert.equal((await rename("ann", zed.id, '{"name": " Zoe "}')).status, 200);
  assert.equal((await rename("bob", zed.id, '{"name": "Bob"}')).status, 404);
  for (const body of ['{"name": ""}', `{"name": "${"a".repeat(25)}"}`, "[1]"]) {
    assert.equal((await rename("ann", zed.id, body)).status, 400, body);
  }
  const renamed = await (await api("/api/characters", "ann")).json();
  assert.deepEqual(renamed.map((c: { name: string }) => c.name), ["Zoe", "Kim"]);
  assert.deepEqual(await (await profile("ann", zed.id)).json(), { gold: 42 });

  assert.equal((await api(`/api/characters/${kim.id}`, "ann", { method: "DELETE" })).status, 200);
  assert.equal((await profile("ann", kim.id)).status, 404);
  for (let i = 1; i < 10; i++) assert.equal((await post("bob", { name: `b${i}`, spell: "x" })).status, 201);
  assert.equal((await post("bob", { name: "b10", spell: "x" })).status, 201);
  assert.equal((await post("bob", { name: "b11", spell: "x" })).status, 400);

  assert.equal((await api("/api/spells/s1", "ann", { method: "PUT", body: "nope" })).status, 400);
  assert.equal((await api("/api/spells/s1", "ann", { method: "PUT", body: "PK\x03\x04zip" })).status, 200);
  const got = await api("/api/spells/s1", "ann");
  assert.equal(got.headers.get("content-type"), "application/zip");
  assert.equal(await got.text(), "PK\x03\x04zip");
  assert.equal((await api("/api/spells/s1", "bob")).status, 404);
  assert.equal((await api("/api/spells/..%2Fx", "ann")).status, 400);

  assert.equal((await api("/api/account", null, { method: "DELETE" })).status, 401);
  assert.equal((await api("/api/account", "ann", { method: "DELETE" })).status, 200);
  assert.equal(accounts.has("ann"), false);
  assert.deepEqual(await (await api("/api/characters", "ann")).json(), []);
  assert.equal((await profile("ann", zed.id)).status, 404);
  assert.equal((await api("/api/spells/s1", "ann")).status, 404);
});

test("admin: only the verified ADMIN_EMAILS reach it", async () => {
  process.env.ADMIN_EMAILS = "x@y.z, Boss@x.org";
  const [admin, url] = await start();
  delete process.env.ADMIN_EMAILS;
  const get = (p: string, uid: string | null, init: RequestInit = {}) =>
    fetch(url + p, { ...init, headers: uid ? { Authorization: `Bearer token-${uid}` } : {} });
  try {
    assert.equal((await get("/api/admin/me", null)).status, 401);
    assert.equal((await get("/api/admin/me", "ann")).status, 403);
    assert.deepEqual(await (await get("/api/admin/me", "boss")).json(), { email: "boss@x.org" });
    // Same address, not verified: anyone could have signed up with it.
    process.env.ADMIN_EMAILS = "unverified-boss@x.org";
    const [other, otherUrl] = await start();
    delete process.env.ADMIN_EMAILS;
    const r = await fetch(`${otherUrl}/api/admin/me`, { headers: { Authorization: "Bearer token-unverified-boss" } });
    assert.equal(r.status, 403);
    await other.close();
    // Nobody when unset (the main app).
    assert.equal((await api("/api/admin/me", "boss")).status, 403);

    const zed = await (await post("cat", { name: "Zed", spell: "fireball", profile: { gold: 1 } })).json();
    const send = (method: string, p: string, body?: string) => get(p, "boss", { method, body });
    assert.equal((await send("PUT", `/api/admin/characters/${zed.id}/profile`, '{"gold": 999}')).status, 200);
    assert.deepEqual(await (await api(`/api/characters/${zed.id}/profile`, "cat")).json(), { gold: 999 });
    assert.equal((await send("PUT", `/api/admin/characters/${zed.id}/profile`, "[1]")).status, 400);
    assert.equal((await send("PATCH", `/api/admin/characters/${zed.id}`, '{"name": "Zoe"}')).status, 200);
    assert.equal((await (await api("/api/characters", "cat")).json())[0].name, "Zoe");
    assert.equal((await send("PATCH", "/api/admin/characters/nope", '{"name": "Zoe"}')).status, 404);
    assert.equal((await get(`/api/admin/characters/${zed.id}`, "ann", { method: "DELETE" })).status, 403);
    assert.equal((await send("DELETE", `/api/admin/characters/${zed.id}`)).status, 200);
    assert.deepEqual(await (await api("/api/characters", "cat")).json(), []);

    await api("/api/spells/s1", "cat", { method: "PUT", body: "PK\x03\x04zip" });
    const spell = await get("/api/admin/players/cat/spells/s1", "boss");
    assert.equal(spell.headers.get("content-type"), "application/zip");
    assert.equal(await spell.text(), "PK\x03\x04zip");
    assert.equal((await send("DELETE", "/api/admin/players/cat/spells/s1")).status, 200);
    assert.equal((await send("DELETE", "/api/admin/players/cat/spells/s1")).status, 404);
    assert.deepEqual(await (await get("/api/admin/lobby", "boss")).json(), []);

    const stats = await (await get("/api/admin/stats", "boss")).json();
    assert.equal(stats.characters, characters.length);
    assert.equal(stats.coopRooms, 0);
    // Sampled at start-up, for the charts.
    const history = await (await get("/api/admin/metrics?range=week", "boss")).json();
    assert.equal(history.coopPlayers[0].value, 0);
    assert.ok("accounts" in history);
    assert.equal((await get("/api/admin/metrics?range=century", "boss")).status, 400);
  } finally {
    await admin.close();
  }
});

test("the admin panel's page answers its routes", async () => {
  const dir = path.resolve(__dirname, "../dist-admin-test");
  mkdirSync(dir, { recursive: true });
  writeFileSync(path.join(dir, "index.html"), "<h1>admin</h1>");
  const [panel, url] = await start(dir, "127.0.0.1");
  try {
    for (const p of ["/admin", "/admin/", "/admin/players/x", "/", "/players/x"]) {
      const r = await fetch(url + p, { redirect: "follow" });
      assert.equal(r.status, 200, p);
      assert.equal(await r.text(), "<h1>admin</h1>");
    }
    // Its own host keeps the API and the site's assets.
    assert.deepEqual(await (await fetch(`${url}/health`)).json(), { ok: true });
    assert.equal((await fetch(`${url}/api/config`)).status, 200);
    assert.equal((await fetch(`${url}/assets/icon.png`)).headers.get("content-type"), "image/png");
  } finally {
    await panel.close();
    rmSync(dir, { recursive: true });
  }
});

test("website pages are public", async () => {
  for (const p of ["/", "/account", "/game", "/terms", "/privacy", "/en/", "/en/account", "/en/game", "/en/terms", "/en/privacy"]) {
    const r = await api(p, null);
    assert.equal(r.status, 200);
    assert.match(r.headers.get("content-type") ?? "", /text\/html/);
    assert.match(await r.text(), /<h1>/);
  }
});

test("unknown pages get the site's 404 page, unknown API routes JSON", async () => {
  for (const [p, lang] of [["/nope", "fr"], ["/en/nope", "en"]]) {
    const r = await api(p, null);
    assert.equal(r.status, 404);
    assert.match(await r.text(), new RegExp(`<html lang="${lang}">`));
  }
  const r = await api("/api/nope", null);
  assert.equal(r.status, 404);
  assert.match((await r.json()).error, /Cannot GET/);
});

test("the game's files come precompressed to who takes it", async () => {
  const dir = path.resolve(__dirname, "../../web/godot");
  const file = path.join(dir, "test.wasm");
  mkdirSync(dir, { recursive: true });
  writeFileSync(file, "wasm");
  writeFileSync(`${file}.br`, brotliCompressSync("wasm"));
  try {
    const r = await api("/godot/test.wasm", null, { headers: { "Accept-Encoding": "gzip, br" } });
    assert.equal(r.headers.get("content-encoding"), "br");
    assert.match(r.headers.get("content-type") ?? "", /application\/wasm/);
    assert.equal(await r.text(), "wasm");  // fetch decodes it
    const refused = await api("/godot/test.wasm", null, { headers: { "Accept-Encoding": "br;q=0, gzip" } });
    assert.equal(refused.headers.get("content-encoding"), null);
    const plain = await api("/godot/test.wasm", null, { headers: { "Accept-Encoding": "identity" } });
    assert.equal(plain.headers.get("content-encoding"), null);
    assert.equal(await plain.text(), "wasm");
  } finally {
    rmSync(file);
    rmSync(`${file}.br`);
  }
});

test("config and health are public", async () => {
  assert.deepEqual(await (await api("/api/config", null)).json(), { firebaseApiKey: "k", firebaseProjectId: "test" });
  assert.deepEqual(await (await api("/health", null)).json(), { ok: true });
});

test("no forge configured: 404 behind the login", async () => {
  assert.equal((await api("/api/forge", null, { method: "POST" })).status, 401);
  assert.equal((await api("/api/forge", "ann", { method: "POST", body: "{}" })).status, 404);
});

test("forge is limited to FORGE_EMAILS", async () => {
  process.env.FORGE_URL = "http://127.0.0.1:1";
  process.env.FORGE_EMAILS = "Ann@x.org";
  const [forge, url] = await start();
  delete process.env.FORGE_URL;
  delete process.env.FORGE_EMAILS;
  const get = (uid: string) => fetch(`${url}/api/forge/x`, { headers: { Authorization: `Bearer token-${uid}` } });
  assert.equal((await get("bob")).status, 403);
  assert.equal((await get("ann")).status, 502); // allowed, the forge is down
  await forge.close();
});

type Player = WebSocket & { next(): Promise<any>; json(m: unknown): void };

// A lobby client: messages are queued, next() waits for one.
async function player(hello?: unknown): Promise<Player> {
  const ws = new WebSocket(base.replace("http", "ws") + "/play") as Player;
  const queue: unknown[] = [];
  const waiting: ((m: unknown) => void)[] = [];
  const push = (m: unknown) => (waiting.length ? waiting.shift()!(m) : queue.push(m));
  ws.onmessage = (e) => push(JSON.parse(e.data));
  ws.onclose = () => push({ op: "closed" });
  await new Promise((r) => (ws.onopen = r));
  ws.next = () => (queue.length ? Promise.resolve(queue.shift()) : new Promise((r) => waiting.push(r)));
  ws.json = (m) => ws.send(JSON.stringify(m));
  if (hello) ws.json(hello);
  return ws;
}

test("lobby: rooms, signaling between host and players", async () => {
  const host = await player({ op: "host", token: "token-ann" });
  const hosted = await host.next();
  assert.equal(hosted.op, "hosted");
  assert.match(hosted.code, /^[A-Z2-9]{4}$/);
  assert.equal(hosted.ice[0].urls[0], "stun:stun.l.google.com:19302");

  const a = await player({ op: "join", code: hosted.code.toLowerCase(), token: "token-bob" });
  assert.equal((await a.next()).id, 2);
  assert.deepEqual(await host.next(), { op: "peer", id: 2 });
  const b = await player({ op: "join", code: hosted.code, token: "token-cy" });
  assert.equal((await b.next()).id, 3);
  assert.deepEqual(await host.next(), { op: "peer", id: 3 });

  host.json({ op: "signal", to: 2, data: { sdp: "offer" } });
  assert.deepEqual(await a.next(), { op: "signal", from: 1, data: { sdp: "offer" } });
  a.json({ op: "signal", to: 3, data: "sneaky" }); // players reach the host only
  a.json({ op: "signal", to: 1, data: { sdp: "answer" } });
  assert.deepEqual(await host.next(), { op: "signal", from: 2, data: { sdp: "answer" } });

  a.close();
  assert.deepEqual(await host.next(), { op: "left", id: 2 });
  host.close();
  assert.deepEqual(await b.next(), { op: "error", msg: "host left" });
  assert.equal((await b.next()).op, "closed");
});

test("lobby: bad token, unknown room, full room", async () => {
  const bad = await player({ op: "host", token: "nope" });
  assert.deepEqual(await bad.next(), { op: "error", msg: "invalid token" });
  const lost = await player({ op: "join", code: "ZZZZ", token: "token-x" });
  assert.deepEqual(await lost.next(), { op: "error", msg: "no such room" });
  const host = await player({ op: "host", token: "token-h" });
  const { code } = await host.next();
  for (let i = 0; i < 7; i++) {
    assert.equal((await (await player({ op: "join", code, token: "token-p" })).next()).op, "joined");
  }
  assert.deepEqual(await (await player({ op: "join", code, token: "token-p" })).next(), {
    op: "error",
    msg: "room full",
  });
  host.close();
});

test("TURN credentials are coturn's REST scheme", () => {
  const [, turn] = iceServers("ann", { url: "turn:t.example:3478", secret: "s" }, 1000);
  assert.equal(turn.username, `${1000 + 12 * 3600}:ann`);
  assert.equal(turn.credential, createHmac("sha1", "s").update(turn.username!).digest("base64"));
  assert.equal(iceServers("ann").length, 1);
});

// Two headless games over WebRTC through this lobby (tests/net_e2e.gd).
const godot = process.env.GODOT || "godot";
const hasGodot = spawnSync(godot, ["--version"]).status === 0;
const root = path.resolve(__dirname, "../..");
const game = (args: string[]) =>
  spawn(godot, ["--headless", "--path", root, "--script", "tests/net_e2e.gd", "--", ...args], {
    env: { ...process.env, OCTO_SERVER: base },
  });
const finished = (p: ReturnType<typeof game>) =>
  new Promise<string>((resolve) => {
    let out = "";
    p.stdout.on("data", (d) => (out += d));
    p.stderr.on("data", (d) => (out += d));
    p.on("close", () => resolve(out));
  });

test("solo is a host alone", { skip: !hasGodot, timeout: 60_000 }, async () => {
  const out = await finished(game(["solo"]));
  assert.match(out, /E2E OK/, out);
  assert.doesNotMatch(out, /ERROR/, out);
});

test("two headless games over WebRTC", { skip: !hasGodot, timeout: 90_000 }, async () => {
  const host = game(["host"]);
  const hostOut = finished(host);
  const code = await new Promise<string>((resolve, reject) => {
    host.stdout.on("data", (d) => {
      const m = /CODE (\w+)/.exec(String(d));
      if (m) resolve(m[1]);
    });
    host.on("close", () => reject(new Error("host got no room code")));
  });
  const joinOut = await finished(game(["join", code]));
  assert.match(joinOut, /E2E OK/, joinOut);
  assert.doesNotMatch(joinOut, /ERROR/, joinOut);
  const out = await hostOut;
  assert.match(out, /E2E OK/, out);
  assert.doesNotMatch(out, /ERROR/, out);
});
