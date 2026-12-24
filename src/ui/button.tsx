import type { ComponentProps, ReactNode } from "react";
import { cx } from "./cx";
import { Kbd } from "./kbd";

const VARIANTS = {
  primary: "bg-accent text-on-accent hover:bg-accent-hover",
  secondary: "border border-line-strong bg-surface hover:bg-selected",
  ghost: "text-muted hover:bg-selected hover:text-ink",
  danger: "border border-line-strong bg-surface text-stop hover:bg-stop-wash",
} as const;

interface ButtonProps extends ComponentProps<"button"> {
  readonly variant?: keyof typeof VARIANTS;
  readonly shortcut?: string | undefined;
  readonly children: ReactNode;
}

export function Button({ variant = "secondary", shortcut, className, children, ...rest }: ButtonProps) {
  return (
    <button
      type="button"
      className={cx(
        "inline-flex h-9 shrink-0 select-none items-center justify-center gap-2 whitespace-nowrap rounded-lg px-3 font-medium transition active:scale-[0.97] disabled:pointer-events-none disabled:opacity-45",
        VARIANTS[variant],
        className,
      )}
      {...rest}
    >
      {children}
      {shortcut && <Kbd tone={variant === "primary" ? "onAccent" : "plain"}>{shortcut}</Kbd>}
    </button>
  );
}

interface IconButtonProps extends ComponentProps<"button"> {
  readonly label: string;
  readonly children: ReactNode;
}

export function IconButton({ label, className, children, ...rest }: IconButtonProps) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      className={cx(
        "inline-grid size-9 shrink-0 place-items-center rounded-lg text-muted transition hover:bg-selected hover:text-ink active:scale-95",
        className,
      )}
      {...rest}
    >
      {children}
    </button>
  );
}
