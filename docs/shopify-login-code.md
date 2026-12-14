# Shopify's sign-in code (`shopify-code`)

Since 2026-12-13 Shopify asks for a second step at sign-in: a 6-digit code that changes
every 30 seconds. Normally a phone app shows that code. Here the computer does:
`shopify-code` prints it. No phone and no password manager. Written 2026-12-14.

> **This repository is public.** The command is in it. The key the code is calculated
> from is not, and must never be committed.

## Use

```sh
shopify-code
```

It prints the code and how long it lasts, like `663304   (valid 27 more seconds)`. Type
the code into Shopify. When the time is nearly up, run it again for the next one. It
needs no network.

## The two parts

| Part | Where | How it gets there |
|---|---|---|
| The command | `~/.local/bin/shopify-code` | Home Manager, from `home/scripts/shopify-code`: every host, at `nrs` |
| The key | `~/.config/shopify-2fa/secret`, readable by the user only | by hand, once per computer |

The code is the standard time-based one (RFC 6238: HMAC-SHA1, 30 seconds, 6 digits),
the same an authenticator app shows from the same key. Python's standard library, nothing
else.

Computers that hold the key: `proasync-laptop` (2026-12-13) and `work-desktop`
(2026-12-14). The command alone, without the key, answers "No key saved yet".

## A computer that has no key yet

From a computer that has it (`HOST` is the new one, reachable by SSH on the tailnet):

```sh
ssh HOST 'install -d -m 700 ~/.config/shopify-2fa && umask 077 && cat > ~/.config/shopify-2fa/secret' \
  < ~/.config/shopify-2fa/secret
```

Then run `shopify-code` on both at the same moment: they print the same code. If the
command is missing on the new computer, run `nrs` there first.

Not with `scp`: every new shell prints the fastfetch banner, also the one `scp` talks
to, and `scp` stops with "Received message too long" (seen 2026-12-14).

## A new key

A new key is needed when the second step is set up again in the Shopify account's
security settings: after a reset, or because someone else may have seen the key. Shopify
then shows a QR code and, under "Can't scan the QR Code?", the key as text.

```sh
shopify-code setup
```

asks for that key (what is typed stays hidden), saves it and prints the first code, which
Shopify asks for to finish. Then copy the new key to the other computers as above: the
old key works nowhere any more.

## When it does not work

- **Shopify refuses the code.** The code is calculated from the clock: `timedatectl`
  must say "System clock synchronized: yes". `shopify-code selftest` prints `ok` when
  the calculation itself is right.
- **"No key saved yet".** This computer has no key: copy it, as above.
- **No computer with the key is left.** Shopify's recovery codes get in once each; they
  were shown when the second step was set up and are kept by Andreas, not here. Without
  them: Shopify's account recovery at accounts.shopify.com.

## Take it away from a computer

```sh
rm -r ~/.config/shopify-2fa
```

The command stays (Home Manager owns it) and prints no code without the key.
