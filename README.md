# Coupon Clipper

A native macOS app that clips your Kroger digital coupons in one click. It works on kroger.com and the
Kroger family of stores (Ralphs, Fred Meyer, Fry's, King Soopers, Smith's, Dillons, QFC, Food 4 Less,
Mariano's, Pick 'n Save, Metro Market, Baker's, City Market).

## Install

Download `Coupon-Clipper.dmg` from the [latest release](https://github.com/rkoh46/coupon-clipper/releases/latest),
open it and drag **Coupon Clipper** to Applications. It runs on macOS 14 or later.

The app isn't notarized. The first time you open it, macOS will say it can't check the app: open
System Settings > Privacy & Security and click **Open Anyway**.

## Use

1. Pick your store from the menu at the top left.
2. Click **Sign In** and sign in on the store's own page inside the app. The app never sees your
   password. Your session stays on your Mac only, so later launches go straight to your card.
3. Click **Clip Coupons**.

The window shows how many coupons are on your card, your savings, and room left under your limit.
Below that, it lists the coupons not on your card yet, by department. Pick one or more departments to
clip only those. The highest-value coupons are clipped first, and a receipt lists what was added.
**View on ralphs.com** (or your store) opens your coupons page on the store's website, so you can
check it yourself.

**The card limit.** Kroger allows about 250 coupons on a card. The app stops at 239 by default, which
leaves room for coupons you clip yourself in the store app. Change it in Settings (⌘,). Old coupons
expire every week and make room again.

## How it works

Kroger's firewall blocks plain scripts, so the app loads the store's coupons page in Apple's WebKit,
like Safari. It copies the request headers the page itself uses (store, location), then calls the
same internal coupon API the page does, from inside the page:

- `GET /atlas/v1/savings-coupons/v2/coupons` lists every coupon. v1 was retired on 2026-12-01.
- `POST /atlas/v1/savings-coupons/v1/clip-unclip` with `action=CLIP&couponId=…` clips one.

The app takes the list address from the page's own request, so it follows Kroger if the address
moves again.

## Build

Needs Xcode and XcodeGen (`brew install xcodegen`):

```bash
mac/build.sh Release --install
```

`CLIPPER_SAMPLE=ready|clipping|done|signedout|failed` fills the window with sample data for
screenshots without contacting any store. `CLIPPER_DEBUG_LOG=<file>` writes the coupon requests the
site makes (method, address and header names only) to that file, which helps when Kroger changes
something.

## Credit

This began as a fork of [Shmakov/kroger-cli](https://github.com/Shmakov/kroger-cli) by Nikolay
Shmakov (MIT). Thanks, Nik.

The glass controls and their spring motion follow the design of
[bilalgursen/liquid-glass](https://github.com/bilalgursen/liquid-glass) (MIT). Only the design is followed,
rebuilt in SwiftUI; none of its code is included.

Not affiliated with The Kroger Co.
