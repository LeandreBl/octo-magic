import { auth } from "./firebase";

export class ApiError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

async function call(path: string, init: RequestInit = {}): Promise<Response> {
  const token = await auth.currentUser?.getIdToken();
  const response = await fetch(`/api/admin${path}`, {
    ...init,
    headers: { "Content-Type": "application/json", ...(token && { Authorization: `Bearer ${token}` }) },
  });
  if (!response.ok) {
    const body = await response.json().catch(() => null);
    throw new ApiError(response.status, body?.error ?? body?.message ?? `${response.status} ${response.statusText}`);
  }
  return response;
}

const request = async <T>(path: string, init?: RequestInit): Promise<T> => (await call(path, init)).json();

const send = (method: string, body?: unknown): RequestInit => ({
  method,
  body: body === undefined ? undefined : JSON.stringify(body),
});

/** Every metric now, by name (backend/src/admin/metrics.service.ts). */
export type Stats = Record<string, number>;

export type Range = "day" | "week" | "month" | "year";

/** Each metric over a range, averaged by bucket. */
export type History = Record<string, { at: string; value: number }[]>;

export type Account = { uid: string; email: string | null; createdAt: string | null; lastSeen: string | null };

export type PlayerRow = Account & { characters: number; spells: number };

export type Character = {
  id: string;
  uid: string;
  name: string;
  spell: string;
  profile: Record<string, unknown>;
  createdAt: string;
  updatedAt: string;
};

export type Player = { account: Account; characters: Character[]; spells: { id: string; updatedAt: string }[] };

export type Room = { code: string; players: number };

export const api = {
  me: () => request<{ email: string }>("/me"),
  stats: () => request<Stats>("/stats"),
  history: (range: Range) => request<History>(`/metrics?range=${range}`),
  lobby: () => request<Room[]>("/lobby"),
  players: (q: string, offset: number, limit: number) =>
    request<{ items: PlayerRow[]; total: number }>(`/players?${new URLSearchParams({ q, offset: String(offset), limit: String(limit) })}`),
  player: (uid: string) => request<Player>(`/players/${encodeURIComponent(uid)}`),
  deletePlayer: (uid: string) => call(`/players/${encodeURIComponent(uid)}`, send("DELETE")),
  renameCharacter: (id: string, name: string) => call(`/characters/${id}`, send("PATCH", { name })),
  saveProfile: (id: string, profile: unknown) => call(`/characters/${id}/profile`, send("PUT", profile)),
  deleteCharacter: (id: string) => call(`/characters/${id}`, send("DELETE")),
  spell: async (uid: string, id: string) => (await call(`/players/${encodeURIComponent(uid)}/spells/${id}`)).blob(),
  deleteSpell: (uid: string, id: string) => call(`/players/${encodeURIComponent(uid)}/spells/${id}`, send("DELETE")),
};
