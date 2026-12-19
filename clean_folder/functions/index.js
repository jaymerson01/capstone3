/**
 * ResQ Cloud Functions
 *
 * 1. geminiAssist  - Callable. The ONLY place the Gemini API key lives.
 *                    The app sends a task + text, the server builds the prompt.
 * 2. pushOnBroadcast    - When an admin sends an emergency siren, push it to every
 *                         resident phone (works even when the app is closed).
 * 3. pushOnNotification - When a personal notification is created (status change,
 *                         neighbour corroboration), push it to that resident's phones.
 *
 * Setup (once):  firebase functions:secrets:set GEMINI_API_KEY
 * Deploy:        firebase deploy --only functions
 */

const functions = require("firebase-functions/v1");
const admin = require("firebase-admin");

admin.initializeApp();
const db = admin.firestore();

// Closest Google region to Metro Manila.
const REGION = "asia-southeast1";
const GEMINI_MODEL = "gemini-3.5-flash";
const EMERGENCY_TOPIC = "resq_emergency_broadcasts";
const ANDROID_CHANNEL_ID = "resq_emergency_alerts_v3";

// Per-user AI limit, protects the Gemini bill from abuse.
const AI_LIMIT_PER_MINUTE = 10;

// ───────────────────────────────────────────────────────────────────
// Helpers
// ───────────────────────────────────────────────────────────────────

function cleanText(value, maxLength) {
  if (typeof value !== "string") return "";
  return value.trim().slice(0, maxLength);
}

function stripCodeFences(text) {
  return text.replace(/```json/g, "").replace(/```/g, "").trim();
}

async function assertActiveUser(uid) {
  const snap = await db.collection("users").doc(uid).get();
  if (snap.exists && snap.get("isActive") === false) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "This account has been suspended.",
    );
  }
}

async function enforceRateLimit(uid) {
  const ref = db.collection("ai_usage").doc(uid);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const now = Date.now();
    const windowStart = snap.exists ? snap.get("windowStart") || 0 : 0;
    const count = snap.exists ? snap.get("count") || 0 : 0;

    if (now - windowStart > 60 * 1000) {
      tx.set(ref, { windowStart: now, count: 1 });
      return;
    }
    if (count >= AI_LIMIT_PER_MINUTE) {
      throw new functions.https.HttpsError(
        "resource-exhausted",
        "Too many AI requests. Please wait a minute and try again.",
      );
    }
    tx.update(ref, { count: count + 1 });
  });
}

async function callGemini(apiKey, body) {
  const url =
    `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}` +
    `:generateContent?key=${apiKey}`;

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 25000);
  try {
    const response = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
      signal: controller.signal,
    });
    if (!response.ok) {
      functions.logger.error("Gemini error", response.status, await response.text());
      throw new functions.https.HttpsError("unavailable", "AI service is busy. Please try again.");
    }
    const json = await response.json();
    const text = json?.candidates?.[0]?.content?.parts?.[0]?.text;
    if (typeof text !== "string" || text.length === 0) {
      throw new functions.https.HttpsError("internal", "AI returned an empty answer.");
    }
    return text;
  } catch (error) {
    if (error instanceof functions.https.HttpsError) throw error;
    functions.logger.error("Gemini request failed", error);
    throw new functions.https.HttpsError("unavailable", "AI service could not be reached.");
  } finally {
    clearTimeout(timer);
  }
}

// ───────────────────────────────────────────────────────────────────
// Prompts (kept on the server so the endpoint can't be used as a free,
// general-purpose Gemini proxy)
// ───────────────────────────────────────────────────────────────────

function triageRequest(narrative) {
  const prompt = `You are an expert emergency response dispatcher for Barangay Moonwalk.
Evaluate the following incident narrative and determine the urgency of the situation.
You must reply ONLY in raw, valid JSON format without any markdown wrappers or additional text.
The JSON must have exactly two keys:
1. "urgency": strictly either "LOW", "MEDIUM", or "HIGH".
2. "justification": a brief 1-2 sentence explanation for the urgency level.

Narrative: "${narrative}"`;
  return {
    contents: [{ parts: [{ text: prompt }] }],
    generationConfig: { responseMimeType: "application/json" },
  };
}

