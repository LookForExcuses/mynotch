const ALLOWED_EVENTS = new Set([
  "pageview",
  "download",
  "cli_install",
  "app_install",
  "app_launch"
]);

const DEFAULT_ZIP = "https://github.com/LookForExcuses/mynotch/releases/latest/download/MyNotch.zip";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Cache-Control": "no-store"
};

function cleanStr(val, maxLen = 64) {
  if (typeof val !== "string") return "";
  return val.trim().slice(0, maxLen);
}

function cleanReferrerHost(raw) {
  const s = cleanStr(raw, 256);
  if (!s) return "";
  try {
    const u = s.includes("://") ? new URL(s) : new URL(`https://${s}`);
    return cleanStr(u.hostname.replace(/^www\./, ""), 80);
  } catch {
    return cleanStr(s.replace(/^www\./, ""), 80);
  }
}

function detectOS(ua, explicitOS) {
  const clean = cleanStr(explicitOS, 48);
  if (clean) return clean;
  const u = (ua || "").toLowerCase();
  if (u.includes("mac os x") || u.includes("macintosh") || u.includes("mynotch")) return "macOS";
  if (u.includes("iphone") || u.includes("ipad")) return "iOS";
  if (u.includes("android")) return "Android";
  if (u.includes("windows")) return "Windows";
  if (u.includes("linux")) return "Linux";
  if (u.includes("curl/")) return "curl (CLI)";
  return "Other";
}

async function computeVisitorHash(day, request) {
  const forwarded = request.headers.get("x-forwarded-for") || "";
  const ip = forwarded.split(",")[0].trim() || request.headers.get("cf-connecting-ip") || "anon";
  const ua = request.headers.get("user-agent") || "ua";
  const input = new TextEncoder().encode(`mynotch-v1|${day}|${ip}|${ua}`);
  const buf = await crypto.subtle.digest("SHA-256", input);
  const bytes = new Uint8Array(buf);
  let hex = "";
  for (let i = 0; i < 8; i++) {
    hex += bytes[i].toString(16).padStart(2, "0");
  }
  return hex;
}

function detectCountry(request) {
  const c =
    request.headers.get("x-vercel-ip-country") ||
    request.headers.get("cf-ipcountry") ||
    "";
  return cleanStr(c.toUpperCase(), 8);
}

async function recordEvent(env, payload) {
  const {
    ts,
    day,
    eventType,
    source,
    visitorHash,
    installId,
    appVersion,
    chip,
    osVersion,
    country,
    referrer
  } = payload;

  const statements = [
    env.DB.prepare(
      `INSERT INTO events (
        ts, day, event_type, source, visitor_hash, install_id,
        app_version, chip, os_version, country, referrer
      ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)`
    ).bind(
      ts,
      day,
      eventType,
      source,
      visitorHash,
      installId,
      appVersion,
      chip,
      osVersion,
      country,
      referrer
    )
  ];

  if (
    installId.length >= 8 &&
    (eventType === "app_install" || eventType === "app_launch" || eventType === "cli_install")
  ) {
    statements.push(
      env.DB.prepare(
        `INSERT INTO installations (
          install_id, first_seen, last_seen, app_version, chip, os_version, country, launch_count
        ) VALUES (?1, ?2, ?2, ?3, ?4, ?5, ?6, 1)
        ON CONFLICT(install_id) DO UPDATE SET
          last_seen = excluded.last_seen,
          app_version = CASE WHEN excluded.app_version != '' THEN excluded.app_version ELSE installations.app_version END,
          chip = CASE WHEN excluded.chip != '' THEN excluded.chip ELSE installations.chip END,
          os_version = CASE WHEN excluded.os_version != '' THEN excluded.os_version ELSE installations.os_version END,
          country = CASE WHEN excluded.country != '' THEN excluded.country ELSE installations.country END,
          launch_count = installations.launch_count + 1`
      ).bind(installId, ts, appVersion, chip, osVersion, country)
    );
  }

  await env.DB.batch(statements);
}

