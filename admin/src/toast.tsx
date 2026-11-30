import { useEffect, useState } from "react";

type Toast = { id: number; text: string; error: boolean };
let listener: ((t: Toast) => void) | null = null;
let next = 0;

/** A message at the bottom of the screen for 4 s; errors in red. */
export function toast(text: unknown, error = false) {
  listener?.({ id: next++, text: text instanceof Error ? text.message : String(text), error });
}
export const toastError = (err: unknown) => toast(err, true);

export function Toasts() {
  const [shown, setShown] = useState<Toast[]>([]);
  useEffect(() => {
    listener = (t) => {
      setShown((all) => [...all, t]);
      setTimeout(() => setShown((all) => all.filter((o) => o.id !== t.id)), 4000);
    };
    return () => void (listener = null);
  }, []);
  return (
    <div className="toasts" role="status">
      {shown.map((t) => (
        <div key={t.id} className={t.error ? "toast error" : "toast"}>{t.text}</div>
      ))}
    </div>
  );
}
