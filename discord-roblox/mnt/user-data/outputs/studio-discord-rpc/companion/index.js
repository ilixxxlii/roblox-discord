#!/usr/bin/env node
/**
 * Studio Activity Companion
 * ─────────────────────────────────────────────────────────────────────────────
 * Runs on the user's local machine.
 * Polls the backend server for Studio activity, then uses Discord's local IPC
 * to update Rich Presence on the user's Discord client.
 *
 * Setup:
 *   1. npm install
 *   2. node index.js --setup   (first run)
 *   3. node index.js           (subsequent runs)
 * ─────────────────────────────────────────────────────────────────────────────
 */

const RPC      = require("discord-rpc");
const axios    = require("axios");
const fs       = require("fs");
const path     = require("path");
const readline = require("readline");

// ─── Config file lives in the user's home directory ───────────────────────
const CONFIG_DIR  = process.env.APPDATA || process.env.HOME || process.cwd();
const CONFIG_FILE = path.join(CONFIG_DIR, ".studio-activity.json");

let config = {
  serverUrl:    "",
  sessionToken: "",
  appId:        "",  // Discord Application ID (users create their own app for a custom icon)
};

function loadConfig() {
  try {
    if (fs.existsSync(CONFIG_FILE)) {
      config = { ...config, ...JSON.parse(fs.readFileSync(CONFIG_FILE, "utf8")) };
    }
  } catch {}
}

function saveConfig() {
  fs.writeFileSync(CONFIG_FILE, JSON.stringify(config, null, 2));
}

// ─── Interactive setup wizard ─────────────────────────────────────────────
async function setup() {
  const rl  = readline.createInterface({ input: process.stdin, output: process.stdout });
  const ask = (q) => new Promise((resolve) => rl.question(q, resolve));

  console.log("\n╔══════════════════════════════════════════╗");
  console.log("║   Studio Activity Companion — Setup     ║");
  console.log("╚══════════════════════════════════════════╝\n");

  console.log("You need three things:");
  console.log("  1. The URL of your hosted Studio Activity server");
  console.log("  2. Your session token (shown in the Studio plugin)");
  console.log("  3. A Discord Application ID (for the custom RPC appearance)\n");

  console.log("─── Discord App ID ───────────────────────────────────────────");
  console.log("  a) Go to https://discord.com/developers/applications");
  console.log("  b) Create a new application (name it 'Roblox Studio' or similar)");
  console.log("  c) Upload a large image called 'roblox_studio' under Rich Presence → Art Assets");
  console.log("  d) Copy the Application ID from the General Information page\n");

  config.serverUrl    = (await ask(`Server URL [${config.serverUrl || "https://your-server.com"}]: `)).trim()
                        || config.serverUrl;
  config.sessionToken = (await ask(`Session token [${config.sessionToken ? "****" + config.sessionToken.slice(-4) : "none"}]: `)).trim()
                        || config.sessionToken;
  config.appId        = (await ask(`Discord Application ID [${config.appId || "none"}]: `)).trim()
                        || config.appId;

  rl.close();
  saveConfig();
  console.log(`\n✅  Config saved to ${CONFIG_FILE}\n`);
}

// ─── Discord RPC client ───────────────────────────────────────────────────
let rpcClient     = null;
let rpcReady      = false;
let lastActivity  = "";   // JSON string, used to skip redundant updates
let pollInterval  = null;

async function connectRPC() {
  if (rpcClient) {
    try { rpcClient.destroy(); } catch {}
  }

  rpcClient = new RPC.Client({ transport: "ipc" });
  RPC.register(config.appId);

  rpcClient.on("ready", () => {
    console.log(`✅  Discord RPC connected as ${rpcClient.user?.username || "unknown"}`);
    rpcReady = true;
    startPolling();
  });

  rpcClient.on("disconnected", () => {
    rpcReady = false;
    console.log("⚠️   Discord RPC disconnected. Reconnecting in 10s…");
    clearInterval(pollInterval);
    setTimeout(connectRPC, 10_000);
  });

  try {
    await rpcClient.login({ clientId: config.appId });
  } catch (err) {
    rpcReady = false;
    console.error(`❌  RPC connect failed: ${err.message}`);
    console.log("    Make sure Discord is running. Retrying in 15s…\n");
    clearInterval(pollInterval);
    setTimeout(connectRPC, 15_000);
  }
}

// ─── Activity polling ─────────────────────────────────────────────────────
async function pollAndUpdate() {
  if (!rpcReady) return;

  try {
    const { data } = await axios.get(
      `${config.serverUrl}/api/session/${config.sessionToken}`,
      { timeout: 6_000 }
    );

    if (!data.activity) {
      // Studio is inactive — clear presence
      if (lastActivity !== "CLEAR") {
        await rpcClient.clearActivity();
        lastActivity = "CLEAR";
        console.log("⚫  Presence cleared (Studio offline)");
      }
      return;
    }

    // Build the RPC activity object
    const activity = {
      details:        truncate(data.activity.details || "Roblox Studio", 128),
      state:          truncate(data.activity.state   || "Editing",       128),
      startTimestamp: data.activity.startTimestamp
                        ? new Date(data.activity.startTimestamp * 1000)
                        : undefined,
      largeImageKey:  "roblox_studio",
      largeImageText: "Roblox Studio",
      smallImageKey:  "roblox",
      smallImageText: "Roblox",
      instance:       false,
    };

    // Only push an update if something changed
    const activityKey = JSON.stringify(activity);
    if (activityKey === lastActivity) return;

    await rpcClient.setActivity(activity);
    lastActivity = activityKey;
    console.log(`✨  Presence → ${activity.details} · ${activity.state}`);
  } catch (err) {
    if (err.code === "ECONNREFUSED") {
      console.error(`❌  Cannot reach server at ${config.serverUrl}`);
    }
    // Other errors are transient — silent
  }
}

function startPolling() {
  pollAndUpdate();
  clearInterval(pollInterval);
  pollInterval = setInterval(pollAndUpdate, 15_000);
}

// ─── Utils ────────────────────────────────────────────────────────────────
function truncate(str, max) {
  return str.length > max ? str.slice(0, max - 1) + "…" : str;
}

// ─── Entry point ─────────────────────────────────────────────────────────
async function main() {
  loadConfig();

  const isSetup = process.argv.includes("--setup");

  if (isSetup || !config.serverUrl || !config.sessionToken || !config.appId) {
    await setup();
    loadConfig();
  }

  console.log("\n🚀 Studio Activity Companion starting…");
  console.log(`   Server:  ${config.serverUrl}`);
  console.log(`   Token:   ****${config.sessionToken.slice(-6)}`);
  console.log(`   App ID:  ${config.appId}`);
  console.log("\nConnecting to Discord…\n");

  process.on("SIGINT", async () => {
    console.log("\nShutting down…");
    if (rpcClient && rpcReady) {
      await rpcClient.clearActivity().catch(() => {});
      rpcClient.destroy();
    }
    process.exit(0);
  });

  await connectRPC();
}

main().catch(console.error);
