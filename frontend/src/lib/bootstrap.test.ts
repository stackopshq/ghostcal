import { describe, expect, it } from "vitest";
import { claimHeldBootstrapToken, holdBootstrapToken, takeBootstrapToken } from "@/lib/bootstrap";

describe("bootstrap link", () => {
  it("takes the token from the fragment and removes it from the address", () => {
    const { token, cleaned } = takeBootstrapToken("https://cal.acme.example/#bootstrap=abc123");
    expect(token).toBe("abc123");
    expect(cleaned).toBe("/");
    expect(cleaned).not.toContain("abc123");
  });

  it("reads the fragment on /register too", () => {
    const { token, cleaned } = takeBootstrapToken(
      "https://cal.acme.example/register#bootstrap=abc123",
    );
    expect(token).toBe("abc123");
    expect(cleaned).toBe("/register");
  });

  it("still takes the token from the query, for links sent with v0.2.0", () => {
    const { token, cleaned } = takeBootstrapToken(
      "https://cal.acme.example/register?bootstrap=abc123",
    );
    expect(token).toBe("abc123");
    expect(cleaned).toBe("/register");
    expect(cleaned).not.toContain("abc123");
  });

  it("prefers the fragment and removes both when both are there", () => {
    const { token, cleaned } = takeBootstrapToken(
      "https://cal.acme.example/register?bootstrap=fromquery#bootstrap=fromfragment",
    );
    expect(token).toBe("fromfragment");
    expect(cleaned).toBe("/register");
  });

  it("keeps the other parameters and an ordinary fragment", () => {
    const { token, cleaned } = takeBootstrapToken(
      "https://cal.acme.example/register?next=%2Finvite%2F1&bootstrap=abc123#top",
    );
    expect(token).toBe("abc123");
    expect(cleaned).toBe("/register?next=%2Finvite%2F1#top");
  });

  it("keeps the other fragment parameters", () => {
    const { token, cleaned } = takeBootstrapToken(
      "https://cal.acme.example/?next=%2Fdashboard#lang=fr&bootstrap=abc123",
    );
    expect(token).toBe("abc123");
    expect(cleaned).toBe("/?next=%2Fdashboard#lang=fr");
  });

  it("leaves an address without a token as it is", () => {
    expect(takeBootstrapToken("https://cal.acme.example/register?next=%2Fx#top")).toEqual({
      token: null,
      cleaned: "/register?next=%2Fx#top",
    });
  });

  it("no token, or a blank one, is no token, and a blank one is still removed", () => {
    expect(takeBootstrapToken("https://cal.acme.example/register").token).toBeNull();
    expect(takeBootstrapToken("https://cal.acme.example/register?bootstrap=").token).toBeNull();
    expect(
      takeBootstrapToken("https://cal.acme.example/register?bootstrap=%20%20").token,
    ).toBeNull();
    expect(takeBootstrapToken("https://cal.acme.example/#bootstrap=")).toEqual({
      token: null,
      cleaned: "/",
    });
  });

  it("decodes a token that needed escaping, in the query or the fragment", () => {
    expect(takeBootstrapToken("https://x.example/register?bootstrap=a%2Bb%2Fc%3D").token).toBe(
      "a+b/c=",
    );
    expect(takeBootstrapToken("https://x.example/#bootstrap=a%2Bb%2Fc%3D").token).toBe("a+b/c=");
  });
});

describe("token handed from / to /register", () => {
  it("is handed over once, then forgotten", () => {
    expect(claimHeldBootstrapToken()).toBeNull();
    holdBootstrapToken("abc123");
    expect(claimHeldBootstrapToken()).toBe("abc123");
    expect(claimHeldBootstrapToken()).toBeNull();
  });
});