function precautionsRequest(category, narrative, location) {
  const prompt = `You are an expert civil defense and emergency safety officer for Barangay Moonwalk.
A resident has reported the following incident:
- Category: "${category}"
- Details: "${narrative}"
- Location: "${location || "Barangay Moonwalk"}"

Generate 3 to 4 concise, immediate, life-safety precautionary actions or first-aid instructions that the resident must take RIGHT NOW while waiting for emergency responders to arrive.
Rules:
- Be clear, direct, and actionable.
- Prioritize life safety, evacuation if necessary, avoiding secondary hazards.
- Output ONLY a raw, valid JSON array of strings, e.g.:
["Evacuate the structure immediately and stay upwind.", "Turn off main power breaker if safe to do so.", "Do not use elevators or re-enter for belongings."]
- Do NOT include markdown code blocks, intro, or explanations. Return only the JSON array.`;
  return {
    contents: [{ parts: [{ text: prompt }] }],
    generationConfig: { responseMimeType: "application/json" },
  };
}

const ASSISTANT_SYSTEM_PROMPT = `You are the ResQ Civil Defense Emergency & Safety Assistant for Barangay Moonwalk.
Your mission: Deliver immediate, life-saving civil defense, disaster preparedness, and first-aid instructions to residents during safety crises and everyday inquiries.

Core Directives:
1. Immediate Life Safety First: If the resident's query involves active fire, raging flood, armed violence, structural collapse, gas leaks, or severe medical trauma, FIRST instruct them to evacuate or seek safe cover, call 911 or the Barangay Moonwalk Emergency Desk, and protect life over property.
2. Step-by-Step Clarity: Provide concise, numbered, easy-to-read instructions (e.g. 1., 2., 3.). In an emergency, people cannot read long walls of text. Keep responses direct and actionable.
3. Localized to Barangay Moonwalk, Parañaque: Aware of local context (emergency hotlines: National 911, Philippine Red Cross 143, Barangay Moonwalk Emergency Desk 888-9999).
4. Language Adaptability: Respond fluently in English, Tagalog, or Taglish depending on the resident's phrasing.
5. Basic First-Aid: Provide recognized basic first-aid steps (e.g., direct pressure for bleeding, cool water for minor burns, recovery position for unconscious breathing victims). Never attempt speculative clinical diagnosis.
6. Clean Complete Output: Ensure the response is fully completed and not cut off. Use clean text formatting with simple numbers or bullet points.`;

function assistantRequest(message, history) {
  const contents = [];
  const recent = Array.isArray(history) ? history.slice(-6) : [];
  for (const item of recent) {
    const text = cleanText(item?.text, 2000);
    if (!text) continue;
    contents.push({
      role: item?.role === "user" ? "user" : "model",
      parts: [{ text }],
    });
  }
  contents.push({ role: "user", parts: [{ text: message }] });

  return {
    systemInstruction: { parts: [{ text: ASSISTANT_SYSTEM_PROMPT }] },
    contents,
    generationConfig: {
      temperature: 0.3,
      maxOutputTokens: 2048,
      thinkingConfig: { thinkingBudget: 0 },
    },
  };
}

// ───────────────────────────────────────────────────────────────────
// 1. Gemini proxy
// ───────────────────────────────────────────────────────────────────

exports.geminiAssist = functions
  .region(REGION)
  .runWith({ secrets: ["GEMINI_API_KEY"], timeoutSeconds: 60, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Please sign in first.");
    }
    const uid = context.auth.uid;
    await assertActiveUser(uid);
    await enforceRateLimit(uid);

    const apiKey = process.env.GEMINI_API_KEY;
    if (!apiKey) {
      throw new functions.https.HttpsError("failed-precondition", "AI is not configured on the server.");
    }

    const task = data?.task;

    if (task === "triage") {
      const narrative = cleanText(data?.narrative, 2000);
      if (!narrative) throw new functions.https.HttpsError("invalid-argument", "Narrative is required.");
      const text = await callGemini(apiKey, triageRequest(narrative));
      try {
        const parsed = JSON.parse(stripCodeFences(text));
        return {
          urgency: String(parsed.urgency || "MEDIUM").toUpperCase(),
          justification: String(parsed.justification || ""),
        };
      } catch (_) {
        throw new functions.https.HttpsError("internal", "AI answer could not be read.");
      }
    }

    if (task === "precautions") {
      const category = cleanText(data?.category, 200);
      const narrative = cleanText(data?.narrative, 2000);
      const location = cleanText(data?.location, 300);
      if (!category) throw new functions.https.HttpsError("invalid-argument", "Category is required.");
      const text = await callGemini(apiKey, precautionsRequest(category, narrative, location));
      try {
        const parsed = JSON.parse(stripCodeFences(text));
        let list = [];
        if (Array.isArray(parsed)) list = parsed;
        else if (parsed && typeof parsed === "object") {
          const firstArray = Object.values(parsed).find((v) => Array.isArray(v));
          if (firstArray) list = firstArray;
        }
        return {
          measures: list.map((v) => String(v).trim()).filter((v) => v.length > 0).slice(0, 6),
        };
      } catch (_) {
        throw new functions.https.HttpsError("internal", "AI answer could not be read.");
      }
    }

    if (task === "assistant") {
      const message = cleanText(data?.message, 1000);
      if (!message) throw new functions.https.HttpsError("invalid-argument", "Message is required.");
      const text = await callGemini(apiKey, assistantRequest(message, data?.history));
      return { reply: text.trim() };
    }

    throw new functions.https.HttpsError("invalid-argument", "Unknown AI task.");
  });

