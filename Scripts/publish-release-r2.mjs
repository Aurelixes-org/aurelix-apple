import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import assert from "node:assert/strict";

const DEFAULT_PUBLIC_BASE = "https://releases.aurelixes.com";
const DEFAULT_PREFIX = "macos";
const DEFAULT_KEEP = 10;
const DEFAULT_MIN_MACOS_VERSION = "13.0";

const UPLOAD_EXTENSIONS = new Set([".dmg", ".zip", ".sha256"]);

// PKCS#8 DER prefix for a 32-byte raw Ed25519 private seed (RFC 8410).
const ED25519_PKCS8_PREFIX = Buffer.from(
  "302e020100300506032b657004220420",
  "hex",
);

function sha256Hex(data) {
  return crypto.createHash("sha256").update(data).digest("hex");
}

function hmac(key, data) {
  return crypto.createHmac("sha256", key).update(data).digest();
}

function encodeRfc3986(str) {
  return encodeURIComponent(str).replace(
    /[!'()*]/g,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

function encodeS3Path(key) {
  return key
    .split("/")
    .map((seg) => encodeRfc3986(seg))
    .join("/");
}

function escapeXml(str) {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}

function decodeXml(str) {
  return str
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'");
}

function escapeCdata(str) {
  return String(str).replace(/]]>/g, "]]]]><![CDATA[>");
}

export function renderReleaseNotesHtml({ version, notesText = "" }) {
  const cleanVersion = String(version || "").replace(/^v/i, "");
  const lines = String(notesText || "")
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
    .map((line) => line.replace(/^[-*•]\s+/, "").trim())
    .filter(Boolean);

  const items =
    lines.length > 0 ? lines : ["Bug fixes and stability improvements."];
  const listHtml = items
    .map((item) => `      <li>${escapeXml(item)}</li>`)
    .join("\n");

  return `<style>
  :root { color-scheme: light dark; }
  body {
    margin: 0;
    padding: 14px 16px;
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
    font-size: 13px;
    line-height: 1.55;
    color: #1d1d1f;
  }
  h3 {
    margin: 0 0 10px;
    font-size: 14px;
    font-weight: 600;
  }
  ul {
    margin: 0;
    padding-left: 18px;
  }
  li {
    margin: 4px 0;
  }
  @media (prefers-color-scheme: dark) {
    body { color: #f5f5f7; }
  }
</style>
<h3>What&apos;s New in Aurelix ${escapeXml(cleanVersion)}</h3>
<ul>
${listHtml}
</ul>`;
}

export function parseSemver(tag) {
  const clean = tag.replace(/^v/i, "");
  const match = clean.match(/^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?$/);
  if (!match) return null;
  return {
    major: Number(match[1]),
    minor: Number(match[2]),
    patch: Number(match[3]),
    pre: match[4] ?? null,
    raw: tag,
  };
}

export function compareSemverDesc(a, b) {
  const pa = parseSemver(a);
  const pb = parseSemver(b);
  if (!pa && !pb) return b.localeCompare(a);
  if (!pa) return 1;
  if (!pb) return -1;
  if (pa.major !== pb.major) return pb.major - pa.major;
  if (pa.minor !== pb.minor) return pb.minor - pa.minor;
  if (pa.patch !== pb.patch) return pb.patch - pa.patch;
  if (pa.pre === pb.pre) return 0;
  if (pa.pre === null) return -1; // stable > prerelease
  if (pb.pre === null) return 1;
  return pb.pre.localeCompare(pa.pre);
}

export function selectVersionsToPrune(keys, prefix, keep = DEFAULT_KEEP) {
  const versionPrefix = `${prefix.replace(/\/+$/, "")}/`;
  const byVersion = new Map();
  for (const key of keys) {
    if (!key.startsWith(versionPrefix)) continue;
    const rest = key.slice(versionPrefix.length);
    const slash = rest.indexOf("/");
    if (slash <= 0) continue;
    const folder = rest.slice(0, slash);
    if (!parseSemver(folder)) continue;
    if (!byVersion.has(folder)) byVersion.set(folder, []);
    byVersion.get(folder).push(key);
  }
  const sortedVersions = [...byVersion.keys()].sort(compareSemverDesc);
  const keptVersions = sortedVersions.slice(0, keep);
  const prunedVersions = sortedVersions.slice(keep);
  const keysToDelete = prunedVersions.flatMap((v) => byVersion.get(v) ?? []);
  return { keptVersions, prunedVersions, keysToDelete };
}

/**
 * Loads a Sparkle 2 Ed25519 private key from either:
 *  - PKCS#8 PEM (`-----BEGIN PRIVATE KEY-----`)
 *  - Sparkle base64 32-byte raw seed (output of `generate_keys -x`)
 *  - Sparkle base64 64-byte seed+pubkey blob
 */
export function loadEd25519PrivateKey(rawKey) {
  const trimmed = rawKey.trim();
  if (trimmed.includes("BEGIN PRIVATE KEY")) {
    return crypto.createPrivateKey({ key: trimmed, format: "pem" });
  }
  const compact = trimmed.replace(/\s+/g, "");
  const buf = Buffer.from(compact, "base64");
  if (buf.length === 32 || buf.length === 64) {
    const seed = buf.subarray(0, 32);
    const pkcs8Der = Buffer.concat([ED25519_PKCS8_PREFIX, seed]);
    return crypto.createPrivateKey({
      key: pkcs8Der,
      format: "der",
      type: "pkcs8",
    });
  }
  throw new Error(
    `Unsupported SPARKLE_PRIVATE_ED_KEY format (decoded ${buf.length} bytes; expected 32/64-byte base64 seed or PKCS#8 PEM).`,
  );
}

export function signSparkleArchive(data, rawPrivateKey) {
  const privateKey = loadEd25519PrivateKey(rawPrivateKey);
  return crypto.sign(null, data, privateKey).toString("base64");
}

/**
 * Picks the primary Sparkle update archive (prefers `.zip` for fast extraction,
 * falls back to `.dmg` if no `.zip` is present).
 */
export function selectSparkleArchive(files) {
  const zips = files.filter((f) => f.name.toLowerCase().endsWith(".zip"));
  if (zips.length > 0) return zips[0];
  const dmgs = files.filter((f) => f.name.toLowerCase().endsWith(".dmg"));
  if (dmgs.length > 0) return dmgs[0];
  return null;
}

export function buildLatestManifest({
  version,
  build,
  publishedAt,
  minimumSystemVersion = DEFAULT_MIN_MACOS_VERSION,
  notes = "",
  publicBaseUrl,
  prefix,
  files,
}) {
  const cleanVersion = String(version).replace(/^v/i, "");
  const numericBuild = Number(build);
  const cleanBuild =
    Number.isInteger(numericBuild) && numericBuild > 0
      ? numericBuild
      : String(build || cleanVersion);
  const base = publicBaseUrl.replace(/\/+$/, "");
  const cleanPrefix = prefix.replace(/^\/+|\/+$/g, "");
  const isoDate = publishedAt
    ? new Date(publishedAt).toISOString()
    : new Date().toISOString();

  const dmg = files.find((f) => f.name.toLowerCase().endsWith(".dmg"));
  const zip = files.find((f) => f.name.toLowerCase().endsWith(".zip"));
  const artifacts = {};
  for (const [key, file] of [
    ["dmg", dmg],
    ["zip", zip],
  ]) {
    if (!file) continue;
    const normalizedSha256 = String(file.sha256 || "").trim().toLowerCase();
    const entry = {
      url: `${base}/${cleanPrefix}/v${cleanVersion}/${encodeRfc3986(file.name)}`,
      size: Number(file.size),
    };
    if (/^[0-9a-f]{64}$/.test(normalizedSha256)) {
      entry.sha256 = normalizedSha256;
    }
    artifacts[key] = entry;
  }

  return {
    version: cleanVersion,
    build: cleanBuild,
    publishedAt: isoDate,
    minimumSystemVersion,
    notes: String(notes || "").trim(),
    artifacts,
  };
}

export function buildAppcastXml({
  version,
  build,
  pubDate,
  publicBaseUrl,
  prefix,
  archiveName,
  archiveLength,
  archiveSha256,
  edSignature,
  minimumSystemVersion = DEFAULT_MIN_MACOS_VERSION,
  releaseNotesUrl,
  releaseNotesHtml,
}) {
  const cleanVersion = version.replace(/^v/i, "");
  const cleanBuild = String(build || cleanVersion);
  const base = publicBaseUrl.replace(/\/+$/, "");
  const cleanPrefix = prefix.replace(/^\/+|\/+$/g, "");
  const downloadUrl = `${base}/${cleanPrefix}/v${cleanVersion}/${encodeRfc3986(archiveName)}`;
  const rfc2822Date = pubDate
    ? new Date(pubDate).toUTCString()
    : new Date().toUTCString();

  const enclosureAttrs = [
    `url="${escapeXml(downloadUrl)}"`,
    `length="${Number(archiveLength)}"`,
    `type="application/octet-stream"`,
  ];
  const normalizedSha256 = String(archiveSha256 || "").trim().toLowerCase();
  if (/^[0-9a-f]{64}$/.test(normalizedSha256)) {
    enclosureAttrs.push(`sha256="${escapeXml(normalizedSha256)}"`);
  }
  if (edSignature && edSignature.trim()) {
    enclosureAttrs.push(`sparkle:edSignature="${escapeXml(edSignature.trim())}"`);
  }

  let notesBlock = "";
  if (releaseNotesHtml && releaseNotesHtml.trim()) {
    notesBlock = `      <description><![CDATA[${escapeCdata(releaseNotesHtml.trim())}]]></description>\n`;
  } else if (releaseNotesUrl && releaseNotesUrl.trim()) {
    notesBlock = `      <sparkle:releaseNotesLink>${escapeXml(releaseNotesUrl.trim())}</sparkle:releaseNotesLink>\n`;
  }

  return `<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Aurelix for macOS</title>
    <link>${escapeXml(`${base}/${cleanPrefix}/appcast.xml`)}</link>
    <description>Official updates for Aurelix for macOS.</description>
    <language>en</language>
    <item>
      <title>Aurelix ${escapeXml(cleanVersion)}</title>
      <pubDate>${escapeXml(rfc2822Date)}</pubDate>
      <sparkle:version>${escapeXml(cleanBuild)}</sparkle:version>
      <sparkle:shortVersionString>${escapeXml(cleanVersion)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${escapeXml(minimumSystemVersion)}</sparkle:minimumSystemVersion>
${notesBlock}      <enclosure ${enclosureAttrs.join(" ")} />
    </item>
  </channel>
</rss>
`;
}

class R2Client {
  constructor({ accountId, bucket, accessKeyId, secretAccessKey }) {
    this.host = `${accountId}.r2.cloudflarestorage.com`;
    this.bucket = bucket;
    this.accessKeyId = accessKeyId;
    this.secretAccessKey = secretAccessKey;
    this.region = "auto";
    this.service = "s3";
  }

  async request({
    method,
    pathKey = "",
    query = {},
    body = Buffer.alloc(0),
    headers = {},
  }) {
    const now = new Date();
    const amzDate = now.toISOString().replace(/[:-]|\.\d{3}/g, "");
    const dateStamp = amzDate.slice(0, 8);
    const payloadHash = sha256Hex(body);

    const canonicalUri = pathKey
      ? `/${encodeRfc3986(this.bucket)}/${encodeS3Path(pathKey)}`
      : `/${encodeRfc3986(this.bucket)}`;

    const canonicalQuery = Object.keys(query)
      .sort()
      .map((k) => `${encodeRfc3986(k)}=${encodeRfc3986(String(query[k]))}`)
      .join("&");

    const allHeaders = {
      host: this.host,
      "x-amz-content-sha256": payloadHash,
      "x-amz-date": amzDate,
      ...Object.fromEntries(
        Object.entries(headers).map(([k, v]) => [k.toLowerCase(), String(v)]),
      ),
    };

    const sortedKeys = Object.keys(allHeaders).sort();
    const canonicalHeaders = sortedKeys
      .map((k) => `${k}:${allHeaders[k].trim()}\n`)
      .join("");
    const signedHeaders = sortedKeys.join(";");

    const canonicalRequest = [
      method,
      canonicalUri,
      canonicalQuery,
      canonicalHeaders,
      signedHeaders,
      payloadHash,
    ].join("\n");

    const scope = `${dateStamp}/${this.region}/${this.service}/aws4_request`;
    const stringToSign = [
      "AWS4-HMAC-SHA256",
      amzDate,
      scope,
      sha256Hex(canonicalRequest),
    ].join("\n");

    const kDate = hmac(`AWS4${this.secretAccessKey}`, dateStamp);
    const kRegion = hmac(kDate, this.region);
    const kService = hmac(kRegion, this.service);
    const kSigning = hmac(kService, "aws4_request");
    const signature = crypto
      .createHmac("sha256", kSigning)
      .update(stringToSign)
      .digest("hex");

    const authorization = `AWS4-HMAC-SHA256 Credential=${this.accessKeyId}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`;
    const url = `https://${this.host}${canonicalUri}${canonicalQuery ? `?${canonicalQuery}` : ""}`;

    const fetchHeaders = { ...allHeaders, authorization };
    delete fetchHeaders.host;

    const res = await fetch(url, {
      method,
      headers: fetchHeaders,
      body:
        method === "GET" || method === "HEAD" || method === "DELETE"
          ? undefined
          : body,
    });
    const text = await res.text();
    if (!res.ok) {
      throw new Error(
        `R2 ${method} ${canonicalUri} failed (${res.status}): ${text}`,
      );
    }
    return text;
  }

  async putObject(key, body, contentType, cacheControl) {
    await this.request({
      method: "PUT",
      pathKey: key,
      body,
      headers: {
        "content-type": contentType,
        "cache-control": cacheControl,
      },
    });
  }

  async deleteObject(key) {
    await this.request({ method: "DELETE", pathKey: key });
  }

  async listKeys(prefix) {
    const keys = [];
    let continuationToken = null;
    while (true) {
      const query = { "list-type": "2", prefix };
      if (continuationToken) query["continuation-token"] = continuationToken;
      const xml = await this.request({ method: "GET", query });
      for (const match of xml.matchAll(/<Key>([^<]+)<\/Key>/g)) {
        keys.push(decodeXml(match[1]));
      }
      const next = xml.match(
        /<NextContinuationToken>([^<]+)<\/NextContinuationToken>/,
      );
      if (!next) break;
      continuationToken = decodeXml(next[1]);
    }
    return keys;
  }
}

function collectFiles(dir) {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...collectFiles(full));
    } else if (entry.isFile()) {
      const ext = path.extname(entry.name).toLowerCase();
      if (UPLOAD_EXTENSIONS.has(ext)) {
        const stat = fs.statSync(full);
        out.push({
          name: entry.name,
          fullPath: full,
          size: stat.size,
        });
      }
    }
  }
  return out;
}

