import { useSyncExternalStore } from "react";

const never = () => () => undefined;
const isApple = () => /Mac|iPhone|iPad/.test(navigator.userAgent);

/** What the command key is called on this keyboard. */
export function useCommandKey(): "⌘" | "Ctrl " {
  return useSyncExternalStore(never, isApple, () => true) ? "⌘" : "Ctrl ";
}
