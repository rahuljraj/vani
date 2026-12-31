# Building the app with login

Without the settings below, the app has no login at all. Every other feature
works, and testers see nothing new. Testers get a build with login only when
the final privacy wording is in it.

## Try it without any account

A pretend Google, Supabase and server run inside the app. Nothing leaves the
phone for the login:

```powershell
flutter run -t test/pretend_login.dart
```

## The real one

1. **Google Cloud:** one "Web application" client ID, and one Android client ID
   for each signing key (package `com.vani.vani` and the key's SHA-1): Play's
   app signing key, the upload key, and debug keys. Keep debug keys in a
   separate project for testing. A release build without `key.properties` is
   signed with the debug key.
2. **Supabase, Google provider:** the Web client ID and its secret. Keep "Skip
   nonce check" **off**. Turn off every other way to log in, also anonymous.
3. **Supabase, sessions:** tokens last 1 hour or less, and refresh tokens are
   replaced on use.
4. **Server:** `APP_API_ENABLED` on. See the backend's `docs/deploy.md`.
5. Put the four values in `login.json`, beside `pubspec.yaml`. Git ignores it:

```json
{
  "VANI_API_URL": "https://...",
  "SUPABASE_URL": "https://...supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_...",
  "GOOGLE_WEB_CLIENT_ID": "....apps.googleusercontent.com"
}
```

```powershell
flutter run --dart-define-from-file=login.json
```

None of the four is a secret, because anyone can read them out of an app. Never
put a key that starts with `sb_secret_` or `eyJ` here. The app refuses both, and
also any address that isn't plain `https://host`. If one value is missing or
wrong, login stays off.

## If Google's window closes and nothing happens

Android reports a wrong setup as if the user had cancelled. Check the SHA-1 of
the key that signed this very build, the package name, and that
`GOOGLE_WEB_CLIENT_ID` is the Web one. A debug build prints Google's reason:
look for `Google login:` in the log.

## How the login is protected

- Google's proof holds a random number made for that one login, so it can't be
  used again.
- Tokens are encrypted with a key in Android's Keystore. They are not in
  backups, and don't move to a new phone.
- Tokens go only to the two addresses above, over https. Redirects are refused.
- Nothing logs a token, an email or an answer of the server.
- Logging out deletes the login from the phone and ends the session at Supabase.
  Without internet, only the first part happens: the tokens are gone from the
  phone, but Supabase isn't told. Answers that arrive later are ignored.