function contentTypeFor(filename) {
  const lower = filename.toLowerCase();
  if (lower.endsWith(".xml")) return "application/xml; charset=utf-8";
  if (lower.endsWith(".sha256")) return "text/plain; charset=utf-8";
  if (lower.endsWith(".dmg")) return "application/x-apple-diskimage";
  if (lower.endsWith(".zip")) return "application/zip";
  return "application/octet-stream";
}

function runSelfTest() {
  // 1. SemVer retention pruning (keep latest 10, preserve macos/appcast.xml & macos/latest.json)
  const versions = Array.from({ length: 12 }, (_, i) => `v0.1.${i}`);
  const keys = [
    "macos/appcast.xml",
    "macos/latest.json",
    ...versions.flatMap((v) => [
      `macos/${v}/Aurelix-${v.slice(1)}-universal.dmg`,
      `macos/${v}/Aurelix-${v.slice(1)}-universal.zip`,
    ]),
  ];
  const { keptVersions, prunedVersions, keysToDelete } = selectVersionsToPrune(
    keys,
    "macos",
    10,
  );
  assert.equal(keptVersions.length, 10);
  assert.equal(keptVersions[0], "v0.1.11");
  assert.equal(keptVersions[9], "v0.1.2");
  assert.deepEqual(prunedVersions, ["v0.1.1", "v0.1.0"]);
  assert.equal(keysToDelete.length, 4);
  assert.ok(!keysToDelete.includes("macos/appcast.xml"));
  assert.ok(!keysToDelete.includes("macos/latest.json"));

  // 2. Ed25519 signing (raw 32-byte base64 Sparkle seed, 64-byte blob, and PEM)
  const { publicKey, privateKey } = crypto.generateKeyPairSync("ed25519");
  const pkcs8Der = privateKey.export({ format: "der", type: "pkcs8" });
  const rawSeed = pkcs8Der.subarray(pkcs8Der.length - 32);
  const rawSeedBase64 = rawSeed.toString("base64");
  const combined64Base64 = Buffer.concat([rawSeed, Buffer.alloc(32, 0x01)]).toString("base64");
  const pemKey = privateKey.export({ format: "pem", type: "pkcs8" }).toString();

  const samplePayload = Buffer.from("aurelix-macos-sparkle-archive-bytes");
  const sigFromSeed = signSparkleArchive(samplePayload, rawSeedBase64);
  const sigFrom64 = signSparkleArchive(samplePayload, combined64Base64);
  const sigFromPem = signSparkleArchive(samplePayload, pemKey);

  assert.equal(sigFromSeed, sigFrom64);
  assert.equal(sigFromSeed, sigFromPem);
  assert.equal(
    crypto.verify(null, samplePayload, publicKey, Buffer.from(sigFromSeed, "base64")),
    true,
  );

  // 3. Sparkle 2 appcast.xml generation & archive preference (.zip over .dmg)
  const chosen = selectSparkleArchive([
    { name: "Aurelix-0.2.0-universal.dmg", size: 2000 },
    { name: "Aurelix-0.2.0-universal.zip", size: 1500 },
  ]);
  assert.equal(chosen?.name, "Aurelix-0.2.0-universal.zip");

  const renderedNotes = renderReleaseNotesHtml({
    version: "v0.2.0",
    notesText: "- Fix proxy disconnect on session expiry & 401 retry\n- Handle ]]> safely",
  });
  assert.ok(renderedNotes.includes("What&apos;s New in Aurelix 0.2.0"));
  assert.ok(renderedNotes.includes("<li>Fix proxy disconnect on session expiry &amp; 401 retry</li>"));

  const fallbackNotes = renderReleaseNotesHtml({ version: "0.2.0", notesText: "" });
  assert.ok(fallbackNotes.includes("Bug fixes and stability improvements."));

  const sampleSha256 = sha256Hex(samplePayload);
  const xml = buildAppcastXml({
    version: "v0.2.0",
    build: 12,
    pubDate: "2026-12-21T00:00:00Z",
    publicBaseUrl: "https://releases.aurelixes.com",
    prefix: "macos",
    archiveName: "Aurelix-0.2.0-universal.zip",
    archiveLength: 12345678,
    archiveSha256: sampleSha256.toUpperCase(),
    edSignature: sigFromSeed,
    releaseNotesHtml: renderedNotes,
  });
  assert.ok(xml.includes("<sparkle:version>12</sparkle:version>"));
  assert.ok(xml.includes("<sparkle:shortVersionString>0.2.0</sparkle:shortVersionString>"));
  assert.ok(xml.includes("<sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>"));
  assert.ok(xml.includes("<description><![CDATA["));
  assert.ok(!xml.includes("<sparkle:releaseNotesLink>"));
  assert.ok(xml.includes("<li>Handle ]]&gt; safely</li>"));

  const rawCdataXml = buildAppcastXml({
    version: "0.2.0",
    build: 12,
    publicBaseUrl: "https://releases.aurelixes.com",
    prefix: "macos",
    archiveName: "Aurelix-0.2.0-universal.zip",
    archiveLength: 12345678,
    releaseNotesHtml: "<p>edge ]]> case</p>",
  });
  assert.ok(rawCdataXml.includes("]]]]><![CDATA[>"));
  assert.ok(!rawCdataXml.includes("sha256="));
  assert.ok(
    xml.includes(
      'url="https://releases.aurelixes.com/macos/v0.2.0/Aurelix-0.2.0-universal.zip"',
    ),
  );
  assert.ok(xml.includes('length="12345678"'));
  assert.ok(xml.includes(`sha256="${sampleSha256}"`));
  assert.ok(xml.includes(`sparkle:edSignature="${sigFromSeed}"`));

  // 4. macos/latest.json generation (includes both .dmg and .zip with sha256 + size)
  const dmgSha256 = sha256Hex(Buffer.from("aurelix-macos-dmg-bytes"));
  const latestManifest = buildLatestManifest({
    version: "v0.2.0",
    build: 12,
    publishedAt: "2026-12-21T00:00:00Z",
    notes: "- Add DMG and ZIP manifest",
    publicBaseUrl: "https://releases.aurelixes.com",
    prefix: "macos",
    files: [
      {
        name: "Aurelix-0.2.0-universal.dmg",
        size: 56000000,
        sha256: dmgSha256.toUpperCase(),
      },
      {
        name: "Aurelix-0.2.0-universal.zip",
        size: 54000000,
        sha256: sampleSha256,
      },
      {
        name: "Aurelix-0.2.0-universal.dmg.sha256",
        size: 100,
        sha256: "ignored",
      },
    ],
  });
  assert.equal(latestManifest.version, "0.2.0");
  assert.equal(latestManifest.build, 12);
  assert.equal(latestManifest.minimumSystemVersion, "13.0");
  assert.equal(latestManifest.publishedAt, "2026-12-21T00:00:00.000Z");
  assert.equal(latestManifest.notes, "- Add DMG and ZIP manifest");
  assert.deepEqual(Object.keys(latestManifest.artifacts), ["dmg", "zip"]);
  assert.equal(
    latestManifest.artifacts.dmg.url,
    "https://releases.aurelixes.com/macos/v0.2.0/Aurelix-0.2.0-universal.dmg",
  );
  assert.equal(latestManifest.artifacts.dmg.size, 56000000);
  assert.equal(latestManifest.artifacts.dmg.sha256, dmgSha256);
  assert.equal(
    latestManifest.artifacts.zip.url,
    "https://releases.aurelixes.com/macos/v0.2.0/Aurelix-0.2.0-universal.zip",
  );
  assert.equal(latestManifest.artifacts.zip.size, 54000000);
  assert.equal(latestManifest.artifacts.zip.sha256, sampleSha256);

  console.log("[publish-release-r2] Self-test passed.");
}

