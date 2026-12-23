import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ADDON_NAME = 'QuestonPartySync';
const EXPECTED_INTERFACE = 16001;
const REQUIRED_HEADERS = ['Title', 'Notes', 'Author', 'Version', 'Dependencies', 'SavedVariables', 'IconTexture'];
const REQUIRED_PKG_IGNORES = ['Listing', 'tests', 'tools', '.github'];

const rootDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const dirCache = new Map();
const errors = [];
const warnings = [];

async function listDirCached(dir) {
  const resolved = path.resolve(dir);
  if (dirCache.has(resolved)) return dirCache.get(resolved);
  const entries = new Set(await fs.readdir(resolved));
  dirCache.set(resolved, entries);
  return entries;
}

async function existsExactCase(baseDir, relPath) {
  const baseResolved = path.resolve(baseDir);
  const target = path.resolve(baseResolved, relPath);
  const rel = path.relative(baseResolved, target);
  if (!rel || path.isAbsolute(rel) || rel.startsWith('..')) return false;
  let cursor = baseResolved;
  for (const seg of rel.split(path.sep).filter(Boolean)) {
    try {
      const entries = await listDirCached(cursor);
      if (!entries.has(seg)) return false;
      cursor = path.join(cursor, seg);
    } catch {
      return false;
    }
  }
  return true;
}

async function walkFiles(dir) {
  const out = [];
  for (const entry of await fs.readdir(dir, { withFileTypes: true })) {
    if (entry.name === '.git' || entry.name === '.release' || entry.name === 'node_modules') continue;
    const full = path.join(dir, entry.name);
    if (entry.isSymbolicLink()) continue;
    if (entry.isDirectory()) out.push(...await walkFiles(full));
    else out.push(full);
  }
  return out.sort();
}

function parseToc(text) {
  const interfaces = [];
  const entries = [];
  const metadata = {};
  for (const rawLine of text.replace(/\r\n/g, '\n').split('\n')) {
    const line = rawLine.trim();
    if (!line) continue;
    if (line.startsWith('##')) {
      const m = /^##\s*([^:]+?)\s*:\s*(.*)$/.exec(line);
      if (m) {
        const key = m[1].trim();
        const val = m[2].trim();
        metadata[key] = val;
        if (/^Interface(?:-[A-Za-z0-9_-]+)?$/i.test(key)) {
          for (const part of val.split(',')) {
            const num = Number(part.trim());
            if (Number.isInteger(num) && num > 0) interfaces.push({ key, value: num });
          }
        }
      }
      continue;
    }
    if (line.startsWith('#')) continue;
    const filePart = line.replace(/\s+\[[^\]]+\]\s*$/, '').trim();
    if (filePart) entries.push(filePart);
  }
  return { interfaces, entries, metadata };
}

function parseXmlRefs(xmlText) {
  const refs = [];
  for (const m of xmlText.matchAll(/<(Script|Include)\b[^>]*\bfile\s*=\s*["']([^"']+)["'][^>]*>/gi)) {
    refs.push({ tag: m[1], file: m[2].trim() });
  }
  return refs;
}

