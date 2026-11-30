import { useCallback, useEffect, useRef, useState } from "react";
import { toastError } from "./toast";

/** Loads `fetcher` on mount and when `deps` change, then every `every` ms if given. */
export function useLoad<T>(fetcher: () => Promise<T>, deps: unknown[] = [], every?: number) {
  const [data, setData] = useState<T | null>(null);
  const fetcherRef = useRef(fetcher);
  fetcherRef.current = fetcher;
  const reload = useCallback(() => fetcherRef.current().then(setData, toastError), []);
  useEffect(() => {
    void reload();
    if (!every) return;
    const timer = setInterval(() => void reload(), every);
    return () => clearInterval(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [reload, every, ...deps]);
  return { data, reload };
}

/** `value`, once it stopped changing for `ms` (search as you type). */
export function useDebounced<T>(value: T, ms = 300) {
  const [settled, setSettled] = useState(value);
  useEffect(() => {
    const timer = setTimeout(() => setSettled(value), ms);
    return () => clearTimeout(timer);
  }, [value, ms]);
  return settled;
}

const ago = new Intl.RelativeTimeFormat("fr", { numeric: "auto" });
const STEPS: [number, Intl.RelativeTimeFormatUnit][] = [[60, "second"], [60, "minute"], [24, "hour"], [30, "day"], [12, "month"], [Infinity, "year"]];

/** "il y a 3 heures", the full date in a tooltip. */
export function since(date: string | null): string {
  if (!date) return "—";
  let n = (new Date(date).getTime() - Date.now()) / 1000;
  for (const [size, unit] of STEPS) {
    if (Math.abs(n) < size) return ago.format(Math.round(n), unit);
    n /= size;
  }
  return "";
}
export const fullDate = (date: string | null) => (date ? new Date(date).toLocaleString("fr") : "");
