import Link from "next/link";
import { cx } from "./cx";

interface TabsProps {
  readonly label: string;
  readonly current: string;
  readonly tabs: readonly { readonly href: string; readonly label: string }[];
}

/** The parts of a section. Each has an address, so they are links: Back, bookmarks and new windows work by themselves. */
export function Tabs({ label, current, tabs }: TabsProps) {
  // On a phone the row may be longer than the screen. The one on show is never out of sight.
  const show = (element: HTMLElement | null) => {
    const row = element?.closest("nav");
    if (element && row) row.scrollLeft = element.offsetLeft - (row.clientWidth - element.offsetWidth) / 2;
  };
  return (
    <nav aria-label={label} className="relative mb-9 flex gap-5 overflow-x-auto border-b px-3 [scrollbar-width:none]">
      {tabs.map((tab) => {
        const isHere = tab.href === current;
        return (
          <Link
            key={tab.href}
            ref={isHere ? show : undefined}
            href={tab.href}
            aria-current={isHere ? "page" : undefined}
            className={cx("flex h-10 shrink-0 items-center border-b-2 whitespace-nowrap transition -outline-offset-2 hover:text-ink", isHere ? "border-ink font-medium text-ink" : "border-transparent text-muted")}
          >
            {tab.label}
          </Link>
        );
      })}
    </nav>
  );
}
