function defaultStatus() {
  return {
    ok: true,
    installed: false,
    loggedIn: false,
    locked: true,
    login: "",
    statusText: "Checking…"
  }
}

function publicItem(item) {
  if (!item || typeof item !== "object") return item
  return {
    id: String(item.id || ""),
    title: String(item.title || ""),
    url: String(item.url || ""),
    host: String(item.host || ""),
    login: String(item.login || ""),
    email: String(item.email || ""),
    hasOtp: item.hasOtp === true,
    haystack: String(item.haystack || "")
  }
}

function parseJson(raw) {
  var text = String(raw || "").trim()
  if (text === "") return null
  try {
    return JSON.parse(text)
  } catch (e) {
    return null
  }
}

function parseStatus(raw) {
  var parsed = parseJson(raw)
  if (!parsed || typeof parsed !== "object") return defaultStatus()
  return {
    ok: parsed.ok !== false,
    installed: parsed.installed === true,
    loggedIn: parsed.loggedIn === true,
    locked: parsed.locked !== false,
    login: String(parsed.login || ""),
    statusText: String(parsed.statusText || "Unavailable")
  }
}

function parseSearch(raw) {
  var parsed = parseJson(raw)
  if (!parsed || typeof parsed !== "object") {
    return { ok: false, items: [], error: "Failed to read vault", status: defaultStatus(), cached: false }
  }
  return {
    ok: parsed.ok !== false,
    items: Array.isArray(parsed.items) ? parsed.items.map(publicItem) : [],
    error: String(parsed.error || ""),
    cached: parsed.cached === true,
    status: parsed.status ? parseStatus(JSON.stringify(parsed.status)) : defaultStatus()
  }
}

function itemHaystack(item) {
  if (!item) return ""
  if (item.haystack) return String(item.haystack).toLowerCase()
  return [item.title, item.url, item.host, item.login, item.email]
    .filter(Boolean)
    .join(" ")
    .toLowerCase()
}

function matchesQuery(item, query) {
  var hay = itemHaystack(item)
  var tokens = String(query || "").toLowerCase().trim().split(/\s+/).filter(function(token) {
    return token.length > 0
  })
  if (tokens.length === 0) return true
  for (var i = 0; i < tokens.length; i++) {
    if (hay.indexOf(tokens[i]) < 0) return false
  }
  return true
}

function filterItems(items, query, limit) {
  var source = Array.isArray(items) ? items : []
  var cap = limit > 0 ? limit : 80
  var out = []
  for (var i = 0; i < source.length && out.length < cap; i++) {
    if (matchesQuery(source[i], query)) out.push(source[i])
  }
  return out
}

function parseCopy(raw) {
  var parsed = parseJson(raw)
  if (!parsed || typeof parsed !== "object") {
    return { ok: false, message: "Copy failed", password: "" }
  }
  return {
    ok: parsed.ok === true,
    message: String(parsed.message || (parsed.ok ? "Copied" : "Copy failed")),
    password: String(parsed.password || "")
  }
}

function itemMeta(item) {
  if (!item) return ""
  var parts = []
  var user = item.login || item.email
  if (user) parts.push(user)
  if (item.email && item.login && item.email !== item.login) parts.push(item.email)
  var host = item.host || hostLabel(item.url)
  if (host) parts.push(host)
  return parts.join(" · ")
}

function hostLabel(url) {
  var value = String(url || "").replace(/^https?:\/\//, "")
  var slash = value.indexOf("/")
  return slash >= 0 ? value.substring(0, slash) : value
}
