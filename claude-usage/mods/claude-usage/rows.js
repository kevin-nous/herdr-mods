export function accounts(text) {
  try {
    const list = JSON.parse(text ?? "null");
    return Array.isArray(list) ? list.filter((a) => a && typeof a.label === "string" && typeof a.file === "string" && !a.file.includes("/")) : [];
  } catch { return []; }
}

export function row(name, text) {
  let data = null;
  try { data = JSON.parse(text ?? "null"); } catch { /* a half-read file: no figures */ }
  return {
    name,
    usage: data?.usage ?? null,
    at: data?.fetched_at ?? null,
    error: data?.error ?? null,
    errorAt: data?.error_at ?? null,
    retry: data?.backoff_until ?? null,
  };
}

// 125 s -> "2m", 3 h 10 m -> "3h", 2 d 4 h -> "2d".
export function short(secs) {
  if (secs < 3600) return `${Math.max(1, Math.round(secs / 60))}m`;
  if (secs < 86400) return `${Math.floor(secs / 3600)}h`;
  return `${Math.floor(secs / 86400)}d`;
}

// Levelled by the number shown, so 99.6 reads "100%" and is at the limit.
export function windowText(w, now) {
  const shown = w?.utilization == null ? null : Math.round(w.utilization);
  const left = w?.resets_at ? Date.parse(w.resets_at) / 1000 - now : null;
  return {
    pct: shown == null ? "—" : `${shown}%`,
    level: shown == null ? null : shown >= 100 ? "full" : shown >= 80 ? "near" : "low",
    reset: left > 0 ? `↻${short(left)}` : "",
  };
}

export const STALE_S = 15 * 60;

export function why(r, now, hhmm) {
  const stale = r.at != null && now - r.at > STALE_S;
  if (!r.error || !(stale || !r.usage)) return null;
  return r.error + (r.retry > now ? ` · retry ${hhmm(r.retry)}` : "");
}
