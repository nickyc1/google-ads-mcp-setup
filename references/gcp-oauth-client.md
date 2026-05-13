# Creating the GCP OAuth 2.0 Desktop Client

This is the most fiddly step. Walks 5–10 minutes.

## 1. Pick or create a GCP project

Open [console.cloud.google.com](https://console.cloud.google.com). Top-left dropdown → **New Project** (or pick an existing personal project). Name it whatever — `nickbuilds-google-ads` works. Note the project number.

## 2. Enable the Google Ads API

In the project, search bar at top → "Google Ads API" → click into the result → **Enable**. Takes ~30s.

## 3. Configure the OAuth consent screen

Left nav → **APIs & Services** → **OAuth consent screen**.

- **User Type:** External (unless you're inside a Google Workspace org and want Internal).
- **App name:** anything — `google-ads-mcp-local` is fine. Won't be shown to anyone but you.
- **User support email:** your email.
- **Developer contact information:** your email.

Click **Save and Continue**.

### Scopes step

Click **Add or Remove Scopes**. In the filter, paste:

```
https://www.googleapis.com/auth/adwords
```

Check it, **Update**, **Save and Continue**.

### Test users step

If you set User Type to **External** and your app is in "Testing" mode (which it is by default), Google will block OAuth from anyone not on this list. Add the Google account that owns or is linked to the MCC. **Save and Continue**.

You can leave the app in Testing — refresh tokens for test users last forever as long as you don't revoke.

## 4. Create the OAuth client

Left nav → **APIs & Services** → **Credentials** → **Create Credentials** → **OAuth client ID**.

- **Application type:** **Desktop app** (NOT Web application)
- **Name:** anything

Click **Create**. Google pops a modal showing:

- **Client ID** — looks like `123456789-abcdef.apps.googleusercontent.com`
- **Client secret** — looks like `GOCSPX-xxxxxxxxxx`

Copy both. You can also click **Download JSON** to save the whole client_secrets file (useful if you want to skip the `cat > /tmp/google-ads-client-secrets.json` step in the parent SKILL.md and pass the downloaded file directly to `google-oauthlib-tool --client-secrets`).

## 5. Confirm scope on the consent screen

Back at **OAuth consent screen**, scroll to **Scopes** and confirm `https://www.googleapis.com/auth/adwords` is listed. If it's missing, the OAuth flow will succeed but the issued token won't have Ads API access and every API call will 403.

## Gotchas

- **"App not verified" warning** during the browser OAuth flow is expected for unverified apps in Testing mode. Click **Advanced** → **Go to {app name} (unsafe)** — it's *your* app, you're the developer, this is fine.

- If you switch from **Testing** to **In production** the user-cap goes away but Google may require app verification (logo, privacy policy, etc.) depending on scopes. For a personal/internal tool, staying in Testing forever is the right move.

- **Redirect URI must be `http://localhost`** (no port, no path) for a Desktop app. The `google-oauthlib-tool` will pick a port itself (usually 8080) and append it at runtime. Don't add custom redirect URIs — Desktop clients don't use the same redirect-URI allowlist that Web clients do.
