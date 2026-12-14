import { notFound } from "next/navigation";
import TypesAReserver from "@/components/TypesAReserver";
import { ApiError, getPersonalPage } from "@/lib/api";

// One person's booking page, /u/{handle}: their own open types, in all their organizations.
// Each card books at the type's usual address, /{organization}/{type}.
export default async function PersonalPage({
  params,
}: {
  params: Promise<{ handle: string }>;
}) {
  const { handle } = await params;

  let page;
  try {
    page = await getPersonalPage(handle);
  } catch (e) {
    if (e instanceof ApiError && e.status === 404) notFound();
    throw e;
  }

  return (
    <TypesAReserver
      titre={page.name}
      types={page.event_types.map((et) => ({
        ...et,
        key: `${et.organization_slug}/${et.slug}`,
        href: `/${et.organization_slug}/${et.slug}`,
      }))}
    />
  );
}
