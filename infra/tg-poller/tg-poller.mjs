import fs from 'node:fs';

const TOKEN = process.env.TG_BOT_TOKEN;
const SECRET = process.env.TG_WEBHOOK_SECRET;
const WEBHOOK_URL = process.env.N8N_WEBHOOK_URL || 'http://n8n:5678/webhook/tg-warehouse-incoming';
const OFFSET_FILE = '/tmp/tg_offset.txt';

if (!TOKEN || !SECRET) {
  console.error('Missing TG_BOT_TOKEN or TG_WEBHOOK_SECRET');
  process.exit(1);
}

const tgBase = `https://api.telegram.org/bot${TOKEN}`;
let offset = 0;
let firstBoot = true;
try {
  if (fs.existsSync(OFFSET_FILE)) {
    const saved = parseInt(fs.readFileSync(OFFSET_FILE, 'utf8').trim(), 10);
    if (Number.isFinite(saved) && saved > 0) {
      offset = saved;
      firstBoot = false;
    }
  }
} catch {}

function saveOffset(val) {
  offset = val;
  try { fs.writeFileSync(OFFSET_FILE, String(val)); } catch {}
}

async function deleteWebhookWithRetry() {
  for (let attempt = 1; ; attempt++) {
    try {
      const res = await fetch(`${tgBase}/deleteWebhook`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ drop_pending_updates: false }),
        signal: AbortSignal.timeout(15000),
      });
      const json = await res.json();
      if (json.ok) {
        console.log('deleteWebhook OK');
        return;
      }
      console.error('deleteWebhook not ok:', res.status, json.description || '');
    } catch (err) {
      console.error(`deleteWebhook attempt ${attempt} failed:`, err.message);
    }
    await new Promise(r => setTimeout(r, Math.min(2000 * attempt, 15000)));
  }
}

async function forwardUpdate(update) {
  const res = await fetch(WEBHOOK_URL, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Telegram-Bot-Api-Secret-Token': SECRET,
    },
    body: JSON.stringify(update),
    signal: AbortSignal.timeout(15000),
  });
  if (!res.ok) {
    const body = await res.text().catch(() => '');
    throw new Error(`n8n webhook HTTP ${res.status}: ${body.slice(0, 160)}`);
  }
  return res.status;
}

await deleteWebhookWithRetry();

let backoffMs = 2000;
while (true) {
  try {
    const url = `${tgBase}/getUpdates?offset=${offset}&timeout=25&allowed_updates=${encodeURIComponent(JSON.stringify(['message', 'callback_query']))}`;
    const res = await fetch(url, { signal: AbortSignal.timeout(35000) });
    const json = await res.json();
    if (!json.ok) {
      throw new Error(`getUpdates HTTP ${res.status}: ${json.description || 'unknown'}`);
    }
    backoffMs = 2000;
    const updates = json.result || [];
    if (updates.length > 0) {
      if (firstBoot && updates.length > 1) {
        const latest = updates[updates.length - 1];
        const status = await forwardUpdate(latest);
        saveOffset(latest.update_id + 1);
        console.log(`Initial backlog deduped (${updates.length} -> 1), forwarded update_id=${latest.update_id} -> n8n HTTP ${status}`);
      } else {
        for (const u of updates) {
          const status = await forwardUpdate(u);
          saveOffset(u.update_id + 1);
          console.log(`Forwarded update_id=${u.update_id} -> n8n HTTP ${status}`);
        }
      }
      firstBoot = false;
    } else {
      firstBoot = false;
    }
  } catch (err) {
    console.error('Poll error:', err.message);
    await new Promise(r => setTimeout(r, backoffMs));
    backoffMs = Math.min(backoffMs * 2, 15000);
  }
}
