import { api } from "../api";
import { useLoad } from "../hooks";

export function DashboardPage() {
  const { data: stats } = useLoad(api.stats, [], 10_000);
  const { data: rooms } = useLoad(api.lobby, [], 5_000);
  const tiles: [string, number | undefined][] = [
    ["Comptes", stats?.accounts],
    ["Actifs 24 h", stats?.active.day],
    ["Actifs 7 j", stats?.active.week],
    ["Actifs 30 j", stats?.active.month],
    ["Personnages", stats?.characters],
    ["Sorts forgés", stats?.spells],
    ["Salons coop", stats?.lobby.rooms],
    ["Joueurs en coop", stats?.lobby.players],
  ];
  return (
    <>
      <h1>Tableau de bord</h1>
      <div className="tiles">
        {tiles.map(([label, value]) => (
          <div key={label} className="panel tile">
            <strong>{value ?? "…"}</strong>
            <span>{label}</span>
          </div>
        ))}
      </div>
      <h2>Salons coop ouverts</h2>
      {rooms?.length ? (
        <table>
          <thead><tr><th>Code</th><th>Joueurs</th></tr></thead>
          <tbody>{rooms.map((r) => <tr key={r.code}><td className="mono">{r.code}</td><td>{r.players}</td></tr>)}</tbody>
        </table>
      ) : (
        <p className="muted">{rooms ? "Aucun salon ouvert." : "…"}</p>
      )}
    </>
  );
}
