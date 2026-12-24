import { ArrowRight, Circle, OctagonAlert } from "lucide-react";
import Link from "next/link";
import { cx } from "@/ui/cx";

interface WorkRowProps {
  readonly title: string;
  /** Who or what it is about. The line names two and counts the rest. */
  readonly names: readonly string[];
  readonly href: string;
  /** Something is wrong, and not only unfinished. */
  readonly isStop?: boolean;
}

/** Something a person should finish, and the way to it. */
export function WorkRow({ title, names, href, isStop = false }: WorkRowProps) {
  const named = names.slice(0, 2).join(", ");
  const Icon = isStop ? OctagonAlert : Circle;
  return (
    <li className="border-b last:border-b-0">
      <Link href={href} className="flex items-start gap-3 rounded-lg px-3 py-3 -outline-offset-2 transition hover:bg-hover active:bg-selected">
        <Icon aria-hidden className={cx("mt-0.5 size-4 shrink-0", isStop ? "text-stop" : "text-muted")} />
        <span className="min-w-0 flex-1">
          <span className="block font-medium">{title}</span>
          {named && <span className="mt-0.5 block truncate text-muted">{names.length > 2 ? `${named} and ${names.length - 2} more` : named}</span>}
        </span>
        <ArrowRight aria-hidden className="mt-0.5 size-4 shrink-0 text-muted" />
      </Link>
    </li>
  );
}
