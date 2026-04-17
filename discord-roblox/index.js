/**
 * Studio Activity Server
 * ─────────────────────────────────────────────────────────────────────────────
 * Bridges Roblox Studio → Discord Rich Presence via:
 *   1. Roblox Studio plugin sends heartbeats here
 *   2. Discord OAuth2 identifies the user
 *   3. Local companion app polls here and updates Discord RPC
 * ─────────────────────────────────────────────────────────────────────────────
 */

require("dotenv").config();
const express = require("express");
const cors    = require("cors");
const crypto  = require("crypto");
const axios   = require("axios");
const path    = require("path");

const app  = express();
const PORT = process.env.PORT || 3000;

const CLIENT_ID     = process.env.DISCORD_CLIENT_ID;
const CLIENT_SECRET = process.env.DISCORD_CLIENT_SECRET;
const BASE_URL      = (process.env.BASE_URL || `http://localhost:${PORT}`).replace(/\/$/, "");
const REDIRECT_URI  = process.env.REDIRECT_URI || `${BASE_URL}/auth/callback`;

// ─── Middleware ────────────────────────────────────────────────────────────
app.use(express.json());
app.use(cors({ origin: "*" }));
app.use(express.static(path.join(__dirname, "public")));

// ─── In-Memory Stores ─────────────────────────────────────────────────────
/**
 * sessions  Map<token, SessionData>
 *   SessionData = { discordId, username, avatar, activity, lastSeen, linkedAt }
 *
 * linkCodes Map<code, { token, expires }>
 *   Short-lived codes that tie a plugin session to an OAuth2 flow
 *
 * oauthState Map<state, { code }>
 *   Anti-CSRF state tokens for OAuth2
 */
const sessions  = new Map();
const linkCodes = new Map();
const oauthState = new Map();

// ─── Helpers ───────────────────────────────────────────────────────────────
const genToken = (bytes = 32) => crypto.randomBytes(bytes).toString("hex");

/** Remove stale data periodically */
setInterval(() => {
  const now = Date.now();
  for (const [code, val] of linkCodes) {
    if (val.expires < now) linkCodes.delete(code);
  }
  for (const [state, val] of oauthState) {
    if (val.expires < now) oauthState.delete(state);
  }
  // Clean up sessions that have been totally inactive for 7 days
  for (const [token, session] of sessions) {
    if (!session.lastSeen) continue;
    if (now - session.lastSeen > 7 * 24 * 60 * 60 * 1000) {
      sessions.delete(token);
    }
  }
}, 60_000);

// ─────────────────────────────────────────────────────────────────────────────
//  LINK FLOW
// ─────────────────────────────────────────────────────────────────────────────

/**
 * POST /api/link/generate
 * Called by the Studio plugin to get a shareable auth URL.
 * Body: { token?: string }
 * Returns: { code, authUrl, token }
 */
app.post("/api/link/generate", (req, res) => {
  const token = req.body?.token || genToken();

  if (!sessions.has(token)) {
    sessions.set(token, {
      discordId: null,
      username:  null,
      avatar:    null,
      activity:  null,
      lastSeen:  null,
      linkedAt:  null,
    });
  }

  const code = genToken(8);
  linkCodes.set(code, { token, expires: Date.now() + 10 * 60_000 }); // 10 min

  res.json({
    code,
    authUrl: `${BASE_URL}/link?code=${code}`,
    token,
  });
});

/**
 * GET /api/link/poll/:code
 * Plugin polls this until linked or expired.
 * Returns: { status: "pending" | "linked" | "expired", token?, username? }
 */
app.get("/api/link/poll/:code", (req, res) => {
  const link = linkCodes.get(req.params.code);
  if (!link)              return res.json({ status: "expired" });
  if (link.expires < Date.now()) {
    linkCodes.delete(req.params.code);
    return res.json({ status: "expired" });
  }

  const session = sessions.get(link.token);
  if (session?.discordId) {
    return res.json({ status: "linked", token: link.token, username: session.username });
  }

  res.json({ status: "pending" });
});

// ─────────────────────────────────────────────────────────────────────────────
//  DISCORD OAUTH2
// ─────────────────────────────────────────────────────────────────────────────

/**
 * GET /auth/discord?code=<link_code>
 * Initiated when user clicks "Authorize with Discord" on the link page.
 */
app.get("/auth/discord", (req, res) => {
  const { code: linkCode } = req.query;
  if (!linkCode || !linkCodes.has(linkCode)) {
    return res.redirect("/error.html?msg=Invalid+or+expired+link+code");
  }

  if (!CLIENT_ID) {
    return res.redirect("/error.html?msg=Server+not+configured+(missing+DISCORD_CLIENT_ID)");
  }

  const state = genToken(16);
  oauthState.set(state, { code: linkCode, expires: Date.now() + 10 * 60_000 });

  const params = new URLSearchParams({
    client_id:     CLIENT_ID,
    redirect_uri:  REDIRECT_URI,
    response_type: "code",
    scope:         "identify",
    state,
  });

  res.redirect(`https://discord.com/oauth2/authorize?${params}`);
});

