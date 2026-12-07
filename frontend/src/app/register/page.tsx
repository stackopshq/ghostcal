"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import AuthCard, { Champ, inputClass, lienDePied, primaryButtonClass } from "@/components/AuthCard";
import { ApiError } from "@/lib/api";
import { getRegistrationOpen, register } from "@/lib/auth";
import { claimHeldBootstrapToken, takeBootstrapToken } from "@/lib/bootstrap";
import { useT } from "@/lib/i18n";
import { MIN_PASSWORD_LENGTH } from "@/lib/passwords";
import {
  KeyIcon,
} from "@/components/icons";

export default function RegisterPage() {
  const t = useT();
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [done, setDone] = useState(false);
  const [recoveryPhrase, setRecoveryPhrase] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  // An invitee who already has an account arrives here with ?next= (the invitation page). Hand it
  // on to the sign-in link so the detour does not drop them on the dashboard. Read after mount:
  // the server has no URL to read, and a different href on first paint is a hydration mismatch.
  const [loginHref, setLoginHref] = useState("/login");
  // Closed instance: say so instead of offering a form the server will refuse.
  const [closed, setClosed] = useState(false);
  // First account of an instance set up for someone else: the link carries a one-time token.
  // The instance reports itself closed until that account exists, so with a token the form is
  // shown anyway, and the server decides.
  // The token comes from this page's address (`#bootstrap=`, or `?bootstrap=` from older links),
  // or from the home page, which read `/#bootstrap=` and kept it in memory (lib/bootstrap.ts).
  // The ref keeps it across a second run of this effect (React's strict mode in development),
  // once the address no longer carries it.
  const [bootstrapToken, setBootstrapToken] = useState<string | null>(null);
  const bootstrapRef = useRef<string | null>(null);
  useEffect(() => {
    const { token: fromAddress, cleaned } = takeBootstrapToken(window.location.href);
    const { pathname, search, hash } = window.location;
    if (cleaned !== pathname + search + hash) {
      window.history.replaceState(window.history.state, "", cleaned);
    }
    const token = fromAddress ?? claimHeldBootstrapToken() ?? bootstrapRef.current;
    if (token) {
      bootstrapRef.current = token;
      setBootstrapToken(token);
      return;
    }
    getRegistrationOpen().then((open) => setClosed(!open));
  }, []);
  useEffect(() => {
    const next = new URLSearchParams(window.location.search).get("next");
    // eslint-disable-next-line react-hooks/set-state-in-effect
    if (next) setLoginHref(`/login?next=${encodeURIComponent(next)}`);
  }, []);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setSubmitting(true);
    setError(null);
    try {
      const { recovery_phrase } = await register(email, name, password, bootstrapToken);
      setRecoveryPhrase(recovery_phrase);
      setDone(true);
    } catch (err) {
      if (err instanceof ApiError && err.code === "registration_closed") {
        if (bootstrapToken) {
          // With a setup link, "closed" means the first account already exists: the link has
          // served. Say that, rather than "ask an administrator" to the would-be administrator.
          setError(t("register.errBootstrapUsed"));
          return;
        }
        // Closed between loading the page and sending it.
        setClosed(true);
        return;
      }
      if (err instanceof ApiError && err.code === "bootstrap_required") {
        setError(t("register.errBootstrap"));
        return;
      }
      if (err instanceof ApiError && err.code === "bootstrap_email") {
        setError(t("register.errBootstrapEmail"));
        return;
      }
      setError(
        err instanceof ApiError && err.status === 409
          ? t("register.errTaken")
          : // 422 carries the password-policy reason (too short, or found in a breach corpus).
            // Showing it verbatim beats a generic failure the user cannot act on.
            err instanceof ApiError && err.status === 422
            ? err.detail || t("register.errGeneric")
            : t("register.errGeneric"),
      );
    } finally {
      setSubmitting(false);
    }
  }

  if (done) {
    return (
      <AuthCard
        title={t("register.checkInbox")}
        subtitle={t("register.checkInboxSub", { email })}
        footer={
          <Link href={loginHref} className={lienDePied}>
            {t("register.backToSignIn")}
          </Link>
        }
      >
        <div className="flex flex-col gap-4">
          <div className="rounded border border-accent/40 bg-surface-2/60 p-4">
            <p className="mb-2 flex items-center gap-1.5 text-sm font-medium text-accent">
              <KeyIcon /> {t("register.recoveryTitle")}
            </p>
            <p className="mb-3 text-xs text-muted">{t("register.recoverySub")}</p>
            <code className="block break-all rounded-lg bg-base/80 px-3 py-2 font-mono text-sm text-foreground">
              {recoveryPhrase}
            </code>
            <button
              type="button"
              onClick={() => void navigator.clipboard?.writeText(recoveryPhrase)}
              className={`mt-2 text-xs ${lienDePied}`}
            >
              {t("register.recoveryCopy")}
            </button>
          </div>
          <p className="text-sm text-muted">{t("register.expires")}</p>
        </div>
      </AuthCard>
    );
  }

  if (closed) {
    return (
      <AuthCard
        title={t("register.closedTitle")}
        subtitle={t("register.closedSub")}
        footer={
          <Link href={loginHref} className={lienDePied}>
            {t("register.backToSignIn")}
          </Link>
        }
      >
        {null}
      </AuthCard>
    );
  }

  return (
    <AuthCard
      title={t("register.title")}
      subtitle={bootstrapToken ? t("register.bootstrapSub") : undefined}
      footer={
        <>
          {t("register.haveAccount")}{" "}
          <Link href={loginHref} className={lienDePied}>
            {t("common.signIn")}
          </Link>
        </>
      }
    >
      <form className="flex flex-col gap-3" onSubmit={onSubmit}>
        <Champ label={t("register.yourName")}>
          <input
            required
            autoComplete="name"
            value={name}
            onChange={(e) => setName(e.target.value)}
            className={inputClass}
          />
        </Champ>
        <Champ label={t("common.email")}>
          <input
            required
            type="email"
            autoComplete="email"
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            className={inputClass}
          />
        </Champ>
        {/* L'exigence vient de `MIN_PASSWORD_LENGTH`, la seule source. La phrase
            annonçait « 8 caractères min. » pendant que `minLength` en imposait 12 :
            un mot de passe de 9 caractères satisfaisait l'étiquette et se faisait
            refuser par le navigateur, sans que rien n'explique l'écart. */}
        <Champ label={t("register.password")}>
          <input
            required
            type="password"
            minLength={MIN_PASSWORD_LENGTH}
            autoComplete="new-password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            className={inputClass}
          />
          <span className="text-xs text-muted">
            {t("register.passwordHint", { min: MIN_PASSWORD_LENGTH })}
          </span>
        </Champ>
        {error && <p className="text-sm text-red-400">{error}</p>}
        <button type="submit" disabled={submitting} className={primaryButtonClass}>
          {submitting ? t("register.submitting") : t("register.submit")}
        </button>
      </form>
    </AuthCard>
  );
}