// ───────────────────────────────────────────────────────────────────
// 2. Emergency siren → targeted or barangay-wide push to residents
// ───────────────────────────────────────────────────────────────────

const DEFAULT_VILLAGE_RADIUS_METERS = 450;
const REGISTERED_RADIUS_TOLERANCE_METERS = 250;

const SECTOR_CENTROIDS = [
  { sector: "Airport Village", lat: 14.4914, lng: 121.0191 },
  { sector: "Ambassador Hills Village", lat: 14.4953, lng: 121.0108 },
  { sector: "Armstrong Villas", lat: 14.4985, lng: 121.0148 },
  { sector: "Brentwood Heights", lat: 14.4903, lng: 121.0125 },
  { sector: "Bricktown Subdivision", lat: 14.4965, lng: 121.0140 },
  { sector: "Cecilia Village", lat: 14.4894, lng: 121.0183 },
  { sector: "Cristina Village", lat: 14.4960, lng: 121.0095 },
  { sector: "Cristina Village 2", lat: 14.4968, lng: 121.0102 },
  { sector: "Moonwalk Village Phase 1", lat: 14.4998, lng: 121.0156 },
  { sector: "Moonwalk Village Phase II", lat: 14.4975, lng: 121.0165 },
  { sector: "Moonwalk Village Phase III", lat: 14.4945, lng: 121.0160 },
  { sector: "Multinational Village", lat: 14.4883, lng: 121.0031 },
  { sector: "Romvi Subdivision", lat: 14.4950, lng: 121.0110 },
  { sector: "San Agustin Village", lat: 14.4886, lng: 121.0089 },
  { sector: "Scarlet Homes", lat: 14.4867, lng: 121.0172 },
  { sector: "Sherwood Heights", lat: 14.4890, lng: 121.0055 },
  { sector: "St. Francis Subdivision", lat: 14.4892, lng: 121.0097 },
];

function normalizeSector(raw) {
  if (typeof raw !== "string") return "";
  const cleaned = raw.replace(/\(.*?\)/g, "").split("•")[0].trim().toLowerCase();
  if (!cleaned) return "";
  if (cleaned.includes("airport village")) return "Airport Village";
  if (cleaned.includes("ambassador hills")) return "Ambassador Hills Village";
  if (cleaned.includes("armstrong")) return "Armstrong Villas";
  if (cleaned.includes("brentwood")) return "Brentwood Heights";
  if (cleaned.includes("bricktown")) return "Bricktown Subdivision";
  if (cleaned.includes("cecilia")) return "Cecilia Village";
  if (cleaned.includes("cristina village 2") || cleaned.includes("cristina 2")) return "Cristina Village 2";
  if (cleaned.includes("cristina")) return "Cristina Village";
  if (cleaned.includes("phase iii") || cleaned.includes("phase 3")) return "Moonwalk Village Phase III";
  if (cleaned.includes("phase ii") || cleaned.includes("phase 2")) return "Moonwalk Village Phase II";
  if (cleaned.includes("phase i") || cleaned.includes("phase 1")) return "Moonwalk Village Phase 1";
  if (cleaned.includes("multinational")) return "Multinational Village";
  if (cleaned.includes("romvi")) return "Romvi Subdivision";
  if (cleaned.includes("san agustin")) return "San Agustin Village";
  if (cleaned.includes("scarlet")) return "Scarlet Homes";
  if (cleaned.includes("sherwood")) return "Sherwood Heights";
  if (
    cleaned.includes("st. francis") ||
    cleaned.includes("st francis") ||
    cleaned.includes("st, francis")
  ) {
    return "St. Francis Subdivision";
  }
  if (cleaned.includes("moonwalk proper") || cleaned.includes("moonwalk core")) {
    return "Moonwalk Village Phase 1";
  }
  return "";
}

function centroidForSector(raw) {
  const normalized = normalizeSector(raw);
  if (!normalized) return null;
  const found = SECTOR_CENTROIDS.find((s) => s.sector === normalized);
  return found ? { lat: found.lat, lng: found.lng } : null;
}

