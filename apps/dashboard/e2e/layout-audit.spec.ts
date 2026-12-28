import { expect, test, type Page } from "@playwright/test";
import { createHmac, randomUUID } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { dockerEnv } from "./fixture";
import { assertIsolatedE2ETarget } from "../src/lib/e2e-target-guard";

/**
 * Layout audit of every screen from a 320px phone to a desktop, run only on demand
 * (QARAR_LAYOUT_AUDIT=1) against the isolated E2E stack. It reports what a font
 * or layout change breaks: sideways page scroll, text spilling out of its box,
 * clipped buttons and elements pushed off a phone screen.
 */
test.skip(!process.env.QARAR_LAYOUT_AUDIT, "Run with QARAR_LAYOUT_AUDIT=1.");
test.describe.configure({ mode: "serial" });

const outputDirectory = path.resolve(process.cwd(), "test-results/layout-audit");
const widths = [
  { name: "desktop", width: 1440, height: 900 }, { name: "laptop", width: 1024, height: 768 }, { name: "tablet", width: 768, height: 1024 },
  { name: "phone", width: 390, height: 844 }, { name: "small-phone", width: 320, height: 640 },
];

function decodeBase32(value: string) {
  const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
  let bits = "";
  for (const character of value.replace(/=+$/g, "").toUpperCase()) bits += alphabet.indexOf(character).toString(2).padStart(5, "0");
  const bytes: number[] = [];
  for (let offset = 0; offset + 8 <= bits.length; offset += 8) bytes.push(Number.parseInt(bits.slice(offset, offset + 8), 2));
  return Buffer.from(bytes);
}
function totp(secret: string) {
  const value = Buffer.alloc(8);
  value.writeBigUInt64BE(BigInt(Math.floor(Date.now() / 30_000)));
  const digest = createHmac("sha1", decodeBase32(secret)).update(value).digest();
  const offset = digest[digest.length - 1] & 0x0f;
  return String((((digest[offset] & 0x7f) << 24) | (digest[offset + 1] << 16) | (digest[offset + 2] << 8) | digest[offset + 3]) % 1_000_000).padStart(6, "0");
}

let sql: (query: string) => string;
const account = { email: `layout-audit-${Date.now()}@example.test`, password: `Qarar-Audit-${Date.now()}!Aa`, secret: "" };

