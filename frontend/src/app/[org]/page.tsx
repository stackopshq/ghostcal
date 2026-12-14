import { notFound } from "next/navigation";
import TypesAReserver from "@/components/TypesAReserver";
import { ApiError, getBookingPage } from "@/lib/api";

// Public organization page: lists the organization's bookable event types. The link the apps
// share is the personal page, /u/{handle}, which lists one person's types only.
export default async function HostPage({ params }: { params: Promise<{ org: string }> }) {
  const { org } = await params;

  let page;
  try {
    page = await getBookingPage(org);
  } catch (e) {
    if (e instanceof ApiError && e.status === 404) notFound();
    throw e;
  }

  return (
    <TypesAReserver
      titre={page.organization_name}
      types={page.event_types.map((et) => ({ ...et, key: et.id, href: `/${org}/${et.slug}` }))}
    />
  );
}
