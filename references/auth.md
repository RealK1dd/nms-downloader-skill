# NMS Authentication & Login

## Credential Storage

Credentials are stored in `TOOLS.md` (local, never committed to Git). Read them at runtime:

```
NMS_EMAIL=<read from TOOLS.md "NMS" section>
NMS_PASSWORD=<read from TOOLS.md "NMS" section>
```

**Never hardcode credentials in scripts or skill files.**

## Login Check

1. Navigate to `https://newmindstart.com/client`
2. Check if the page shows course content (logged in) or a login form (not logged in)
3. If logged in, extract the X-Token and proceed

## Google OAuth Login Flow

If the browser is not logged in, perform automated Google login:

1. Navigate to `https://newmindstart.com/login`
2. Click the "Login via Google" button
3. If redirected to Google accounts page:
   a. Enter email: `{NMS_EMAIL}` (from TOOLS.md)
   b. Click Next
   c. Enter password: `{NMS_PASSWORD}` (from TOOLS.md)
   d. Click Next
   e. Handle any "Verify it's you" prompts if possible
   f. Wait for redirect back to newmindstart.com
4. Verify login success: check for course content or user avatar
5. Extract X-Token: `document.querySelector("meta[name=X-Token]")?.getAttribute("content")`

### Handling Google 2FA / CAPTCHA

If Google presents 2FA or CAPTCHA that cannot be automated:
1. Log the issue clearly
2. Notify the user that manual login is required
3. Wait and retry periodically (user may complete login on another device)

### Session Persistence

The OpenClaw browser profile persists cookies between sessions. Once logged in, the session typically remains valid. Only re-authenticate when the login check fails.

## X-Token Extraction

The API auth token is embedded in every authenticated page:

```javascript
document.querySelector("meta[name=X-Token]")?.getAttribute("content")
```

This token is required for API calls but **not** for CDN video downloads.