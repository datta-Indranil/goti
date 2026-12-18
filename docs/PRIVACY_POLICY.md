# Privacy policy

The privacy policy shipped in the app is [`assets/legal/privacy_policy.md`](../assets/legal/privacy_policy.md); it is shown in **Settings › About › Privacy policy**. Edit that file, not a copy.

Before publishing:

1. Build with `PRIVACY_CONTACT` set (an email address or web page of whoever runs the service). The app puts it where the policy says `{{contact}}`; the release workflow refuses store builds without it.
2. Host the same text at a public URL for the store listings (for example GitHub Pages from this file) and enter that URL in Google Play Console and App Store Connect.
3. Keep it in step with the store privacy answers in [STORE_LISTING.md](STORE_LISTING.md) and the Apple privacy manifest written by `tool/configure_platforms.py`.

This text was written from what the code does (rides, photos, community, services) and is not legal advice. Have it reviewed for the countries you publish in.