/**
 * GET /auth/callback
 * Discord redirects here after the user authorizes.
 */
app.get("/auth/callback", async (req, res) => {
  const { code, state, error } = req.query;

  if (error) return res.redirect("/error.html?msg=" + encodeURIComponent(error));

  const pending = oauthState.get(state);
  if (!pending) return res.redirect("/error.html?msg=Invalid+OAuth+state");
  oauthState.delete(state);

  const link = linkCodes.get(pending.code);
  if (!link || link.expires < Date.now()) {
    return res.redirect("/error.html?msg=Link+code+expired");
  }

  try {
    // Exchange auth code for access token
    const tokenRes = await axios.post(
      "https://discord.com/api/oauth2/token",
      new URLSearchParams({
        client_id:     CLIENT_ID,
        client_secret: CLIENT_SECRET,
        grant_type:    "authorization_code",
        code,
        redirect_uri:  REDIRECT_URI,
      }),
      { headers: { "Content-Type": "application/x-www-form-urlencoded" } }
    );

    const { access_token } = tokenRes.data;

    // Fetch Discord user info
    const userRes = await axios.get("https://discord.com/api/users/@me", {
      headers: { Authorization: `Bearer ${access_token}` },
    });
    const user = userRes.data;

    // Store in session
    const session = sessions.get(link.token);
    Object.assign(session, {
      discordId:   user.id,
      username:    user.username,
      globalName:  user.global_name || user.username,
      avatar:      user.avatar,
      linkedAt:    Date.now(),
    });

    res.redirect(`/success.html?username=${encodeURIComponent(user.global_name || user.username)}`);
  } catch (err) {
    console.error("[OAuth callback error]", err?.response?.data || err.message);
    res.redirect("/error.html?msg=Discord+authorization+failed");
  }
});

// ─────────────────────────────────────────────────────────────────────────────
//  ACTIVITY API
// ─────────────────────────────────────────────────────────────────────────────

/**
 * POST /api/activity
 * Studio plugin sends current activity here on a heartbeat.
 * Body: { token: string, activity: { details, state, placeId, startTimestamp } }
 */
app.post("/api/activity", (req, res) => {
  const { token, activity } = req.body || {};
  if (!token || !sessions.has(token)) {
    return res.status(401).json({ error: "Invalid session token" });
  }

  const session = sessions.get(token);
  session.activity = { ...activity, receivedAt: Date.now() };
  session.lastSeen = Date.now();

  res.json({ ok: true });
});

/**
 * GET /api/session/:token
 * Companion app polls this to get the current activity.
 * Returns: { linked, username, globalName, avatar, activity }
 *   activity is null if Studio hasn't sent a heartbeat in >30 seconds
 */
app.get("/api/session/:token", (req, res) => {
  const session = sessions.get(req.params.token);
  if (!session) return res.status(404).json({ error: "Session not found" });

  const isActive = session.lastSeen && (Date.now() - session.lastSeen < 30_000);

  res.json({
    linked:     !!session.discordId,
    username:   session.username,
    globalName: session.globalName,
    avatar:     session.avatar,
    activity:   isActive ? session.activity : null,
  });
});

/**
 * POST /api/unlink
 * Removes the Discord identity from a session (keeps token alive).
 * Body: { token: string }
 */
app.post("/api/unlink", (req, res) => {
  const session = sessions.get(req.body?.token);
  if (session) {
    session.discordId  = null;
    session.username   = null;
    session.globalName = null;
    session.avatar     = null;
    session.activity   = null;
  }
  res.json({ ok: true });
});

// ─────────────────────────────────────────────────────────────────────────────
//  PAGES
// ─────────────────────────────────────────────────────────────────────────────
app.get("/link", (_req, res) => res.sendFile(path.join(__dirname, "public", "link.html")));
app.get("/",     (_req, res) => res.sendFile(path.join(__dirname, "public", "index.html")));

// ─────────────────────────────────────────────────────────────────────────────
//  HEALTH
// ─────────────────────────────────────────────────────────────────────────────
app.get("/health", (_req, res) =>
  res.json({ status: "ok", sessions: sessions.size, timestamp: new Date().toISOString() })
);

// ─────────────────────────────────────────────────────────────────────────────
//  START
// ─────────────────────────────────────────────────────────────────────────────
app.listen(PORT, () => {
  console.log(`\n🚀 Studio Activity Server`);
  console.log(`   Listening on port ${PORT}`);
  console.log(`   Base URL: ${BASE_URL}`);
  if (!CLIENT_ID) {
    console.warn("\n⚠️  DISCORD_CLIENT_ID is not set! OAuth2 will not work.");
    console.warn("   Copy .env.example to .env and fill in your Discord app credentials.\n");
  }
});