async function main() {
  const args = process.argv.slice(2);
  if (args.includes("--self-test")) {
    runSelfTest();
    return;
  }

  const readArg = (flag) => {
    const idx = args.indexOf(flag);
    return idx >= 0 && idx + 1 < args.length ? args[idx + 1] : null;
  };

  const version = readArg("--version");
  const build = readArg("--build") || version?.replace(/^v/i, "");
  const artifactsDir = readArg("--artifacts-dir");
  const keep = Number(readArg("--keep") || DEFAULT_KEEP);
  const releaseNotesUrl = readArg("--release-notes-url") || "";
  const releaseNotesFile = readArg("--release-notes-file");
  const releaseNotesArg = readArg("--release-notes");

  if (!version || !artifactsDir) {
    console.error(
      "Usage: node Scripts/publish-release-r2.mjs --version v0.1.0 --build 1 --artifacts-dir ./release-artifacts [--keep 10] [--release-notes-file <path> | --release-notes <text> | --release-notes-url <url>]",
    );
    process.exit(1);
  }

  const accountId = process.env.R2_ACCOUNT_ID;
  const bucket = process.env.R2_BUCKET;
  const accessKeyId = process.env.R2_ACCESS_KEY_ID;
  const secretAccessKey = process.env.R2_SECRET_ACCESS_KEY;
  const publicBaseUrl = process.env.R2_PUBLIC_BASE_URL || DEFAULT_PUBLIC_BASE;
  const prefix = process.env.R2_PREFIX || DEFAULT_PREFIX;
  const sparklePrivateKey = (process.env.SPARKLE_PRIVATE_ED_KEY || "").trim();

  if (!accountId || !bucket || !accessKeyId || !secretAccessKey) {
    throw new Error(
      "Missing required R2 env vars: R2_ACCOUNT_ID, R2_BUCKET, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY",
    );
  }

  const cleanVersion = version.replace(/^v/i, "");
  const cleanPrefix = prefix.replace(/^\/+|\/+$/g, "");
  const files = collectFiles(artifactsDir);
  if (files.length === 0) {
    throw new Error(`No release artifacts found in ${artifactsDir}`);
  }

  const r2 = new R2Client({ accountId, bucket, accessKeyId, secretAccessKey });
  const versionDir = `${cleanPrefix}/v${cleanVersion}`;
  const publishedAt = new Date().toISOString();

  for (const file of files) {
    const key = `${versionDir}/${file.name}`;
    const data = fs.readFileSync(file.fullPath);
    file.size = data.length;
    file.sha256 = sha256Hex(data);
    console.log(`[publish-r2] Uploading ${key} (${data.length} bytes, sha256=${file.sha256})`);
    await r2.putObject(
      key,
      data,
      contentTypeFor(file.name),
      "public, max-age=31536000, immutable",
    );
  }

  const archive = selectSparkleArchive(files);
  if (!archive) {
    throw new Error(`No .zip or .dmg archive found in ${artifactsDir} for Sparkle appcast.xml`);
  }

  const archiveBytes = fs.readFileSync(archive.fullPath);
  const archiveSha256 = archive.sha256 || sha256Hex(archiveBytes);
  const archiveLength = archiveBytes.length;

  let edSignature = "";
  if (sparklePrivateKey) {
    edSignature = signSparkleArchive(archiveBytes, sparklePrivateKey);
    console.log(
      `[publish-r2] Signed ${archive.name} with Ed25519 (sparkle:edSignature=${edSignature.slice(0, 16)}...)`,
    );
  } else {
    console.warn(
      "[publish-r2] WARNING: SPARKLE_PRIVATE_ED_KEY not set; appcast.xml will be published without sparkle:edSignature.",
    );
  }

  let rawReleaseNotes = "";
  let releaseNotesHtml = "";
  if (releaseNotesFile) {
    rawReleaseNotes = fs.existsSync(releaseNotesFile)
      ? fs.readFileSync(releaseNotesFile, "utf8")
      : "";
    releaseNotesHtml = renderReleaseNotesHtml({
      version: cleanVersion,
      notesText: rawReleaseNotes,
    });
  } else if (releaseNotesArg !== null) {
    rawReleaseNotes = releaseNotesArg;
    releaseNotesHtml = renderReleaseNotesHtml({
      version: cleanVersion,
      notesText: rawReleaseNotes,
    });
  }

  const appcastXml = buildAppcastXml({
    version: cleanVersion,
    build,
    pubDate: publishedAt,
    publicBaseUrl,
    prefix: cleanPrefix,
    archiveName: archive.name,
    archiveLength,
    archiveSha256,
    edSignature,
    releaseNotesUrl: releaseNotesUrl || undefined,
    releaseNotesHtml: releaseNotesHtml || undefined,
  });
  const appcastKey = `${cleanPrefix}/appcast.xml`;
  console.log(
    `[publish-r2] Uploading ${appcastKey} (archive: ${archive.name}, build: ${build}, size: ${archiveLength}, sha256: ${archiveSha256})`,
  );
  await r2.putObject(
    appcastKey,
    Buffer.from(appcastXml, "utf8"),
    "application/xml; charset=utf-8",
    "no-cache, no-store, must-revalidate",
  );

  const latestManifest = buildLatestManifest({
    version: cleanVersion,
    build,
    publishedAt,
    notes: rawReleaseNotes,
    publicBaseUrl,
    prefix: cleanPrefix,
    files,
  });
  const latestKey = `${cleanPrefix}/latest.json`;
  console.log(
    `[publish-r2] Uploading ${latestKey} (artifacts: ${Object.keys(latestManifest.artifacts).join(", ")}, build: ${build})`,
  );
  await r2.putObject(
    latestKey,
    Buffer.from(`${JSON.stringify(latestManifest, null, 2)}\n`, "utf8"),
    "application/json; charset=utf-8",
    "no-cache, no-store, must-revalidate",
  );

  const allKeys = await r2.listKeys(`${cleanPrefix}/`);
  const { keptVersions, prunedVersions, keysToDelete } = selectVersionsToPrune(
    allKeys,
    cleanPrefix,
    keep,
  );
  console.log(
    `[publish-r2] Retention check (keep=${keep}): keeping [${keptVersions.join(", ")}], pruning [${prunedVersions.join(", ")}]`,
  );
  for (const key of keysToDelete) {
    console.log(`[publish-r2] Deleting old object: ${key}`);
    await r2.deleteObject(key);
  }

  console.log(`[publish-r2] Done publishing v${cleanVersion} (build ${build}).`);
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main().catch((err) => {
    console.error("[publish-r2] Failed:", err);
    process.exit(1);
  });
}