async function queryStats(env) {
  const now = new Date();
  const iso24h = new Date(now.getTime() - 24 * 3600 * 1000).toISOString();
  const iso7d = new Date(now.getTime() - 7 * 24 * 3600 * 1000).toISOString();
  const iso30d = new Date(now.getTime() - 30 * 24 * 3600 * 1000).toISOString();
  const day14d = new Date(now.getTime() - 13 * 24 * 3600 * 1000).toISOString().slice(0, 10);

  const [
    eventRollup,
    installRollup,
    bySource,
    dailyRows,
    byVersion,
    byChip,
    byCountry,
    byReferrer
  ] = await env.DB.batch([
    env.DB.prepare(
      `SELECT
        SUM(CASE WHEN event_type = 'pageview' THEN 1 ELSE 0 END) AS pageviews,
        COUNT(DISTINCT CASE WHEN event_type = 'pageview' THEN visitor_hash END) AS unique_visitors,
        SUM(CASE WHEN event_type = 'download' THEN 1 ELSE 0 END) AS downloads,
        COUNT(DISTINCT CASE WHEN event_type = 'download' THEN visitor_hash END) AS unique_downloaders,
        SUM(CASE WHEN event_type = 'cli_install' THEN 1 ELSE 0 END) AS cli_installs,
        SUM(CASE WHEN event_type = 'app_install' THEN 1 ELSE 0 END) AS app_install_events,
        SUM(CASE WHEN event_type IN ('app_install', 'app_launch') THEN 1 ELSE 0 END) AS app_launches
      FROM events`
    ),
    env.DB.prepare(
      `SELECT
        COUNT(*) AS unique_mac_installs,
        SUM(CASE WHEN last_seen >= ?1 THEN 1 ELSE 0 END) AS active_macs_24h,
        SUM(CASE WHEN last_seen >= ?2 THEN 1 ELSE 0 END) AS active_macs_7d,
        SUM(CASE WHEN last_seen >= ?3 THEN 1 ELSE 0 END) AS active_macs_30d
      FROM installations`
    ).bind(iso24h, iso7d, iso30d),
    env.DB.prepare(
      `SELECT
        CASE WHEN source = '' THEN 'direct' ELSE source END AS source,
        COUNT(*) AS count,
        COUNT(DISTINCT visitor_hash) AS uniques
      FROM events
      WHERE event_type = 'download'
      GROUP BY 1
      ORDER BY count DESC`
    ),
    env.DB.prepare(
      `SELECT
        day,
        SUM(CASE WHEN event_type = 'pageview' THEN 1 ELSE 0 END) AS pageviews,
        COUNT(DISTINCT CASE WHEN event_type = 'pageview' THEN visitor_hash END) AS unique_visitors,
        SUM(CASE WHEN event_type = 'download' THEN 1 ELSE 0 END) AS downloads,
        SUM(CASE WHEN event_type = 'cli_install' THEN 1 ELSE 0 END) AS cli_installs,
        SUM(CASE WHEN event_type = 'app_install' THEN 1 ELSE 0 END) AS app_installs,
        SUM(CASE WHEN event_type IN ('app_install', 'app_launch') THEN 1 ELSE 0 END) AS app_launches
      FROM events
      WHERE day >= ?1
      GROUP BY day
      ORDER BY day DESC`
    ).bind(day14d),
    env.DB.prepare(
      `SELECT
        CASE WHEN app_version = '' THEN 'unknown' ELSE app_version END AS app_version,
        COUNT(*) AS macs,
        SUM(launch_count) AS launches
      FROM installations
      GROUP BY 1
      ORDER BY macs DESC, app_version DESC
      LIMIT 15`
    ),
    env.DB.prepare(
      `SELECT
        CASE WHEN chip = '' THEN 'Apple Silicon' ELSE chip END AS chip,
        COUNT(*) AS macs
      FROM installations
      GROUP BY 1
      ORDER BY macs DESC
      LIMIT 15`
    ),
    env.DB.prepare(
      `SELECT
        CASE WHEN country = '' THEN 'XX' ELSE country END AS country,
        COUNT(*) AS events,
        COUNT(DISTINCT visitor_hash) AS uniques
      FROM events
      GROUP BY 1
      ORDER BY uniques DESC, events DESC
      LIMIT 15`
    ),
    env.DB.prepare(
      `SELECT
        CASE WHEN referrer = '' THEN '(direct)' ELSE referrer END AS referrer,
        COUNT(*) AS pageviews,
        COUNT(DISTINCT visitor_hash) AS uniques
      FROM events
      WHERE event_type = 'pageview'
      GROUP BY 1
      ORDER BY pageviews DESC
      LIMIT 15`
    )
  ]);

  const ev = (eventRollup.results && eventRollup.results[0]) || {};
  const inst = (installRollup.results && installRollup.results[0]) || {};

  return {
    generated_at: now.toISOString(),
    totals: {
      pageviews: Number(ev.pageviews || 0),
      unique_visitors: Number(ev.unique_visitors || 0),
      downloads: Number(ev.downloads || 0),
      unique_downloaders: Number(ev.unique_downloaders || 0),
      cli_installs: Number(ev.cli_installs || 0),
      app_install_events: Number(ev.app_install_events || 0),
      unique_mac_installs: Number(inst.unique_mac_installs || 0),
      active_macs_24h: Number(inst.active_macs_24h || 0),
      active_macs_7d: Number(inst.active_macs_7d || 0),
      active_macs_30d: Number(inst.active_macs_30d || 0),
      app_launches: Number(ev.app_launches || 0)
    },
    downloads_by_source: bySource.results || [],
    daily_funnel: dailyRows.results || [],
    installs_by_version: byVersion.results || [],
    installs_by_chip: byChip.results || [],
    top_countries: byCountry.results || [],
    top_referrers: byReferrer.results || []
  };
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/^\/api(?=\/)/, "");

    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    try {
      const now = new Date();
      const ts = now.toISOString();
      const day = ts.slice(0, 10);

      // 1. Учёт скачивания MyNotch.zip + мгновенный 302 редирект на GitHub Releases
      if (path === "/download" && (request.method === "GET" || request.method === "HEAD")) {
        const src = cleanStr(url.searchParams.get("src") || "web", 32);
        const ver = cleanStr(url.searchParams.get("v") || "", 24);
        const ua = request.headers.get("user-agent") || "";
        const country = detectCountry(request);
        const referrer = cleanReferrerHost(request.headers.get("referer") || "");
        const targetZip = env.GITHUB_LATEST_ZIP || DEFAULT_ZIP;

        if (request.method === "GET") {
          ctx.waitUntil(
            (async () => {
              const visitorHash = await computeVisitorHash(day, request);
              await recordEvent(env, {
                ts,
                day,
                eventType: "download",
                source: src,
                visitorHash,
                installId: "",
                appVersion: ver,
                chip: "",
                osVersion: detectOS(ua, ""),
                country,
                referrer
              });
              console.log(JSON.stringify({ message: "download_redirect", source: src, country }));
            })().catch((err) => {
              console.error(JSON.stringify({ message: "download_log_failed", error: String(err) }));
            })
          );
        }

        return new Response(null, {
          status: 302,
          headers: {
            ...CORS_HEADERS,
            Location: targetZip
          }
        });
      }

      // 2. Приём событий входов на сайт (pageview) и реальных установок / запусков на Mac
      if (path === "/telemetry" && request.method === "POST") {
        const contentLen = Number(request.headers.get("content-length") || "0");
        if (contentLen > 4096) {
          return Response.json({ ok: false, error: "payload_too_large" }, { status: 413, headers: CORS_HEADERS });
        }

        let body = {};
        const rawText = await request.text();
        if (rawText.length > 4096) {
          return Response.json({ ok: false, error: "payload_too_large" }, { status: 413, headers: CORS_HEADERS });
        }
        if (rawText) {
          body = JSON.parse(rawText);
        }

        const eventType = cleanStr(body.event || "", 24);
        if (!ALLOWED_EVENTS.has(eventType)) {
          return Response.json({ ok: false, error: "invalid_event" }, { status: 400, headers: CORS_HEADERS });
        }

        const ua = request.headers.get("user-agent") || "";
        const visitorHash = await computeVisitorHash(day, request);
        const payload = {
          ts,
          day,
          eventType,
          source: cleanStr(body.source || "", 32),
          visitorHash,
          installId: cleanStr(body.install_id || "", 64),
          appVersion: cleanStr(body.version || "", 24),
          chip: cleanStr(body.chip || "", 48),
          osVersion: detectOS(ua, body.os || ""),
          country: detectCountry(request),
          referrer: cleanReferrerHost(body.referrer || request.headers.get("referer") || "")
        };

        await recordEvent(env, payload);
        console.log(JSON.stringify({ message: "telemetry_recorded", event: eventType, source: payload.source }));
        return Response.json({ ok: true }, { status: 200, headers: CORS_HEADERS });
      }

      // 3. Сводная статистика воронки (входы -> скачивания -> установки и активные Mac)
      if (path === "/stats" && request.method === "GET") {
        const stats = await queryStats(env);
        return Response.json(stats, { status: 200, headers: CORS_HEADERS });
      }

      if (path === "/health" || path === "/") {
        return Response.json({ ok: true, service: "mynotch-telemetry" }, { status: 200, headers: CORS_HEADERS });
      }

      return Response.json({ ok: false, error: "not_found" }, { status: 404, headers: CORS_HEADERS });
    } catch (e) {
      console.error(JSON.stringify({ message: "worker_error", path, error: e instanceof Error ? e.message : String(e) }));
      return Response.json({ ok: false, error: "internal_error" }, { status: 500, headers: CORS_HEADERS });
    }
  }
};