function stripLuaCommentsAndStrings(source) {
  let out = '';
  let i = 0;
  const longRe = /\[(=*)\[/y;
  while (i < source.length) {
    const c = source[i];
    if (source.startsWith('--', i)) {
      longRe.lastIndex = i + 2;
      const long = longRe.exec(source);
      if (long) {
        const close = `]${long[1]}]`;
        const end = source.indexOf(close, i + 2 + long[0].length);
        const stop = end < 0 ? source.length : end + close.length;
        out += source.slice(i, stop).replace(/[^\n]/g, ' ');
        i = stop;
      } else {
        const nl = source.indexOf('\n', i);
        const stop = nl < 0 ? source.length : nl;
        out += ' '.repeat(stop - i);
        i = stop;
      }
      continue;
    }
    longRe.lastIndex = i;
    const longStr = longRe.exec(source);
    if (longStr) {
      const close = `]${longStr[1]}]`;
      const end = source.indexOf(close, i + longStr[0].length);
      const stop = end < 0 ? source.length : end + close.length;
      out += ' ' + source.slice(i, stop).replace(/[^\n]/g, ' ');
      i = stop;
      continue;
    }
    if (c === '"' || c === "'") {
      i++;
      let buf = ' ';
      while (i < source.length) {
        if (source[i] === c) { i++; break; }
        if (source[i] === '\\') { buf += '  '; i += 2; continue; }
        buf += source[i] === '\n' ? '\n' : ' ';
        i++;
      }
      out += buf;
      continue;
    }
    out += c;
    i++;
  }
  return out;
}

function scanLua(text, relFile) {
  const stripped = stripLuaCommentsAndStrings(text);
  const lines = stripped.split('\n');
  lines.forEach((line, idx) => {
    const loc = `${relFile}:${idx + 1}`;
    if (line.includes('//')) errors.push(`${loc}: Lua 5.2+ integer division '//' is invalid in WoW Lua 5.1`);
    if (/\bgoto\s+[A-Za-z_]\w*/.test(line)) errors.push(`${loc}: Lua 5.2+ 'goto' statement is invalid in WoW Lua 5.1`);
    if (/::[A-Za-z_]\w*::/.test(line)) errors.push(`${loc}: Lua 5.2+ label '::...::' is invalid in WoW Lua 5.1`);
    if (/\btable\.unpack\b/.test(line)) warnings.push(`${loc}: 'table.unpack' is Lua 5.2+; WoW Lua 5.1 uses global 'unpack'`);
    if (/\b(?:CharacterFrame|SpellBookFrame|GameTooltip|PlayerFrame|TargetFrame|CompactUnitFrame\w*|ChatFrame\d*|ActionButton\d*)\s*:\s*SetScript\s*\(/.test(line)) {
      warnings.push(`${loc}: Direct ':SetScript' on Blizzard frame can taint or drop native handlers`);
    }
  });
}

function inspectTga(buf, relFile) {
  if (buf.length >= 4 && buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47) {
    errors.push(`${relFile}: File has PNG bytes inside a .tga file; export a real 32-bit TGA`);
    return;
  }
  if (buf.length < 18) {
    errors.push(`${relFile}: Truncated TGA header (${buf.length} bytes)`);
    return;
  }
  const imageType = buf[2];
  const width = buf.readUInt16LE(12);
  const height = buf.readUInt16LE(14);
  const bpp = buf[16];
  const isPow2 = n => n > 0 && (n & (n - 1)) === 0;
  if (!isPow2(width) || !isPow2(height) || width > 1024 || height > 1024) {
    errors.push(`${relFile}: TGA dimensions ${width}x${height} must be powers of two <= 1024x1024`);
  }
  if (bpp !== 32) {
    errors.push(`${relFile}: Expected 32-bit BGRA/RGBA TGA (found ${bpp}-bit)`);
  }
  if (imageType !== 2) {
    errors.push(`${relFile}: Expected uncompressed Type-2 TGA (found image type ${imageType})`);
  }
}

async function main() {
  const tocName = `${ADDON_NAME}.toc`;
  const tocPath = path.join(rootDir, tocName);
  const tocText = await fs.readFile(tocPath, 'utf8').catch(() => null);
  if (tocText === null) {
    errors.push(`Missing ${tocName} at repository root`);
  }

  let refsChecked = 0;
  const luaFiles = new Set();
  const xmlVisited = new Set();

  async function checkXml(xmlRelPath) {
    const normalized = xmlRelPath.replaceAll('\\', '/');
    if (xmlVisited.has(normalized)) return;
    xmlVisited.add(normalized);
    const fullXml = path.resolve(rootDir, normalized);
    const xmlText = await fs.readFile(fullXml, 'utf8').catch(() => null);
    if (xmlText === null) return;
    const xmlDir = path.dirname(fullXml);
    for (const ref of parseXmlRefs(xmlText)) {
      const refClean = ref.file.replaceAll('\\', '/');
      refsChecked++;
      if (!(await existsExactCase(xmlDir, refClean))) {
        errors.push(`${normalized}: Missing or wrong-case <${ref.tag}> file "${ref.file}"`);
        continue;
      }
      const childRel = path.relative(rootDir, path.resolve(xmlDir, refClean)).replaceAll('\\', '/');
      if (ref.tag.toLowerCase() === 'script' && childRel.toLowerCase().endsWith('.lua')) {
        luaFiles.add(childRel);
      } else if (ref.tag.toLowerCase() === 'include' && childRel.toLowerCase().endsWith('.xml')) {
        await checkXml(childRel);
      }
    }
  }

  if (tocText !== null) {
    const parsed = parseToc(tocText);
    if (!parsed.interfaces.some(i => i.value === EXPECTED_INTERFACE)) {
      errors.push(`${tocName}: Expected ## Interface: ${EXPECTED_INTERFACE}`);
    }
    for (const h of REQUIRED_HEADERS) {
      if (!parsed.metadata[h]) errors.push(`${tocName}: Missing ## ${h} header`);
    }
    const iconRaw = parsed.metadata.IconTexture;
    if (iconRaw) {
      const iconRel = iconRaw.replace(new RegExp(`^Interface(?:\\\\+|/+)AddOns(?:\\\\+|/+)${ADDON_NAME}(?:\\\\+|/+)`, 'i'), '').replaceAll('\\', '/');
      refsChecked++;
      const hasExact = (await existsExactCase(rootDir, iconRel))
        || (await existsExactCase(rootDir, `${iconRel}.tga`))
        || (await existsExactCase(rootDir, `${iconRel}.blp`));
      if (!hasExact) {
        errors.push(`${tocName}: Missing or wrong-case ## IconTexture "${iconRaw}"`);
      }
    }
    for (const entry of parsed.entries) {
      const rel = entry.replaceAll('\\', '/');
      refsChecked++;
      if (!(await existsExactCase(rootDir, rel))) {
        errors.push(`${tocName}: Missing or wrong-case TOC entry "${entry}"`);
        continue;
      }
      if (rel.toLowerCase().endsWith('.lua')) luaFiles.add(rel);
      else if (rel.toLowerCase().endsWith('.xml')) await checkXml(rel);
    }
  }

  const mediaRe = new RegExp(`Interface(?:\\\\+|/+)AddOns(?:\\\\+|/+)${ADDON_NAME}(?:\\\\+|/+)([^"'\\s<>\\r\\n]+)`, 'gi');
  for (const relLua of [...luaFiles].sort()) {
    const text = await fs.readFile(path.join(rootDir, relLua), 'utf8');
    scanLua(text, relLua);
    for (const m of text.matchAll(mediaRe)) {
      const rawMedia = m[1].replace(/\\\\/g, '/').replaceAll('\\', '/');
      refsChecked++;
      if (!(await existsExactCase(rootDir, rawMedia))) {
        errors.push(`${relLua}: Missing or wrong-case addon media path "${m[0]}"`);
      }
    }
  }

  const allFiles = await walkFiles(rootDir);
  let tgasChecked = 0;
  for (const full of allFiles) {
    if (!full.toLowerCase().endsWith('.tga')) continue;
    tgasChecked++;
    const rel = path.relative(rootDir, full).replaceAll('\\', '/');
    inspectTga(await fs.readFile(full), rel);
  }

  const pkgText = await fs.readFile(path.join(rootDir, '.pkgmeta'), 'utf8').catch(() => null);
  if (pkgText === null) {
    errors.push('Missing .pkgmeta at repository root');
  } else {
    if (!new RegExp(`^package-as:\\s*${ADDON_NAME}\\s*$`, 'm').test(pkgText)) {
      errors.push(`.pkgmeta: Must declare "package-as: ${ADDON_NAME}"`);
    }
    for (const ignored of REQUIRED_PKG_IGNORES) {
      const esc = ignored.replace('.', '\\.');
      if (!new RegExp(`^\\s*-\\s*${esc}\\s*$`, 'm').test(pkgText)) {
        errors.push(`.pkgmeta: Must ignore "${ignored}"`);
      }
    }
  }

  console.log(`Validated ${ADDON_NAME}: ${luaFiles.size} Lua file(s), ${refsChecked} reference(s), ${tgasChecked} TGA texture(s).`);
  for (const w of warnings) console.log(`WARN: ${w}`);
  for (const e of errors) console.error(`ERROR: ${e}`);
  if (errors.length > 0) process.exitCode = 1;
}

await main();
