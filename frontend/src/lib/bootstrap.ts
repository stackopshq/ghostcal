// Jeton d'amorçage (GHOSTCAL_BOOTSTRAP_TOKEN) reçu dans le lien de mise en service :
// `/register?bootstrap=<jeton>`.
//
// Le jeton est retiré de l'adresse dès la lecture. Laissé dans la barre, il partirait dans
// l'historique du navigateur, dans un favori, dans une capture d'écran envoyée au support,
// ou dans l'en-tête `Referer` d'un lien suivi depuis la page. Il ne vit plus ensuite que
// dans la mémoire de la page : un rechargement le perd, et il faut recliquer le lien.

export const BOOTSTRAP_PARAM = "bootstrap";

/** Le jeton présent dans `href`, et la même adresse sans lui (les autres paramètres restent). */
export function takeBootstrapToken(href: string): { token: string | null; cleaned: string } {
  const url = new URL(href);
  const raw = url.searchParams.get(BOOTSTRAP_PARAM);
  url.searchParams.delete(BOOTSTRAP_PARAM);
  const token = raw?.trim() ? raw.trim() : null;
  return { token, cleaned: url.pathname + url.search + url.hash };
}
