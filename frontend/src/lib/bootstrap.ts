// Jeton d'amorçage (GHOSTCAL_BOOTSTRAP_TOKEN) reçu dans le lien de mise en service :
// `https://<instance>/#bootstrap=<jeton>`.
//
// Le jeton voyage dans le FRAGMENT (`#`), pas dans la requête (`?`). Un navigateur n'envoie
// jamais le fragment au serveur : il n'apparaît ni dans le journal d'accès du serveur web (Caddy),
// ni dans celui d'un proxy, ni dans un en-tête `Referer`. C'est la forme de GhostPass.
// `?bootstrap=<jeton>` reste accepté, pour les liens déjà envoyés avec la v0.2.0, mais c'est la
// forme à éviter. Les deux sont lus sur `/register` comme sur `/`.
//
// Dans les deux cas, le jeton est retiré de l'adresse dès la lecture. Laissé dans la barre, il
// partirait dans l'historique du navigateur, dans un favori, ou dans une capture d'écran envoyée
// au support. Il ne vit plus ensuite que dans la mémoire de la page : un rechargement le perd, et
// il faut recliquer le lien.

export const BOOTSTRAP_PARAM = "bootstrap";

/**
 * Le jeton présent dans `href` (fragment d'abord, puis requête), et la même adresse sans lui.
 * Seule la partie qui porte le jeton est réécrite : les autres paramètres restent, et un `#section`
 * ordinaire n'est pas repassé par URLSearchParams, qui le rendrait en `#section=`.
 */
export function takeBootstrapToken(href: string): { token: string | null; cleaned: string } {
  const url = new URL(href);
  const fragment = new URLSearchParams(url.hash.replace(/^#/, ""));
  const query = new URLSearchParams(url.search);
  const raw = fragment.get(BOOTSTRAP_PARAM)?.trim() || query.get(BOOTSTRAP_PARAM)?.trim();
  const token = raw ? raw : null;

  const without = (params: URLSearchParams, original: string, sign: string) => {
    if (!params.has(BOOTSTRAP_PARAM)) return original;
    params.delete(BOOTSTRAP_PARAM);
    const rest = params.toString();
    return rest ? `${sign}${rest}` : "";
  };
  return {
    token,
    cleaned: url.pathname + without(query, url.search, "?") + without(fragment, url.hash, "#"),
  };
}

// Le lien `/#bootstrap=<jeton>` arrive sur l'accueil, qui doit mener à `/register` sans remettre
// le jeton dans une adresse. Il passe donc par cette variable de module : elle survit à la
// navigation côté client entre les deux pages, et à rien d'autre (ni rechargement, ni onglet).
let heldToken: string | null = null;

/** Garde le jeton en mémoire pour la page d'inscription. */
export function holdBootstrapToken(token: string): void {
  heldToken = token;
}

/** Le jeton gardé par l'accueil, une seule fois : le lire l'efface. */
export function claimHeldBootstrapToken(): string | null {
  const token = heldToken;
  heldToken = null;
  return token;
}
