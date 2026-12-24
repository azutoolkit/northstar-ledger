import type { ReactNode } from "react";

export function Group({ title, aside, children }: { readonly title: string; readonly aside?: ReactNode; readonly children: ReactNode }) {
  return (
    <section>
      <div className="mb-3 flex min-h-9 items-center justify-between gap-4 px-3">
        <h2 className="text-base font-medium">{title}</h2>
        {aside}
      </div>
      {children}
    </section>
  );
}