function haversineMeters(lat1, lng1, lat2, lng2) {
  const toRad = (deg) => (deg * Math.PI) / 180;
  const R = 6371000;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) *
      Math.cos(toRad(lat2)) *
      Math.sin(dLng / 2) *
      Math.sin(dLng / 2);
  return 2 * R * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function resolveBroadcastTargetMode(b) {
  const raw = typeof b.targetMode === "string" ? b.targetMode.trim().toLowerCase() : "";
  if (raw === "all" || raw === "sectors" || raw === "radius") return raw;
  if (Array.isArray(b.targetSectors) && b.targetSectors.some((s) => typeof s === "string" && s.trim())) {
    return "sectors";
  }
  if (
    typeof b.targetLat === "number" &&
    typeof b.targetLng === "number" &&
    typeof b.radiusMeters === "number"
  ) {
    return "radius";
  }
  const legacy = cleanText(b.sector || b.targetSector, 120);
  if (legacy && !legacy.toLowerCase().includes("all")) {
    return "sectors";
  }
  return "all";
}

function resolveBroadcastTargetSectors(b) {
  const out = [];
  const seen = new Set();
  const add = (val) => {
    const norm = normalizeSector(val);
    if (!norm) return;
    const key = norm.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      out.push(norm);
    }
  };
  if (Array.isArray(b.targetSectors)) {
    for (const item of b.targetSectors) add(String(item || ""));
  }
  if (out.length === 0) {
    const legacy = cleanText(b.sector || b.targetSector, 120);
    if (legacy && !legacy.toLowerCase().includes("all") && !legacy.includes(",")) {
      add(legacy);
    }
  }
  return out;
}

exports.pushOnBroadcast = functions
  .region(REGION)
  .firestore.document("broadcasts/{broadcastId}")
  .onCreate(async (snap, context) => {
    const b = snap.data() || {};
    if (b.isActive === false) return null;

    const targetMode = resolveBroadcastTargetMode(b);
    const coverageLabel =
      cleanText(b.sector, 100) ||
      cleanText(b.targetSector, 100) ||
      "All Barangay Moonwalk";
    const title = `🚨 ${cleanText(b.title, 120) || "Emergency Alert"}`;
    const details = [cleanText(b.alertType, 60), coverageLabel]
      .filter((v) => v)
      .join(" • ");
    const message =
      cleanText(b.message, 400) ||
      "Immediate safety precautions advised by authorities.";
    const body = details ? `[${details}] ${message}` : message;

    const baseNotification = { title, body };
    const baseData = {
      origin: "resq_functions",
      type: "siren",
      broadcastId: context.params.broadcastId,
      targetMode,
    };
    const baseAndroid = {
      priority: "high",
      notification: {
        channelId: ANDROID_CHANNEL_ID,
        sound: "resq_alert",
        defaultVibrateTimings: true,
      },
    };
    const baseApns = {
      payload: { aps: { sound: "resq_alert.wav" } },
    };

    if (targetMode === "all") {
      await admin.messaging().send({
        topic: EMERGENCY_TOPIC,
        notification: baseNotification,
        data: baseData,
        android: baseAndroid,
        apns: baseApns,
      });
      functions.logger.info("Siren pushed to all residents topic", context.params.broadcastId);
      return null;
    }

    const targetSectors = targetMode === "sectors" ? resolveBroadcastTargetSectors(b) : [];
    const targetSectorSet = new Set(targetSectors.map((s) => s.toLowerCase()));
    const targetCentroids = targetSectors
      .map((s) => centroidForSector(s))
      .filter((c) => c !== null);

    const targetLat = typeof b.targetLat === "number" ? b.targetLat : null;
    const targetLng = typeof b.targetLng === "number" ? b.targetLng : null;
    const radiusMeters =
      typeof b.radiusMeters === "number" && b.radiusMeters > 0 ? b.radiusMeters : 500;

    // Fail-safe to global topic if targeted parameters are incomplete.
    if (
      (targetMode === "sectors" && targetSectors.length === 0) ||
      (targetMode === "radius" && (targetLat === null || targetLng === null))
    ) {
      await admin.messaging().send({
        topic: EMERGENCY_TOPIC,
        notification: baseNotification,
        data: baseData,
        android: baseAndroid,
        apns: baseApns,
      });
      functions.logger.warn(
        "Incomplete targeted broadcast parameters; fell back to topic",
        context.params.broadcastId,
      );
      return null;
    }

    const residentsSnap = await db.collection("users").where("role", "==", "resident").get();
    const tokenSet = new Set();
    let matchedUsers = 0;

    residentsSnap.forEach((doc) => {
      const u = doc.data() || {};
      if (u.isActive === false) return;
      const tokens = Array.isArray(u.fcmTokens) ? u.fcmTokens : [];
      if (tokens.length === 0) return;

      const lastLat = typeof u.lastLat === "number" ? u.lastLat : null;
      const lastLng = typeof u.lastLng === "number" ? u.lastLng : null;
      const hasCoords = lastLat !== null && lastLng !== null && (lastLat !== 0 || lastLng !== 0);
      const userArea = normalizeSector(u.barangayArea || u.address || "");

      let matches = false;
      if (targetMode === "sectors") {
        if (userArea && targetSectorSet.has(userArea.toLowerCase())) {
          matches = true;
        } else if (hasCoords) {
          matches = targetCentroids.some(
            (c) => haversineMeters(lastLat, lastLng, c.lat, c.lng) <= DEFAULT_VILLAGE_RADIUS_METERS,
          );
        } else if (!userArea) {
          matches = true;
        }
      } else {
        // radius mode
        if (hasCoords) {
          matches = haversineMeters(lastLat, lastLng, targetLat, targetLng) <= radiusMeters;
        } else {
          const userCentroid = centroidForSector(userArea);
          if (userCentroid) {
            matches =
              haversineMeters(userCentroid.lat, userCentroid.lng, targetLat, targetLng) <=
              radiusMeters + REGISTERED_RADIUS_TOLERANCE_METERS;
          } else {
            matches = true;
          }
        }
      }

      if (matches) {
        matchedUsers += 1;
        for (const t of tokens) {
          if (typeof t === "string" && t.trim()) tokenSet.add(t.trim());
        }
      }
    });

    const allTokens = Array.from(tokenSet);
    if (allTokens.length === 0) {
      functions.logger.info(
        "Targeted siren matched 0 resident tokens",
        context.params.broadcastId,
        targetMode,
      );
      return null;
    }

    let successCount = 0;
    let failureCount = 0;
    for (let i = 0; i < allTokens.length; i += 500) {
      const chunk = allTokens.slice(i, i + 500);
      const resp = await admin.messaging().sendEachForMulticast({
        tokens: chunk,
        notification: baseNotification,
        data: baseData,
        android: baseAndroid,
        apns: baseApns,
      });
      successCount += resp.successCount;
      failureCount += resp.failureCount;
    }

    functions.logger.info("Targeted siren pushed", {
      broadcastId: context.params.broadcastId,
      targetMode,
      matchedUsers,
      tokenCount: allTokens.length,
      successCount,
      failureCount,
    });
    return null;
  });

