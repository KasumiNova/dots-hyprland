.pragma library

Qt.include("pinyin-pro.js")

// Maps category names to Material Symbols Rounded icon names.
const CATEGORY_ICON_MAP = {
    "shell": "desktop_windows",
    "utilities": "build",
    "screen": "zoom_in",
    "media": "music_note",
    "window": "web_asset",
    "workspace": "workspaces",
    "session": "power_settings_new",
    "app": "apps",
    "apps": "apps",
    "monitor": "monitor",
    "screenshot": "screenshot_region",
    "volume": "volume_up",
    "backlight": "brightness_6",
    "system": "settings",
    "virtual machines": "computer",
    "uncategorized": "tune",
    "": "tune",
};

function iconForCategory(categoryName) {
    const key = String(categoryName ?? "").trim().toLowerCase();
    return CATEGORY_ICON_MAP[key] || "keyboard_command_key";
}

function hasChinese(text) {
    return /[\u3400-\u9fff]/.test(String(text ?? ""));
}

function normalizeQueryText(text) {
    return String(text ?? "").trim().toLowerCase();
}

const PINYIN_CACHE = {};

function extractPinyinIndex(text) {
    const empty = { syllables: [], spaced: "", compact: "", initials: "" };
    if (!hasChinese(text) || typeof pinyin !== "function")
        return empty;

    const str = String(text ?? "");
    if (PINYIN_CACHE[str] !== undefined)
        return PINYIN_CACHE[str];

    const chineseChunks = str.match(/[\u3400-\u9fff]+/g);
    if (!chineseChunks || chineseChunks.length === 0) {
        PINYIN_CACHE[str] = empty;
        return empty;
    }

    const chineseText = chineseChunks.join("");
    const rawArr = pinyin(chineseText, {
        toneType: "none",
        type: "array",
        nonZh: "removed",
        v: true,
    });

    const syllables = [];
    if (Array.isArray(rawArr)) {
        for (let i = 0; i < rawArr.length; i++) {
            const s = String(rawArr[i] ?? "").trim().toLowerCase();
            if (s.length > 0)
                syllables.push(s);
        }
    } else if (typeof rawArr === "string") {
        const parts = rawArr.trim().toLowerCase().split(/\s+/);
        for (let i = 0; i < parts.length; i++) {
            if (parts[i].length > 0)
                syllables.push(parts[i]);
        }
    }

    if (syllables.length === 0) {
        PINYIN_CACHE[str] = empty;
        return empty;
    }

    const spaced = syllables.join(" ");
    const compact = syllables.join("");
    const initials = syllables.map(s => s[0]).join("");
    const result = { syllables, spaced, compact, initials };
    PINYIN_CACHE[str] = result;
    return result;
}

// Matches a lowercase ASCII token against pinyin syllables from any starting syllable.
// Supports full pinyin ("jietu"), initials ("pmjt"), and mixed prefix+initials ("pingmjt", "qhbz").
function matchSyllablesFrom(syllables, startIdx, token) {
    const memo = {};
    function dfs(sIdx, tIdx) {
        if (tIdx >= token.length)
            return true;
        if (sIdx >= syllables.length)
            return false;

        const key = (sIdx << 10) | tIdx;
        if (memo[key] !== undefined)
            return memo[key];

        const syl = syllables[sIdx];
        const rem = token.length - tIdx;

        // Option 1: match the remaining token as a prefix of the current syllable.
        if (rem <= syl.length && syl.startsWith(token.substring(tIdx))) {
            memo[key] = true;
            return true;
        }

        // Option 2: match the first letter (initial) of the current syllable and move on.
        if (token[tIdx] === syl[0] && dfs(sIdx + 1, tIdx + 1)) {
            memo[key] = true;
            return true;
        }

        // Option 3: match the entire current syllable and move on.
        if (rem >= syl.length && token.startsWith(syl, tIdx) && dfs(sIdx + 1, tIdx + syl.length)) {
            memo[key] = true;
            return true;
        }

        memo[key] = false;
        return false;
    }

    return dfs(startIdx, 0);
}