test.beforeAll(async () => {
  const env = await dockerEnv();
  const target = assertIsolatedE2ETarget({ ...process.env, ...env });
  sql = (query) => execFileSync("docker", ["exec", target.container, "psql", "-X", "-v", "ON_ERROR_STOP=1", "-U", "supabase_admin", "-d", target.database, "-Atqc", query], { encoding: "utf8" }).trim();
  const base = env.SUPABASE_PUBLIC_URL;
  const created = await fetch(`${base}/auth/v1/admin/users`, {
    method: "POST",
    headers: { apikey: env.SERVICE_ROLE_KEY, Authorization: `Bearer ${env.SERVICE_ROLE_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({ email: account.email, password: account.password, email_confirm: true }),
  });
  expect(created.ok).toBe(true);
  const user = await created.json() as { id: string };
  const organization = sql("select id from qarar_core.organizations order by created_at limit 1");
  sql(`insert into qarar_iam.users(id,organization_id,email,full_name_ar,status,is_system_admin) values('${user.id}','${organization}','${account.email}','مدقق التنسيق','active',true)`);
});

async function signIn(page: Page) {
  const login = await page.request.post("/api/auth/login", { data: { email: account.email, password: account.password }, headers: { "x-qarar-client-ip": "127.0.0.1" } });
  expect([200, 202]).toContain(login.status());
  if (login.status() === 200) return;
  const factors = await (await page.request.get("/api/auth/mfa")).json() as { factors?: Array<{ id: string; status: string }> };
  let factorId = factors.factors?.find((factor) => factor.status === "verified")?.id;
  if (!factorId) {
    const enrolled = await (await page.request.post("/api/auth/mfa", { data: { action: "enroll" } })).json() as { id: string; totp: { secret: string } };
    factorId = enrolled.id; account.secret = enrolled.totp.secret;
  }
  const verified = await page.request.post("/api/auth/mfa", { data: { action: "verify", factor_id: factorId, code: totp(account.secret) } });
  expect(verified.status()).toBe(200);
}

function routes() {
  const one = (query: string) => sql(query) || "missing";
  const meeting = one("select id from qarar_meetings.meetings where status='in_progress' order by updated_at desc limit 1");
  const closed = one("select id from qarar_meetings.meetings where status in ('waiting_for_minutes','closed','archived') order by updated_at desc limit 1");
  const council = one("select u.id from qarar_core.governance_units u join qarar_core.governance_unit_types t on t.id=u.unit_type_id and t.is_council_type where u.status='active' order by u.created_at limit 1");
  const topic = one("select id from qarar_topics.topics order by updated_at desc limit 1");
  const policy = one("select id from qarar_governance.policies order by created_at desc limit 1");
  const user = one("select id from qarar_iam.users where status='active' and not is_system_admin order by created_at limit 1");
  return [
    "/admin", "/admin/account", "/admin/audit", "/admin/councils", "/admin/delegations", "/admin/follow-up",
    "/admin/governance-model", "/admin/meetings", `/admin/meetings/${meeting}`, `/admin/meetings/${meeting}/live`,
    `/admin/meetings/${closed}/minutes`, "/admin/organizational-units", "/admin/oversight", "/admin/performance",
    `/admin/performance/${council}`, "/admin/performance/people", "/admin/performance/topics", "/admin/permissions",
    "/admin/regulations", `/admin/regulations/${policy}`, "/admin/regulations/library", "/admin/requests", "/admin/sessions",
    "/admin/settings/meeting-types", "/admin/settings/notifications", "/admin/sso", "/admin/tasks", "/admin/topics",
    `/admin/topics/${topic}`, "/admin/topics/new", "/admin/users", `/admin/users/${user}/roles`,
    `/admin/users/${user}/submission-scope`, "/admin/users/new", "/admin/violations", "/admin/workflows",
  ];
}

/** Runs in the page: what is visibly broken in the layout right now. */
async function inspect(page: Page) {
  return page.evaluate(() => {
    const issues: Array<{ kind: string; where: string; text: string; detail: string }> = [];
    const describe = (element: Element) => {
      const parts: string[] = [];
      let node: Element | null = element;
      while (node && parts.length < 4 && node !== document.body) {
        const label = node.getAttribute("aria-label") ?? node.getAttribute("role");
        parts.unshift(label ? `${node.tagName.toLowerCase()}[${label}]` : node.tagName.toLowerCase());
        node = node.parentElement;
      }
      return parts.join(" > ");
    };
    const visible = (element: Element) => {
      const box = element.getBoundingClientRect();
      const style = getComputedStyle(element);
      return box.width > 0 && box.height > 0 && style.visibility !== "hidden" && style.display !== "none";
    };
    if (document.documentElement.scrollWidth > window.innerWidth + 1) {
      issues.push({ kind: "page-scrolls-sideways", where: "document", text: "", detail: `${document.documentElement.scrollWidth}px in ${window.innerWidth}px` });
    }
    for (const element of Array.from(document.querySelectorAll("body *"))) {
      if (!visible(element) || element.closest("svg, [aria-hidden='true'], iframe, canvas, .sr-only, [inert]")) continue;
      const style = getComputedStyle(element);
      // Text kept only for screen readers is clipped on purpose.
      if (element.getBoundingClientRect().width <= 1 || style.clip === "rect(0px, 0px, 0px, 0px)") continue;
      const text = (element.textContent ?? "").trim().replace(/\s+/g, " ").slice(0, 60);
      const ownText = Array.from(element.childNodes).some((child) => child.nodeType === Node.TEXT_NODE && (child.textContent ?? "").trim());
      const intended = style.textOverflow === "ellipsis" || style.webkitLineClamp !== "none" && style.webkitLineClamp !== "";
      const clipsX = ["hidden", "clip"].includes(style.overflowX);
      const clipsY = ["hidden", "clip"].includes(style.overflowY);
      if (ownText && !intended && clipsX && element.scrollWidth > element.clientWidth + 2) {
        issues.push({ kind: "text-cut-sideways", where: describe(element), text, detail: `${element.scrollWidth} > ${element.clientWidth}` });
      }
      if (ownText && !intended && clipsY && element.scrollHeight > element.clientHeight + 2) {
        issues.push({ kind: "text-cut-vertically", where: describe(element), text, detail: `${element.scrollHeight} > ${element.clientHeight}` });
      }
      if (ownText && (element.tagName === "BUTTON" || element.tagName === "A") && style.overflowX === "visible") {
        const range = document.createRange(); range.selectNodeContents(element);
        const inner = range.getBoundingClientRect(); const outer = element.getBoundingClientRect();
        if (inner.width > outer.width + 3 || inner.height > outer.height + 3) {
          issues.push({ kind: "text-spills-out-of-control", where: describe(element), text, detail: `text ${Math.round(inner.width)}x${Math.round(inner.height)} in ${Math.round(outer.width)}x${Math.round(outer.height)}` });
        }
      }
      if (ownText && window.innerWidth < 600) {
        const box = element.getBoundingClientRect();
        let scroller: Element | null = element.parentElement;
        while (scroller && !["auto", "scroll"].includes(getComputedStyle(scroller).overflowX)) scroller = scroller.parentElement;
        // A closed drawer sits off-screen on purpose; only what the reader can reach counts.
        const drawer = element.closest("aside, [role='dialog']");
        const parked = drawer && (drawer.getBoundingClientRect().right <= 0 || drawer.getBoundingClientRect().left >= window.innerWidth);
        if (!scroller && !parked && (box.right > window.innerWidth + 2 || box.left < -2)) {
          issues.push({ kind: "off-screen-on-phone", where: describe(element), text, detail: `${Math.round(box.left)}..${Math.round(box.right)} of ${window.innerWidth}` });
        }
      }
    }
    return issues;
  });
}

test("every screen keeps its layout from phone to desktop width", async ({ page }) => {
  test.setTimeout(30 * 60_000);
  await mkdir(outputDirectory, { recursive: true });
  await signIn(page);
  const report: Array<{ route: string; width: string; status: number | null; issues: Awaited<ReturnType<typeof inspect>> }> = [];
  for (const size of widths) {
    await page.setViewportSize({ width: size.width, height: size.height });
    for (const route of routes()) {
      const response = await page.goto(route, { waitUntil: "networkidle", timeout: 60_000 }).catch(() => null);
      await page.waitForTimeout(800);
      await page.evaluate(() => document.fonts.ready);
      const issues = await inspect(page);
      report.push({ route, width: size.name, status: response?.status() ?? null, issues });
      const file = `${size.name}-${route.replace(/^\/admin\/?/, "home").replace(/[^a-z0-9]+/gi, "_").slice(0, 80)}.png`;
      await page.screenshot({ path: path.join(outputDirectory, file), fullPage: true });
    }
  }
  for (const route of ["/login", "/forgot-password"]) {
    const anonymous = await page.context().browser()!.newPage();
    for (const size of widths) {
      await anonymous.setViewportSize({ width: size.width, height: size.height });
      const response = await anonymous.goto(route, { waitUntil: "networkidle" });
      await anonymous.evaluate(() => document.fonts.ready);
      report.push({ route, width: size.name, status: response?.status() ?? null, issues: await inspect(anonymous) });
      await anonymous.screenshot({ path: path.join(outputDirectory, `${size.name}-${route.slice(1)}.png`), fullPage: true });
    }
    await anonymous.close();
  }
  await writeFile(path.join(outputDirectory, "report.json"), JSON.stringify(report, null, 2), "utf8");
  console.log(`layout-audit: ${report.reduce((sum, row) => sum + row.issues.length, 0)} issues across ${report.length} screens, run ${randomUUID().slice(0, 8)}`);
});