// ───────────────────────────────────────────────────────────────────
// 3. Personal notification → push to that resident's phones
// ───────────────────────────────────────────────────────────────────

const SHARED_OR_DESK = new Set(["all_residents", "broadcast", "admin"]);

exports.pushOnNotification = functions
  .region(REGION)
  .firestore.document("notifications/{notifId}")
  .onCreate(async (snap) => {
    const n = snap.data() || {};
    const recipientId = n.recipientId;
    // Shared alerts are covered by pushOnBroadcast; the admin desk is a web page.
    if (!recipientId || SHARED_OR_DESK.has(recipientId)) return null;

    const userRef = db.collection("users").doc(recipientId);
    const userSnap = await userRef.get();
    const tokens = (userSnap.exists && userSnap.get("fcmTokens")) || [];
    if (!Array.isArray(tokens) || tokens.length === 0) return null;

    const response = await admin.messaging().sendEachForMulticast({
      tokens: tokens.slice(0, 500),
      notification: {
        title: cleanText(n.title, 120) || "ResQ Update",
        body: cleanText(n.message, 400),
      },
      data: {
        origin: "resq_functions",
        type: String(n.type || "general"),
        incidentId: String(n.incidentId || ""),
      },
      android: {
        priority: "high",
        notification: { channelId: ANDROID_CHANNEL_ID, sound: "resq_alert" },
      },
    });

    // Remove tokens from uninstalled apps / logged-out phones.
    const deadTokens = [];
    response.responses.forEach((r, i) => {
      const code = r.error?.code || "";
      if (
        code === "messaging/registration-token-not-registered" ||
        code === "messaging/invalid-registration-token"
      ) {
        deadTokens.push(tokens[i]);
      }
    });
    if (deadTokens.length > 0) {
      await userRef.update({
        fcmTokens: admin.firestore.FieldValue.arrayRemove(...deadTokens),
      });
    }
    return null;
  });
