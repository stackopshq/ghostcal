"use client";

import Link from "next/link";
import { useT } from "@/lib/i18n";

// The cards of a public booking page: /{org} (an organization) and /u/{handle} (one person).
// A client component so the sentence and the location labels follow the EN/FR choice.

export type TypeAReserver = {
  key: string;
  href: string;
  title: string;
  description: string | null;
  duration_min: number;
  location_type: string;
};

const LIEUX_NOMMES: Record<string, string> = {
  google_meet: "Google Meet",
  ms_teams: "Microsoft Teams",
  zoom: "Zoom",
  kmeet: "kMeet (Infomaniak)",
};

export default function TypesAReserver({
  titre,
  types,
}: {
  titre: string;
  types: TypeAReserver[];
}) {
  const t = useT();
  const lieu = (type: string) =>
    LIEUX_NOMMES[type] ??
    (["in_person", "phone", "custom"].includes(type) ? t(`location.${type}`) : type);

  return (
    <main className="mx-auto flex w-full max-w-3xl flex-1 flex-col gap-8 p-6 sm:p-12">
      <div className="flex items-center gap-3">
        <span className="text-2xl text-accent">●</span>
        <h1 className="text-2xl font-semibold tracking-tight text-foreground">{titre}</h1>
      </div>
      <p className="-mt-4 text-muted">{t("bookingPage.pick")}</p>

      {types.length === 0 ? (
        <p className="text-sm text-muted">{t("bookingPage.none")}</p>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2">
          {types.map((et) => (
            <Link
              key={et.key}
              href={et.href}
              className="glass flex flex-col gap-2 rounded-lg border-l-[3px] border-l-accent p-5 transition hover:border-accent hover:shadow-[0_0_24px_color-mix(in_srgb,var(--color-accent)_18%,transparent)]"
            >
              <p className="font-medium text-foreground">{et.title}</p>
              <p className="text-sm text-muted">
                {et.duration_min} min · {lieu(et.location_type)}
              </p>
              {et.description && (
                <p className="line-clamp-2 text-sm text-muted/80">{et.description}</p>
              )}
            </Link>
          ))}
        </div>
      )}
    </main>
  );
}
