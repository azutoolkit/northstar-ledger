"use client";

import { useSearchParams } from "next/navigation";
import { useCallback, useRef, useState } from "react";

/** The item open in a drawer lives in the address: Back closes it and a link opens it. */
export function useOpenItem(name: string) {
  const inAddress = useSearchParams().get(name);
  // Going back in history takes a moment. Until the address catches up, this remembers that the item was closed.
  const [closed, setClosed] = useState<string | null>(null);
  if (inAddress === null && closed !== null) setClosed(null);
  const id = inAddress === closed ? null : inAddress;
  const openedHere = useRef(false);

  const open = useCallback(
    (next: string) => {
      setClosed(null);
      const url = `?${new URLSearchParams({ [name]: next }).toString()}`;
      // Moving from one open item to another replaces it, so Back still means "close".
      if (new URLSearchParams(window.location.search).has(name)) {
        window.history.replaceState(null, "", url);
        return;
      }
      openedHere.current = true;
      window.history.pushState(null, "", url);
    },
    [name],
  );

  const close = useCallback(() => {
    setClosed(inAddress);
    if (openedHere.current) {
      openedHere.current = false;
      window.history.back();
    } else {
      window.history.replaceState(null, "", window.location.pathname);
    }
  }, [inAddress]);

  return { id, open, close };
}
