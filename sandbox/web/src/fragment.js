// The URL fragment that gives the page a program (see ../../README.md):
//
//   #code=<program>[&input=<input>][&mode=s]
//
// <program> and <input> are base64url (RFC 4648, section 5: "-" and "_" instead of "+" and "/")
// of their UTF-8 bytes, with or without the "=" padding (plain base64 is read too); mode is "i"
// (the default) or "s".

export function encode(text) {
  const bytes = new TextEncoder().encode(text);
  let binary = "";
  for (let i = 0; i < bytes.length; i += 0x8000) {
    binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

// null if s is not base64url of UTF-8
export function decode(s) {
  try {
    const binary = atob(decodeURIComponent(s).replace(/-/g, "+").replace(/_/g, "/"));
    const bytes = Uint8Array.from(binary, (c) => c.charCodeAt(0));
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch (_) {
    return null;
  }
}

// {code, input, mode} of a fragment ("#..."), or null if it has no program
export function parse(hash) {
  // not URLSearchParams, which would take a "+" of base64 for a space
  const params = new Map();
  for (const item of hash.replace(/^#/, "").split("&")) {
    const i = item.indexOf("=");
    if (i > 0) params.set(item.slice(0, i), item.slice(i + 1));
  }
  const code = params.has("code") ? decode(params.get("code")) : null;
  if (code === null) return null;
  const input = params.has("input") ? decode(params.get("input")) : "";
  const mode = params.get("mode") === "s" ? "s" : "i";
  return { code, input: input === null ? "" : input, mode };
}

export function format({ code, input, mode }) {
  let hash = "#code=" + encode(code);
  if (input) hash += "&input=" + encode(input);
  if (mode === "s") hash += "&mode=s";
  return hash;
}
