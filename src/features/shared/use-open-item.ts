"use client";

import { useSearchParams } from "next/navigation";
import { useCallback, useRef, useState, useSyncExternalStore } from "react";

/** Not a browser event: the browser says nothing when a page changes its own address. */
const MOVED = "northstar:address-moved";

function subscribe(notify: () => void): () => void {
  window.addEventListener("popstate", notify);
  window.addEventListener(MOVED, notify);
  return () => {
    window.removeEventListener("popstate", notify);
    window.removeEventListener(MOVED, notify);
  };
}

const inAddressBar = (name: string): string | null => new URLSearchParams(window.location.search).get(name);

/**
 * The item open in a drawer lives in the address: Back closes it and a link opens it. The address bar is read
 * directly, because the router reports a change a moment late and a quick second key press would act on the old item.
 */
export function useOpenItem(name: string) {
  // Following a link is the router's to announce; this renders again when it does.
  useSearchParams();
  const current = useSyncExternalStore(subscribe, () => inAddressBar(name), () => null);
  // Going back is not instant either. Until it is done, this remembers that the item was closed.
  const [closed, setClosed] = useState<string | null>(null);
  if (current === null && closed !== null) setClosed(null);
  const id = current === closed ? null : current;
  const openedHere = useRef(false);

  const open = useCallback(
    (next: string) => {
      setClosed(null);
      const url = `?${new URLSearchParams({ [name]: next }).toString()}`;
      // Moving from one open item to another replaces it, so Back still means "close".
      if (inAddressBar(name) === null) {
        openedHere.current = true;
        window.history.pushState(null, "", url);
      } else {
        window.history.replaceState(null, "", url);
      }
      window.dispatchEvent(new Event(MOVED));
    },
    [name],
  );

  const close = useCallback(() => {
    setClosed(inAddressBar(name));
    if (openedHere.current) {
      openedHere.current = false;
      window.history.back();
    } else {
      window.history.replaceState(null, "", window.location.pathname);
      window.dispatchEvent(new Event(MOVED));
    }
  }, [name]);

  return { id, open, close };
}
