import { useMemo, useState } from "react";
import { Line, LineChart, ResponsiveContainer, Tooltip, XAxis, YAxis } from "recharts";
import { api, type Range } from "../api";
import { useLoad } from "../hooks";

const METRICS: [string, string][] = [
  ["accounts", "Comptes"], ["activeDay", "Actifs 24 h"], ["activeWeek", "Actifs 7 j"], ["activeMonth", "Actifs 30 j"],
  ["characters", "Personnages"], ["spells", "Sorts forgés"], ["coopRooms", "Salons coop"], ["coopPlayers", "Joueurs en coop"],
];

const RANGES: [Range, string][] = [["day", "24 h"], ["week", "7 jours"], ["month", "30 jours"], ["year", "1 an"]];

export function DashboardPage() {
  const [range, setRange] = useState<Range>("day");
  const [delta, setDelta] = useState(false);
  const { data: stats } = useLoad(api.stats, [], 10_000);
  const { data: history } = useLoad(() => api.history(range), [range], 60_000);
  const { data: rooms } = useLoad(api.lobby, [], 5_000);
  return (
    <>
      <div className="head">
        <h1>Tableau de bord</h1>
        <div className="toggles">
          {RANGES.map(([id, label]) => (
            <button key={id} className={range === id ? "on" : ""} onClick={() => setRange(id)}>{label}</button>
          ))}
          <button className={delta ? "on" : ""} title="Écart entre deux points" onClick={() => setDelta(!delta)}>Δ Écart</button>
        </div>
      </div>
      <div className="charts">
        {METRICS.map(([id, label]) => (
          <div key={id} className="panel chart">
            <div className="chart-head">
              <span>{label}</span>
              <strong>{stats?.[id]?.toLocaleString("fr") ?? "…"}</strong>
            </div>
            <Chart points={history?.[id]} range={range} delta={delta} label={label} />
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

function Chart({ points, range, delta, label }: { points?: { at: string; value: number }[]; range: Range; delta: boolean; label: string }) {
  const data = useMemo(() => {
    const all = (points ?? []).map((p) => ({ time: Date.parse(p.at), value: p.value }));
    // The first point has no predecessor: no difference to show.
    return delta ? all.slice(1).map((p, i) => ({ time: p.time, value: p.value - all[i].value })) : all;
  }, [points, delta]);
  if (!data.length) return <div className="chart-empty muted">{points ? "Pas encore de mesures." : "…"}</div>;
  const tick = (t: number) => {
    const d = new Date(t);
    return range === "day" ? d.toLocaleTimeString("fr", { hour: "2-digit", minute: "2-digit" }) : d.toLocaleDateString("fr", { day: "2-digit", month: "short" });
  };
  const value = (v: number) => (Math.round(v * 10) / 10).toLocaleString("fr");
  return (
    <div className="chart-body">
      <ResponsiveContainer width="100%" height="100%">
        <LineChart data={data} margin={{ top: 8, right: 8, bottom: 0, left: 0 }}>
          <XAxis dataKey="time" type="number" scale="time" domain={["dataMin", "dataMax"]} tickFormatter={tick} tick={{ fontSize: 11 }} stroke="#8f86ad" minTickGap={40} />
          <YAxis width={44} tick={{ fontSize: 11 }} stroke="#8f86ad" tickFormatter={value} allowDecimals={false} />
          <Tooltip
            contentStyle={{ background: "#1c1536", border: "2px solid #0b0c10", borderRadius: 10, color: "#fff1e0" }}
            itemStyle={{ color: "#ffc94a" }}
            labelFormatter={(t) => new Date(Number(t)).toLocaleString("fr", { day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit" })}
            formatter={(v) => [value(Number(v)), delta ? `${label} (écart)` : label]}
          />
          <Line dataKey="value" stroke="#ffc94a" strokeWidth={2} dot={data.length <= 40} isAnimationActive={false} />
        </LineChart>
      </ResponsiveContainer>
    </div>
  );
}
