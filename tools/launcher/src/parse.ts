// Reading the server website (bezgelor.com): status line, news, release notes.
// The HTML is fetched by the Rust side (HTTPS, host allowlist) and parsed here
// with the webview's own DOMParser — never inserted into the page.

export interface Run {
  text: string;
  href?: string;
  kind?: "kit" | "credit" | "code";
}

export interface Status {
  online: boolean | null;
  players: number | null;
  release: string | null;
  discord: string | null;
}

export interface Post {
  id: string;
  badge: string;
  date: string;
  dateLabel: string;
  title: string;
  paragraphs: Run[][];
  link: { href: string; text: string } | null;
}

export interface Section {
  key: "new" | "improved" | "fixed" | "";
  label: string;
  items: Run[][];
}

export interface Release {
  id: string;
  version: string;
  date: string;
  dateLabel: string;
  title: string;
  sections: Section[];
}

const clean = (s: string | null | undefined) => (s ?? "").replace(/\s+/g, " ").trim();

function doc(html: string): Document {
  return new DOMParser().parseFromString(html, "text/html");
}

function abs(href: string, base: string): string {
  try {
    return new URL(href, base).toString();
  } catch {
    return href;
  }
}

/** Text runs of an element: plain text, links, code, Field Kit tags, credits. */
function runs(el: Element, base: string): Run[] {
  const out: Run[] = [];
  const walk = (node: Node, href?: string, kind?: Run["kind"]) => {
    if (node.nodeType === Node.TEXT_NODE) {
      const t = (node.textContent ?? "").replace(/\s+/g, " ");
      if (t) out.push({ text: t, href, kind });
      return;
    }
    if (node.nodeType !== Node.ELEMENT_NODE) return;
    const e = node as Element;
    const tag = e.tagName.toLowerCase();
    if (tag === "svg" || tag === "script" || tag === "style") return;
    let h = href;
    let k = kind;
    if (tag === "a" && e.getAttribute("href")) h = abs(e.getAttribute("href")!, base);
    if (tag === "code") k = "code";
    if (tag === "span" && e.classList.contains("kit")) k = "kit";
    if (tag === "span" && e.classList.contains("credit")) k = "credit";
    e.childNodes.forEach((c) => walk(c, h, k));
  };
  el.childNodes.forEach((c) => walk(c));
  // trim the ends, drop empties
  if (out.length) {
    out[0].text = out[0].text.replace(/^\s+/, "");
    out[out.length - 1].text = out[out.length - 1].text.replace(/\s+$/, "");
  }
  return out.filter((r) => r.text);
}

export function parseStatus(html: string): Status {
  const d = doc(html);
  const st: Status = { online: null, players: null, release: null, discord: null };
  const p = d.getElementById("server-status");
  if (p) {
    if ((p.textContent ?? "").includes("Server online")) {
      st.online = true;
      const n = parseInt(clean(p.querySelector(".num")?.textContent), 10);
      st.players = Number.isFinite(n) ? n : null;
    } else {
      st.online = false;
    }
    st.release = clean(p.querySelector("#current-release")?.textContent) || null;
  }
  const disc = d.querySelector('a[href^="https://discord.gg/"]');
  st.discord = disc?.getAttribute("href") ?? null;
  return st;
}

export function parseNews(html: string, base: string): Post[] {
  const d = doc(html);
  return Array.from(d.querySelectorAll('article[id^="post-"]')).map((a) => {
    const title = a.querySelector("h2");
    const paragraphs = Array.from(a.querySelectorAll("p"))
      .map((p) => runs(p, base))
      .filter((r) => r.length);
    // a trailing link after the paragraphs (not inside one)
    let link: Post["link"] = null;
    const anchors = Array.from(a.querySelectorAll("a")).filter((x) => !x.closest("p"));
    const last = anchors[anchors.length - 1];
    if (last && last.getAttribute("href") && title && title.compareDocumentPosition(last) & Node.DOCUMENT_POSITION_FOLLOWING) {
      link = { href: abs(last.getAttribute("href")!, base), text: clean(last.textContent) };
    }
    const time = a.querySelector("time");
    return {
      id: a.id,
      badge: clean(a.querySelector("span.rounded")?.textContent),
      date: time?.getAttribute("datetime") ?? "",
      dateLabel: clean(time?.textContent),
      title: clean(title?.textContent),
      paragraphs,
      link,
    };
  });
}

export function parseReleaseNotes(html: string, base: string): Release[] {
  const d = doc(html);
  return Array.from(d.querySelectorAll('article[id^="release-"]')).map((a) => {
    const time = a.querySelector("time");
    const sections: Section[] = Array.from(a.querySelectorAll("section.rel-sec")).map((s) => {
      const key = s.classList.contains("rel-new")
        ? "new"
        : s.classList.contains("rel-improved")
          ? "improved"
          : s.classList.contains("rel-fixed")
            ? "fixed"
            : "";
      return {
        key,
        label: clean(s.querySelector("h3")?.textContent),
        items: Array.from(s.querySelectorAll("li"))
          .map((li) => runs(li, base))
          .filter((r) => r.length),
      };
    });
    return {
      id: a.id,
      version: clean(a.querySelector(".rel-ver")?.textContent),
      date: time?.getAttribute("datetime") ?? "",
      dateLabel: clean(time?.textContent),
      title: clean(a.querySelector("h2")?.textContent),
      sections,
    };
  });
}
