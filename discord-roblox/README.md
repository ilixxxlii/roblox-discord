# ⚡ Studio Activity — Discord Rich Presence for Roblox Studio

Show what you're building in Roblox Studio directly on your Discord profile.

```
Roblox Studio  ──▶  Backend Server  ──▶  Companion App  ──▶  Discord RPC
   (plugin)         (you host this)        (runs locally)     (your profile)
```

---

## 📦 Project Structure

```
studio-discord-rpc/
├── plugin/
│   └── StudioActivity.lua      ← Install this in Roblox Studio
├── server/
│   ├── index.js                ← Express backend (host this)
│   ├── .env.example            ← Copy to .env and fill in
│   └── public/                 ← Auth web pages
├── companion/
│   └── index.js                ← Run this locally on your PC
├── Dockerfile                  ← For containerized hosting
└── README.md
```

---

## 🚀 Quick Start (3 steps)

### Step 1 — Host the Server

**Option A: Railway (recommended, free tier)**
1. Fork this repo on GitHub
2. Go to [railway.app](https://railway.app) → New Project → Deploy from GitHub
3. Set environment variables (see below)
4. Done — Railway gives you a public URL

**Option B: Render**
1. Fork the repo → [render.com](https://render.com) → New Web Service
2. Set build command: `cd server && npm install`
3. Set start command: `cd server && node index.js`
4. Set environment variables

**Option C: Docker (self-hosted)**
```bash
docker build -t studio-activity .
docker run -p 3000:3000 \
  -e DISCORD_CLIENT_ID=xxx \
  -e DISCORD_CLIENT_SECRET=xxx \
  -e BASE_URL=http://your-domain.com \
  -e REDIRECT_URI=http://your-domain.com/auth/callback \
  studio-activity
```

**Option D: Local (for testing)**
```bash
cd server
cp .env.example .env
# Edit .env with your credentials
npm install
npm start
```

---

### Step 2 — Create a Discord Application

1. Go to [discord.com/developers/applications](https://discord.com/developers/applications)
2. Click **New Application** → name it `Roblox Studio` (or anything)
3. Go to **OAuth2** tab:
   - Copy the **Client ID** and **Client Secret** into your server's `.env`
   - Under **Redirects**, add: `https://YOUR_SERVER_URL/auth/callback`
4. Go to **Rich Presence → Art Assets**:
   - Upload an image named exactly `roblox_studio` (used as the large RPC icon)
   - Optionally upload `roblox` as a small icon
5. Copy the **Application ID** — you'll need it for the companion

**Environment variables for the server:**

| Variable | Description |
|---|---|
| `DISCORD_CLIENT_ID` | OAuth2 Client ID from step 3 |
| `DISCORD_CLIENT_SECRET` | OAuth2 Client Secret from step 3 |
| `BASE_URL` | Public URL of your server (no trailing slash) |
| `REDIRECT_URI` | `{BASE_URL}/auth/callback` |
| `PORT` | Port to listen on (default: 3000) |

---

### Step 3 — Install Plugin & Companion

**Install the Studio plugin:**
1. Open Roblox Studio
2. Go to `Plugins` → `Plugin Folder` (or use the Plugins menu)
3. Copy `plugin/StudioActivity.lua` into the plugins folder
4. Restart Studio
5. Click the **⚡ Studio Activity** button in the Plugins toolbar

**In the plugin widget:**
- Set the **Server URL** to your hosted server URL
- Click **Link Discord Account** → copy the link → open it in your browser
- Authorize with Discord → you'll see a success page

**Set up the companion app (runs on YOUR computer):**
```bash
cd companion
npm install
node index.js --setup
```

Follow the prompts:
- **Server URL**: Same URL as in the plugin
- **Session token**: Copy from the plugin widget (shown after first launch)
- **Discord App ID**: The Application ID from Step 2

Then just run it:
```bash
node index.js
```

The companion will connect to your local Discord client and keep your Rich Presence updated.

**To auto-start with Windows:**
Create a shortcut to `companion/start.bat`:
```batch
@echo off
cd /d "%~dp0"
node index.js
```
Place the shortcut in `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup`.

---

## ✨ Features

| Feature | Description |
|---|---|
| **Real-time activity** | Shows the place name you're editing, refreshed every 15s |
| **Elapsed time** | Discord shows how long you've been in Studio |
| **OAuth2 auth** | Secure Discord login — no passwords stored |
| **Toggle on/off** | Disable activity from the plugin widget any time |
| **Multiple accounts** | Each session token is independent — share the server with friends |
| **Auto-clear** | If Studio closes or goes idle, presence is automatically cleared |
| **Custom server** | Change the server URL in the plugin widget — host your own or use a shared one |
| **Reconnects** | Companion auto-reconnects if Discord restarts |

---

## 🔧 Sharing With Friends

Since the server is fully self-hostable and stateless:

1. Host the server once (Railway free tier handles many users)
2. Share your **server URL** with friends
3. Each friend installs the plugin, sets the same server URL, links their own Discord
4. Each gets an independent session — no interference

No database required. Sessions live in memory and clean up automatically.

---

## 🛠 Troubleshooting

**Plugin can't reach the server**
- Make sure the server URL in the plugin ends WITHOUT a slash
- Check that HTTP requests are enabled in Studio: `File → Game Settings → Security → Allow HTTP Requests`

**Link code expired**
- Codes expire after 10 minutes. Click "Link Discord Account" again to get a fresh code.

**Companion can't connect to Discord**
- Make sure Discord is running before you start the companion
- The companion will retry automatically every 10-15 seconds

**No presence showing in Discord**
- Verify the Discord Application ID in the companion config matches your app
- Make sure the companion is running and shows "✅ Discord RPC connected"
- Check that Discord's "Display current activity as a status message" is enabled in your Discord settings

---

## 📝 Notes

- Session data is stored in-memory only — it clears when the server restarts
- No user data is persisted; OAuth2 tokens are used once to identify you and discarded
- The `identify` scope only reads your username and avatar — no other permissions
