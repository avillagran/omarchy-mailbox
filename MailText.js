.pragma library
// Pure text helpers for the reader. Kept free of QML so they can run in Node.

// One message can hold megabytes of text, and laying that out would freeze the
// shell for everyone, so the reader shows a bounded part of it.
var MAX_SHOWN = 60000

var REPLY_HEADER = /^(?:On|El|Em|Le|Am|Il|Op|Den|W dniu)\b[^\n]{6,240}(?:wrote|escribió|escreveu|a écrit|schrieb|ha scritto|schreef|skrev|napisał\(?a?\)?)\s*:\s*$/i
var FORWARD_HEADER = /^-{2,}\s*(?:Original Message|Mensaje original|Mensagem original|Message d'origine|Ursprüngliche Nachricht|Forwarded message|Mensaje reenviado)\s*-{2,}\s*$/i

// Splits what the sender wrote from the earlier conversation quoted below it.
// Nothing is dropped: the quoted part is folded, and one click shows it.
function split(value) {
  var text = String(value || "")
  var shortened = text.length > MAX_SHOWN
  if (shortened) text = text.slice(0, MAX_SHOWN)
  var lines = text.split("\n"), cut = -1
  for (var i = 0; i < lines.length && cut < 0; i++) {
    var line = lines[i].trim()
    if (!line || line.length > 260) continue
    // Mail clients wrap a long "On … wrote:" header onto a second line.
    var joined = i + 1 < lines.length ? line + " " + lines[i + 1].trim() : line
    if (REPLY_HEADER.test(line) || FORWARD_HEADER.test(line) || (/^(?:On|El|Em|Le|Am|Il|Op|Den)\b/.test(line) && REPLY_HEADER.test(joined))) cut = i
    else if (line.charAt(0) === ">" && lines.slice(i).every(function(rest) { return !rest.trim() || rest.trim().charAt(0) === ">" })) cut = i
  }
  var shown = cut < 0 ? text : lines.slice(0, cut).join("\n")
  if (!shown.trim()) return { text: text.trim(), quoted: "", shortened: shortened }
  return { text: shown.replace(/\n{3,}/g, "\n\n").trim(), quoted: cut < 0 ? "" : lines.slice(cut).join("\n").trim(), shortened: shortened }
}

function preview(value) { return String(value || "").slice(0, 400).replace(/\s+/g, " ").trim() }
