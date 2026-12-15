/* Edit Deck — Devanagari → Hinglish (Roman letters as people type them on Instagram).
   "मैं 9 out of 10 बोलूंगी" → "main 9 out of 10 bolungi". Words already in Latin letters pass through. */
(function (root) {
  var V = { "अ": "a", "आ": "aa", "इ": "i", "ई": "ee", "उ": "u", "ऊ": "oo", "ऋ": "ri", "ए": "e", "ऐ": "ai", "ओ": "o", "औ": "au", "ऑ": "o", "ऍ": "e" };
  var M = { "ा": "a", "ि": "i", "ी": "i", "ु": "u", "ू": "u", "ृ": "ri", "े": "e", "ै": "ai", "ो": "o", "ौ": "au", "ॉ": "o", "ॅ": "e" };
  var C = { "क": "k", "ख": "kh", "ग": "g", "घ": "gh", "ङ": "n", "च": "ch", "छ": "chh", "ज": "j", "झ": "jh", "ञ": "n", "ट": "t", "ठ": "th", "ड": "d", "ढ": "dh", "ण": "n",
    "त": "t", "थ": "th", "द": "d", "ध": "dh", "न": "n", "प": "p", "फ": "ph", "ब": "b", "भ": "bh", "म": "m", "य": "y", "र": "r", "ल": "l", "व": "v", "श": "sh", "ष": "sh",
    "स": "s", "ह": "h", "क़": "q", "ख़": "kh", "ग़": "gh", "ज़": "z", "ड़": "d", "ढ़": "rh", "फ़": "f", "य़": "y" };
  var NUKTA = "़", VIRAMA = "्", ANUS = "ं", CHANDRA = "ँ", VISARGA = "ः";
  var DIGITS = "०१२३४५६७८९";
  /* common words people spell a fixed way */
  var FIX = { "मैं": "main", "में": "mein", "हैं": "hain", "है": "hai", "नहीं": "nahi", "क्यों": "kyun", "क्योंकि": "kyunki", "यह": "yeh", "वह": "woh", "कि": "ki", "भी": "bhi",
    "और": "aur", "को": "ko", "से": "se", "का": "ka", "की": "ki", "के": "ke", "तो": "to", "हम": "hum", "तुम": "tum", "आप": "aap", "बहुत": "bahut", "कुछ": "kuch", "सब": "sab",
    "ज़्यादा": "zyada", "ज्यादा": "zyada", "अच्छा": "accha", "ठीक": "theek", "क्या": "kya", "जो": "jo", "हो": "ho", "था": "tha", "थी": "thi", "थे": "the", "एक": "ek",
    "उसमें": "usmein", "इसमें": "ismein", "उसके": "uske", "इसके": "iske", "ये": "ye", "वो": "wo", "चीज़": "cheez", "चीज़ें": "cheezein", "चीजें": "cheezein", "चीज": "cheez",
    "प्रोडक्ट": "product", "प्रोडक्ट्स": "products", "ट्राई": "try", "डार्क": "dark", "स्किन": "skin", "क्रीम": "cream", "रिजल्ट": "result", "रिजल्ट्स": "results",
    "नमस्ते": "namaste", "दोस्तों": "doston", "आज": "aaj", "अगर": "agar", "लेकिन": "lekin", "मतलब": "matlab", "इसलिए": "isliye", "सकते": "sakte", "करना": "karna", "करते": "karte" };
  function word(w) {
    if (FIX[w]) { return FIX[w]; }
    var out = "", chars = Array.from(w.normalize("NFC")), i;
    for (i = 0; i < chars.length; i++) {
      var ch = chars[i], nx = chars[i + 1];
      if (DIGITS.indexOf(ch) >= 0) { out += String(DIGITS.indexOf(ch)); continue; }
      if (V[ch]) { out += (/[aeiou]$/.test(out) && (ch === "ई" || ch === "इ")) ? "i" : V[ch]; continue; }
      var base = ch; if (nx === NUKTA) { base = ch + NUKTA; i++; nx = chars[i + 1]; }
      if (C[base] || C[base.normalize("NFC")]) {
        out += C[base] || C[base.normalize("NFC")];
        if (nx === VIRAMA) { i++; continue; }
        if (M[nx]) { out += M[nx]; i++; continue; }
        /* inherent "a": dropped at the end of a word and before a following vowel sign-less consonant cluster end (schwa deletion, simplified) */
        var rest = chars.slice(i + 1).filter(function (c) { return c !== ANUS && c !== CHANDRA; });
        var last = !rest.length;
        if (!last) { out += "a"; }
        continue;
      }
      if (ch === ANUS || ch === CHANDRA) { out += /[aeiou]$/.test(out) || !out ? "n" : "n"; continue; }
      if (ch === VISARGA) { out += "h"; continue; }
      if (M[ch]) { out += M[ch]; continue; }
      if (ch === "।" || ch === "॥") { out += "."; continue; }
      out += ch;
    }
    out = out.replace(/chchh/g, "cch").replace(/aaa/g, "aa");
    return out;
  }
  function toHinglish(text) {
    return String(text).replace(/[ऀ-ॿ]+/g, function (w) { return word(w); });
  }
  root.EDHinglish = toHinglish;
  if (typeof module !== "undefined") { module.exports = toHinglish; }
})(typeof window !== "undefined" ? window : this);
