import { ArrowLeft, Download, Pencil, Trash2 } from "lucide-react";
import { useState } from "react";
import { Link, useNavigate, useParams } from "react-router-dom";
import { api, type Character } from "../api";
import { fullDate, since, useLoad } from "../hooks";
import { toast, toastError } from "../toast";

const STATS: [string, string][] = [
  ["runs", "Runs"], ["kills", "Ennemis vaincus"], ["bosses", "Boss vaincus"], ["best_wave", "Meilleure vague"],
  ["best_level", "Meilleur niveau"], ["gold_total", "Or gagné"], ["scrolls", "Parchemins trouvés"],
];

export function PlayerPage() {
  const uid = useParams().uid!;
  const navigate = useNavigate();
  const { data, reload } = useLoad(() => api.player(uid), [uid]);
  if (!data) return <p className="muted">…</p>;
  const { account, characters, spells } = data;

  const erase = async () => {
    if (!confirm(`Effacer tous les personnages et sorts de ${account.email ?? uid} ? Son compte Firebase reste.`)) return;
    await api.deletePlayer(uid).then(() => {
      toast("Joueur effacé.");
      navigate("/players");
    }, toastError);
  };

  const download = async (id: string) => {
    const blob = await api.spell(uid, id).catch(toastError);
    if (!blob) return;
    const a = Object.assign(document.createElement("a"), { href: URL.createObjectURL(blob), download: `${id}.spell` });
    a.click();
    URL.revokeObjectURL(a.href);
  };

  const dropSpell = async (id: string) => {
    if (!confirm(`Supprimer le sort ${id} ?`)) return;
    await api.deleteSpell(uid, id).then(reload, toastError);
  };

  return (
    <>
      <Link to="/players" className="back"><ArrowLeft size={16} /> Joueurs</Link>
      <div className="head">
        <div>
          <h1 className="plain">{account.email ?? "E-mail inconnu"}</h1>
          <p className="muted">
            <span className="mono">{uid}</span> · vu <span title={fullDate(account.lastSeen)}>{since(account.lastSeen)}</span>
            {" "}· créé <span title={fullDate(account.createdAt)}>{since(account.createdAt)}</span>
          </p>
        </div>
        <button className="danger" onClick={() => void erase()}><Trash2 size={16} /> Tout effacer</button>
      </div>

      <h2>Personnages <small className="muted">{characters.length}</small></h2>
      {characters.length ? characters.map((c) => <CharacterCard key={c.id} character={c} onChange={reload} />) : <p className="muted">Aucun personnage.</p>}

      <h2>Sorts forgés <small className="muted">{spells.length}</small></h2>
      {spells.length ? (
        <table>
          <thead><tr><th>Sort</th><th>Modifié</th><th /></tr></thead>
          <tbody>
            {spells.map((s) => (
              <tr key={s.id}>
                <td className="mono">{s.id}</td>
                <td title={fullDate(s.updatedAt)}>{since(s.updatedAt)}</td>
                <td className="actions">
                  <button className="icon" title="Télécharger" onClick={() => void download(s.id)}><Download size={16} /></button>
                  <button className="icon" title="Supprimer" onClick={() => void dropSpell(s.id)}><Trash2 size={16} /></button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      ) : <p className="muted">Aucun sort.</p>}
    </>
  );
}

function CharacterCard({ character: c, onChange }: { character: Character; onChange: () => void }) {
  const [json, setJson] = useState(() => JSON.stringify(c.profile, null, 2));
  const stats = (c.profile.stats ?? {}) as Record<string, number>;
  const run = c.profile.run as Record<string, unknown> | undefined;

  const rename = async () => {
    const name = prompt("Nouveau nom", c.name)?.trim();
    if (name && name !== c.name) await api.renameCharacter(c.id, name).then(onChange, toastError);
  };

  const save = async () => {
    let profile: unknown;
    try {
      profile = JSON.parse(json);
    } catch (err) {
      return toastError(`JSON invalide : ${(err as Error).message}`);
    }
    await api.saveProfile(c.id, profile).then(() => {
      toast("Profil enregistré.");
      onChange();
    }, toastError);
  };

  const remove = async () => {
    if (confirm(`Supprimer le personnage ${c.name} et sa progression ?`)) await api.deleteCharacter(c.id).then(onChange, toastError);
  };

  return (
    <section className="panel character">
      <div className="head">
        <h3>
          {c.name} <small className="muted">sort {c.spell} · modifié {since(c.updatedAt)}</small>
        </h3>
        <div className="actions">
          <button className="icon" title="Renommer" onClick={() => void rename()}><Pencil size={16} /></button>
          <button className="icon" title="Supprimer" onClick={() => void remove()}><Trash2 size={16} /></button>
        </div>
      </div>
      <dl className="stats">
        <div><dt>Or</dt><dd>{String(c.profile.gold ?? 0)}</dd></div>
        <div><dt>Parchemins vierges</dt><dd>{String(c.profile.blank_scrolls ?? 0)}</dd></div>
        {STATS.map(([key, label]) => <div key={key}><dt>{label}</dt><dd>{stats[key] ?? 0}</dd></div>)}
        <div><dt>Run sauvegardée</dt><dd>{run && Object.keys(run).length ? "oui" : "non"}</dd></div>
      </dl>
      <details>
        <summary>Profil (JSON)</summary>
        <textarea spellCheck={false} value={json} onChange={(e) => setJson(e.target.value)} rows={18} />
        <button className="gold" onClick={() => void save()}>Enregistrer le profil</button>
      </details>
    </section>
  );
}
