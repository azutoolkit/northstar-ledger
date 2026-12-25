import { BookOpen, BookUser, CalendarCheck, ChartNoAxesColumn, FileText, Gauge, Inbox, Landmark, ListTree, Receipt, Settings, Store, type LucideIcon } from "lucide-react";

export interface Place {
  readonly href: string;
  readonly label: string;
  readonly shortcut: string;
  readonly icon: LucideIcon;
  /** On a phone the bar has no room for it, so it is in the account menu. */
  readonly isInMenu?: true;
  /** What it is called there, where its name alone would be misread. */
  readonly inMenu?: string;
}

/** What belongs together stands together. The keys stay what they are when a place moves: people know them by heart. */
export const PLACE_GROUPS: readonly (readonly Place[])[] = [
  [
    { href: "/overview", label: "Overview", shortcut: "0", icon: Gauge },
    { href: "/", label: "Queue", shortcut: "1", icon: Inbox },
  ],
  [
    { href: "/bills", label: "Bills", shortcut: "3", icon: Receipt },
    { href: "/vendors", label: "Vendors", shortcut: "V", icon: Store, isInMenu: true },
    { href: "/invoices", label: "Invoices", shortcut: "4", icon: FileText },
    { href: "/customers", label: "Customers", shortcut: "U", icon: BookUser, isInMenu: true },
    { href: "/bank", label: "Bank", shortcut: "5", icon: Landmark },
  ],
  [
    { href: "/ledger", label: "Ledger", shortcut: "2", icon: BookOpen },
    { href: "/accounts", label: "Accounts", shortcut: "9", icon: ListTree, isInMenu: true },
    { href: "/close", label: "Close", shortcut: "6", icon: CalendarCheck, isInMenu: true, inMenu: "Close a month" },
    { href: "/reports", label: "Reports", shortcut: "7", icon: ChartNoAxesColumn, isInMenu: true },
  ],
  [{ href: "/settings", label: "Settings", shortcut: "8", icon: Settings, isInMenu: true }],
];

export const PLACES: readonly Place[] = PLACE_GROUPS.flat();

/** In the order of their keys, which the bar has always had. */
export const PLACES_IN_BAR: readonly Place[] = PLACES.filter(({ isInMenu }) => !isInMenu).toSorted((a, b) => a.shortcut.localeCompare(b.shortcut));

export const PLACES_IN_MENU: readonly Place[] = PLACES.filter(({ isInMenu }) => isInMenu);

/** Whether a page is this place or below it. */
export const isAt = (pathname: string, href: string): boolean => pathname === href || (href !== "/" && pathname.startsWith(`${href}/`));