function scorePinyinMatch(pinyinIndex, token) {
    if (!token || !/^[a-z]+$/.test(token) || !pinyinIndex || pinyinIndex.syllables.length === 0)
        return 0;

    if (pinyinIndex.compact === token || pinyinIndex.initials === token)
        return 95;
    if (pinyinIndex.compact.startsWith(token) || pinyinIndex.initials.startsWith(token))
        return 88;
    if (pinyinIndex.initials.includes(token))
        return 82;
    if (pinyinIndex.compact.includes(token))
        return 78;

    for (let i = 0; i < pinyinIndex.syllables.length; i++) {
        if (matchSyllablesFrom(pinyinIndex.syllables, i, token))
            return i === 0 ? 84 : 74;
    }

    return 0;
}

function scorePlainText(textLower, token) {
    if (!textLower || !token)
        return 0;
    if (textLower === token)
        return 110;
    if (textLower.startsWith(token))
        return 100;
    const idx = textLower.indexOf(token);
    if (idx !== -1) {
        const isWordBoundary = idx === 0 || /[\s/:_\-（(]/.test(textLower[idx - 1]);
        return isWordBoundary ? 92 : 80;
    }
    return 0;
}

function scoreAcronym(textLower, token) {
    // Match multi-word initials (e.g. "tls" -> "Toggle left sidebar") without scattered cross-word noise.
    if (!textLower || token.length < 2)
        return 0;
    const words = textLower.split(/[\s/:_\-（()）]+/).filter(w => w.length > 0);
    if (words.length < 2)
        return 0;
    const initials = words.map(w => w[0]).join("");
    if (initials === token)
        return 76;
    if (initials.startsWith(token))
        return 68;
    if (initials.includes(token) && token.length >= 3)
        return 58;
    return 0;
}

function hasDescription(bind) {
    return Boolean(bind && bind.description && bind.description.length > 0);
}

function extractCategory(bind) {
    const desc = String(bind?.description ?? "");
    const colonIdx = desc.indexOf(":");
    if (colonIdx <= 0)
        return "";
    return desc.substring(0, colonIdx).trim();
}

function containsNonFirstRepetitive(bind) {
    const key = String(bind?.key ?? "");
    if (key.includes("mouse") || key.includes("page"))
        return false;
    if (/\d/.test(key) && !key.includes("1"))
        return true;
    if (/^(right|up|down)\b/i.test(key))
        return true;
    return false;
}

function containsFirstRepetitive(bind) {
    const key = String(bind?.key ?? "");
    return key.includes("1") || /left/i.test(key);
}

function escapeRegExp(str) {
    return String(str ?? "").replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function normalizeDescription(bind, categoryName) {
    const description = String(bind?.description ?? "");
    let decategorized = description;
    if (categoryName) {
        const regex = new RegExp("^\\s*" + escapeRegExp(categoryName) + "\\s*:\\s*");
        decategorized = description.replace(regex, "");
    }
    if (!containsFirstRepetitive(bind))
        return decategorized;
    const denumbered = decategorized.replace("1", "<Number>");
    const dedirectioned = denumbered.replace(/ \b(left|right|up|down)\b/i, " <Direction>");
    return dedirectioned;
}

function translateDescription(categoryName, normalizedDesc, trFn) {
    if (!normalizedDesc)
        return "";
    const tr = typeof trFn === "function" ? trFn : (s => s);
    if (categoryName) {
        const scopedKey = categoryName + ": " + normalizedDesc;
        const scopedTranslated = tr(scopedKey);
        if (scopedTranslated && scopedTranslated !== scopedKey)
            return scopedTranslated;
    }
    return tr(normalizedDesc);
}

function translateCategory(categoryName, trFn) {
    const tr = typeof trFn === "function" ? trFn : (s => s);
    const raw = categoryName && categoryName.length > 0 ? categoryName : "Uncategorized";
    return tr(raw);
}

function buildCatalog(keybinds, categoryOrder, trFn) {
    const safeBinds = Array.isArray(keybinds) ? keybinds : [];
    const orderedCategories = [];
    const seenCat = {};

    if (Array.isArray(categoryOrder)) {
        for (let i = 0; i < categoryOrder.length; i++) {
            const c = String(categoryOrder[i] ?? "").trim();
            if (c && !seenCat[c]) {
                seenCat[c] = true;
                orderedCategories.push(c);
            }
        }
    }

    const grouped = {};
    let hasUncategorized = false;

    for (let i = 0; i < safeBinds.length; i++) {
        const bind = safeBinds[i];
        if (!hasDescription(bind) || containsNonFirstRepetitive(bind))
            continue;

        const categoryName = extractCategory(bind);
        if (categoryName) {
            if (!seenCat[categoryName]) {
                seenCat[categoryName] = true;
                orderedCategories.push(categoryName);
            }
        } else {
            hasUncategorized = true;
        }

        const rawDesc = normalizeDescription(bind, categoryName);
        const displayDesc = translateDescription(categoryName, rawDesc, trFn);
        const rawCategory = categoryName || "Uncategorized";
        const displayCategory = translateCategory(categoryName, trFn);

        const item = {
            bind: bind,
            categoryName: categoryName,
            rawCategory: rawCategory,
            displayCategory: displayCategory,
            rawDescription: rawDesc,
            displayDescription: displayDesc,
            displayDescriptionLower: displayDesc.toLowerCase(),
            rawDescriptionLower: rawDesc.toLowerCase(),
            descPinyin: null,
            rawCategoryLower: rawCategory.toLowerCase(),
            displayCategoryLower: displayCategory.toLowerCase(),
            categoryPinyin: null,
        };

        if (!grouped[categoryName])
            grouped[categoryName] = [];
        grouped[categoryName].push(item);
    }

    if (hasUncategorized)
        orderedCategories.push("");

    const sections = [];
    for (let i = 0; i < orderedCategories.length; i++) {
        const cat = orderedCategories[i];
        const items = grouped[cat];
        if (!items || items.length === 0)
            continue;
        sections.push({
            categoryName: cat,
            rawCategory: cat || "Uncategorized",
            displayCategory: translateCategory(cat, trFn),
            icon: iconForCategory(cat),
            items: items,
        });
    }

    return sections;
}

function getDescPinyin(item) {
    if (item.descPinyin === null)
        item.descPinyin = extractPinyinIndex(item.displayDescription);
    return item.descPinyin;
}

function getCategoryPinyin(item) {
    if (item.categoryPinyin === null)
        item.categoryPinyin = extractPinyinIndex(item.displayCategory);
    return item.categoryPinyin;
}

// Evaluates a single token strictly against action description (primary) and category name (secondary).
// Key names/modifiers are intentionally excluded so behavior & pinyin search stays noise-free.
function scoreItemToken(item, token) {
    let best = 0;

    // Primary: action description (translated text, pinyin, original English text)
    best = Math.max(best, scorePlainText(item.displayDescriptionLower, token) * 1.25);
    best = Math.max(best, scorePlainText(item.rawDescriptionLower, token) * 1.1);
    best = Math.max(best, scorePinyinMatch(getDescPinyin(item), token) * 1.15);

    if (best === 0) {
        best = Math.max(best, scoreAcronym(item.rawDescriptionLower, token));
    }

    // Secondary: category name (translated text, pinyin, original English name)
    const catScore = Math.max(
        scorePlainText(item.displayCategoryLower, token),
        scorePlainText(item.rawCategoryLower, token) * 0.95,
        scorePinyinMatch(getCategoryPinyin(item), token) * 0.95
    ) * 0.55;

    return Math.max(best, catScore);
}

function filterCatalog(sections, query) {
    const normalized = normalizeQueryText(query);
    if (!normalized)
        return sections;

    const tokens = normalized.split(/\s+/).filter(t => t.length > 0);
    if (tokens.length === 0)
        return sections;

    const filteredSections = [];

    for (let i = 0; i < sections.length; i++) {
        const section = sections[i];
        const matchedItems = [];
        let maxSectionScore = 0;

        for (let j = 0; j < section.items.length; j++) {
            const item = section.items[j];
            let totalScore = 0;
            let allMatched = true;

            for (let k = 0; k < tokens.length; k++) {
                const s = scoreItemToken(item, tokens[k]);
                if (s <= 0) {
                    allMatched = false;
                    break;
                }
                totalScore += s;
            }

            if (allMatched) {
                matchedItems.push({ item: item, score: totalScore, originalIndex: j });
                if (totalScore > maxSectionScore)
                    maxSectionScore = totalScore;
            }
        }

        if (matchedItems.length > 0) {
            matchedItems.sort((a, b) => (b.score - a.score) || (a.originalIndex - b.originalIndex));
            filteredSections.push({
                categoryName: section.categoryName,
                rawCategory: section.rawCategory,
                displayCategory: section.displayCategory,
                icon: section.icon,
                items: matchedItems.map(entry => entry.item),
                score: maxSectionScore,
                originalIndex: i,
            });
        }
    }

    filteredSections.sort((a, b) => (b.score - a.score) || (a.originalIndex - b.originalIndex));
    return filteredSections;
}

// Greedy shortest-column masonry distribution to keep multi-column heights visually balanced.
function distributeIntoColumns(sections, columnCount) {
    const count = Math.max(1, Math.min(columnCount || 1, sections.length || 1));
    const columns = [];
    const heights = [];
    for (let i = 0; i < count; i++) {
        columns.push([]);
        heights.push(0);
    }

    for (let i = 0; i < sections.length; i++) {
        const section = sections[i];
        let minCol = 0;
        for (let c = 1; c < count; c++) {
            if (heights[c] < heights[minCol])
                minCol = c;
        }
        columns[minCol].push(section);
        // Header + vertical padding weight (~3 rows) + item rows
        heights[minCol] += 3.2 + section.items.length;
    }

    return columns;
}

function escapeHtml(text) {
    return String(text ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;");
}

// Highlights direct case-insensitive query token substrings inside description text using M3 primary color.
function highlightText(text, query, highlightColor) {
    const raw = String(text ?? "");
    const normalized = normalizeQueryText(query);
    if (!normalized)
        return escapeHtml(raw);

    const tokens = normalized.split(/\s+/).filter(t => t.length > 0);
    if (tokens.length === 0)
        return escapeHtml(raw);

    const lower = raw.toLowerCase();
    const ranges = [];
    for (let i = 0; i < tokens.length; i++) {
        const token = tokens[i];
        let start = 0;
        while (start < lower.length) {
            const idx = lower.indexOf(token, start);
            if (idx === -1)
                break;
            ranges.push([idx, idx + token.length]);
            start = idx + token.length;
        }
    }

    if (ranges.length === 0)
        return escapeHtml(raw);

    ranges.sort((a, b) => a[0] - b[0] || b[1] - a[1]);
    const merged = [ranges[0]];
    for (let i = 1; i < ranges.length; i++) {
        const prev = merged[merged.length - 1];
        const curr = ranges[i];
        if (curr[0] <= prev[1]) {
            if (curr[1] > prev[1])
                prev[1] = curr[1];
        } else {
            merged.push(curr);
        }
    }

    let html = "";
    let cursor = 0;
    const colorAttr = highlightColor || "#ffffff";
    for (let i = 0; i < merged.length; i++) {
        const seg = merged[i];
        if (seg[0] > cursor)
            html += escapeHtml(raw.substring(cursor, seg[0]));
        html += "<span style=\"color:" + colorAttr + ";font-weight:600;\">"
            + escapeHtml(raw.substring(seg[0], seg[1]))
            + "</span>";
        cursor = seg[1];
    }
    if (cursor < raw.length)
        html += escapeHtml(raw.substring(cursor));

    return html;
}
