import { cx } from "./cx";

const TONES = { plain: "border-line-strong text-muted", onAccent: "border-on-accent/35 text-on-accent" } as const;

interface KbdProps {
  readonly children: string;
  readonly tone?: keyof typeof TONES;
}

/** Hidden from screen readers and touch screens: neither can use it, and the control already has a name. */
export function Kbd({ children, tone = "plain" }: KbdProps) {
  return (
    <kbd
      aria-hidden
      className={cx(
        "hidden h-4.5 min-w-4.5 place-items-center rounded border px-1 font-sans text-[0.6875rem] leading-none pointer-fine:grid",
        TONES[tone],
      )}
    >
      {children}
    </kbd>
  );
}
