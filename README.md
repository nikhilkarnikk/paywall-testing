# Paywall testing

A paywall for iOS apps that you can A/B test without an app update. An open-source take on Superwall that runs entirely on
your own server: no vendor, no fees on your sales.

![One paywall in three versions: a list of plans, a single offer, and plans side by side](docs/versions.png)

These are one app and one line of code. The second and third came from the server:

```json
{ "title": "Pay once, keep it", "products": ["pro_life"] }
{ "layout": "compare", "accent": "#E8632B", "selected": "pro_life", "button": "Start reading" }
```

- **Native.** SwiftUI and StoreKit 2, no web views, no other packages. Dark mode and Dynamic Type.
- **Never in the way.** The app always has its own paywall. A test only changes what it names, and with no server or no
  signal nothing breaks and nothing waits.
- **Honest.** Prices and trial terms always come from the App Store and are always on screen. No test can hide them, or the
  way out.
- **Real answers.** It reports who saw which version and who bought, to your server, which says which one won.

> New, and not in a shipped app yet. The purchase path is tested against StoreKit's test store. Try it, and please
> [say what broke](https://github.com/nikhilkarnikk/paywall-testing/issues).

## Put it in an app

In Xcode: **File > Add Package Dependencies**, `https://github.com/nikhilkarnikk/paywall-testing`. iOS 16 and later.

```swift
import PaywallTesting

// once, at launch
Paywalls.shared.start(key: "stm_...", host: URL(string: "https://app-analytics.you.workers.dev")!,
                       properties: ["environment": "production"])

// your paywall, and where it opens
var upgrade: Paywall = {
    var p = Paywall(title: "Read without limits", products: ["pro_year", "pro_month", "pro_life"])
    p.features = ["The whole library", "Offline reading"]
    p.badges = ["pro_year": "Best value"]
    p.terms = URL(string: "https://example.com/terms")
    p.privacy = URL(string: "https://example.com/privacy")
    return p
}()

Button("Upgrade") { showing = true }
    .paywall("upgrade", isPresented: $showing, default: upgrade) { result in
        switch result {
        case .bought, .restored: unlock()
        case .pending, .closed, .hidden: break
        }
    }
```

It works before you have a server: leave out `start` and you have a plain paywall.

**What it leaves to you:** remembering what someone owns. Read StoreKit's `Transaction.currentEntitlements` at launch
(`AppStorePlans().owned()` does), and listen to `Transaction.updates` for purchases approved later.

## The server

You run it yourself: [app-analytics](https://github.com/nikhilkarnikk/app-analytics), on your own Cloudflare account. It is
free for a small app and takes a few minutes to set up. It hands out the versions, collects the results, and has the page to
make a test, start it and see who won. Its address and your app's key go into `start` above.

## Run a test

Name it after the paywall it is for: the paywall's name, a dash, and anything. `upgrade-one-offer` is a test on `upgrade`.
Leave the first version empty, so it is the paywall you have now, and give the other what it changes:

| key | |
|---|---|
| `title`, `subtitle`, `features` | the words |
| `products` | which plans, in what order |
| `selected` | the one picked first |
| `badges` | `{ "pro_year": "Best value" }` |
| `layout` | `list`, `compare` (side by side, 2 or 3 plans) or `single` (one plan, the others behind "See all plans") |
| `button`, `close` | their words |
| `closeAfter` | seconds before the way out works, 10 at most |
| `image` | an https address, or a name in your asset catalog |
| `accent` | `#RRGGBB` |
| `terms`, `privacy` | https addresses |
| `show` | `false`: no paywall here at all |

An app version that doesn't know a key ignores it. **To test a price**, make a second product at that price in App Store
Connect and test which one is offered.

Someone keeps their version, also between launches. A new answer from the server never changes a paywall they have already
seen until the app is opened again. Run one test on a paywall at a time.

**How many people?** More than most expect. If 2 in 100 buy now, seeing a version that doubles that takes about 1,100 people
in each. Test big differences, not single words.

## Your own screen, or your own purchases

Any screen can use the same tests:

```swift
let offer = Paywalls.shared.offer("upgrade", default: upgrade)   // offer.paywall has this person's version
Paywalls.shared.seen(offer)                                      // when it comes up, not before
```

If RevenueCat or your own code sells things, make a `PlanStore` (three functions) and set `Paywalls.shared.store`.

If your app already has an analytics SDK, pass its anonymous id as `distinctID`, so both count one person.

## What it sends

`$feature_flag_called` and `paywall_shown` when it comes up, then `paywall_plan_selected`, `purchase_started`,
`purchase_completed` (`product_id`, `price` actually paid, `currency`, `trial`), `purchase_cancelled`, `purchase_failed`,
`purchase_restored` and `paywall_closed`. With them: a random id for the install, the app's version and the iOS version. Events
wait in a file until the server has them. The package has a privacy manifest; your App Store privacy answers should include
Product Interaction and Purchases.

A free trial is a `purchase_completed` with price 0. A later renewal happens at Apple and is not counted here.

## Not there yet

Android, languages other than English for the fixed words ("Restore purchases", the terms line), a visual editor, and
consumable purchases.

## Try the example

Open `Example/Example.xcodeproj` and run it. It has its own test plans, so buying costs nothing. To connect it, put your
key and address in the scheme's environment variables.

`swift test` runs the package's tests; the example's tests buy things in StoreKit's test store.

[MIT](LICENSE). Not connected with Apple or Superwall.
