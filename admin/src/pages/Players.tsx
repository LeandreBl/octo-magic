import { Search } from "lucide-react";
import { useEffect, useState } from "react";
import { useNavigate } from "react-router-dom";
import { api, type PlayerRow } from "../api";
import { fullDate, since, useDebounced } from "../hooks";
import { toastError } from "../toast";

const PAGE = 50;

export function PlayersPage() {
  const navigate = useNavigate();
  const [q, setQ] = useState("");
  const query = useDebounced(q.trim());
  const [rows, setRows] = useState<PlayerRow[] | null>(null);
  const [total, setTotal] = useState(0);

  // A new search starts over; an answer to an older one is dropped.
  useEffect(() => {
    let current = true;
    setRows(null);
    api.players(query, 0, PAGE).then((page) => {
      if (!current) return;
      setRows(page.items);
      setTotal(page.total);
    }, toastError);
    return () => void (current = false);
  }, [query]);

  const more = () =>
    api.players(query, rows!.length, PAGE).then((page) => setRows((all) => [...(all ?? []), ...page.items]), toastError);

  return (
    <>
      <h1>Joueurs <small className="muted">{total}</small></h1>
      <label className="search">
        <Search size={18} />
        <input autoFocus placeholder="E-mail, uid ou nom de personnage" value={q} onChange={(e) => setQ(e.target.value)} />
      </label>
      <table className="rows">
        <thead>
          <tr><th>Compte</th><th>Personnages</th><th>Sorts</th><th>Vu</th><th>Créé</th></tr>
        </thead>
        <tbody>
          {rows?.map((p) => (
            <tr key={p.uid} onClick={() => navigate(`/players/${encodeURIComponent(p.uid)}`)}>
              <td>{p.email ?? <span className="muted mono">{p.uid}</span>}</td>
              <td>{p.characters}</td>
              <td>{p.spells}</td>
              <td title={fullDate(p.lastSeen)}>{since(p.lastSeen)}</td>
              <td title={fullDate(p.createdAt)}>{since(p.createdAt)}</td>
            </tr>
          ))}
        </tbody>
      </table>
      {!rows && <p className="muted">…</p>}
      {rows && !rows.length && <p className="muted">Aucun joueur.</p>}
      {rows && rows.length < total && <button onClick={() => void more()}>Plus ({total - rows.length})</button>}
    </>
  );
}
