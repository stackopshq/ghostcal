import { describe, expect, it } from "vitest";
import { takeBootstrapToken } from "@/lib/bootstrap";

describe("bootstrap link", () => {
  it("takes the token and removes it from the address", () => {
    const { token, cleaned } = takeBootstrapToken(
      "https://cal.acme.example/register?bootstrap=abc123",
    );
    expect(token).toBe("abc123");
    expect(cleaned).toBe("/register");
    expect(cleaned).not.toContain("abc123");
  });

  it("keeps the other parameters and the fragment", () => {
    const { token, cleaned } = takeBootstrapToken(
      "https://cal.acme.example/register?next=%2Finvite%2F1&bootstrap=abc123#top",
    );
    expect(token).toBe("abc123");
    expect(cleaned).toBe("/register?next=%2Finvite%2F1#top");
  });

  it("no token, or a blank one, is no token", () => {
    expect(takeBootstrapToken("https://cal.acme.example/register").token).toBeNull();
    expect(takeBootstrapToken("https://cal.acme.example/register?bootstrap=").token).toBeNull();
    expect(
      takeBootstrapToken("https://cal.acme.example/register?bootstrap=%20%20").token,
    ).toBeNull();
  });

  it("decodes a token that needed escaping", () => {
    expect(takeBootstrapToken("https://x.example/register?bootstrap=a%2Bb%2Fc%3D").token).toBe(
      "a+b/c=",
    );
  });
});
