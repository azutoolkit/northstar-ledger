"use client";

import { useCallback, useSyncExternalStore } from "react";
import { THEME_CHANGED, THEME_KEY } from "./theme-script";

export type Theme = "system" | "light" | "dark";

function subscribe(notify: () => void): () => void {
  window.addEventListener(THEME_CHANGED, notify);
  return () => window.removeEventListener(THEME_CHANGED, notify);
}

function read(): Theme {
  const saved = localStorage.getItem(THEME_KEY);
  return saved === "light" || saved === "dark" ? saved : "system";
}

export function useTheme(): readonly [Theme, (theme: Theme) => void] {
  const theme = useSyncExternalStore<Theme>(subscribe, read, () => "system");
  const setTheme = useCallback((next: Theme) => {
    localStorage.setItem(THEME_KEY, next);
    window.dispatchEvent(new Event(THEME_CHANGED));
  }, []);
  return [theme, setTheme];
}
