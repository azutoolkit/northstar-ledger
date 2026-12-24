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

/** The first of the names that the address has, as "name=id". */
function inAddressBar(names: string): string | null {
  const address = new URLSearchParams(window.location.search);
  const name = names.split(" ").find((one) => address.get(one) !== null);
  return name === undefined ? null : `${name}=${address.get(name) ?? ""}`;
}

/**
 * The item open in a drawer lives in the address: Back closes it and a link opens it. The address bar is read
 * directly, because the router reports a change a moment late and a quick second key press would act on the old item.
 * A screen may have several kinds of items, each with a name of its own. One item is open at a time.
 */
export function useOpenItem<Name extends string>(name: Name, ...others: readonly Name[]) {
  const names = [name, ...others].join(" ");
  // Following a link is the router's to announce; this renders again when it does.
  useSearchParams();
  const current = useSyncExternalStore(subscribe, () => inAddressBar(names), () => null);
  // Going back is not instant either. Until it is done, this remembers that the item was closed.
  const [closed, setClosed] = useState<string | null>(null);
  if (current === null && closed !== null) setClosed(null);
  const [openName, id = null] = current === null || current === closed ? [] : [current.slice(0, current.indexOf("=")), current.slice(current.indexOf("=") + 1)];
  const openedHere = useRef(false);

  const open = useCallback(
    (next: string, as: Name = name) => {
      setClosed(null);
      const url = `?${new URLSearchParams({ [as]: next }).toString()}`;
      // Moving from one open item to another replaces it, so Back still means "close".
      if (inAddressBar(names) === null) {
        openedHere.current = true;
        window.history.pushState(null, "", url);
      } else {
        window.history.replaceState(null, "", url);
      }
      window.dispatchEvent(new Event(MOVED));
    },
    [name, names],
  );

  const close = useCallback(() => {
    setClosed(inAddressBar(names));
    if (openedHere.current) {
      openedHere.current = false;
      window.history.back();
    } else {
      window.history.replaceState(null, "", window.location.pathname);
      window.dispatchEvent(new Event(MOVED));
    }
  }, [names]);

  return { name: [name, ...others].find((one) => one === openName), id, open, close };
}
