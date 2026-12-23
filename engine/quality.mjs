import { visibleText } from './subtitles.mjs';
import { groupTimedWords, DEFAULT_TIMED_WORD_GROUPING_POLICY } from '../shared/dust-wave-platform/packages/timed-text/src/word-grouping.js';

import { characterCount as length, inspectCaptions } from '../shared/dust-wave-platform/packages/timed-text/src/caption-metrics.js';
export { length };
export const protectedText = (text, format) => format === 'ass' ? /\{[^}]*\}|\\[nh]/.test(text) : /<[^>]*>/.test(text);
export function wrapOptions(text, limit = 42, maximumOptions = 12) {
  // Keep speaker turns, lyrics, markup and unspaced scripts intact. Report instead of guessing.
  if (/^\s*[-–—♪♫]/mu.test(text) || /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}]/u.test(text)) return [text];
  const flat = text.replace(/\n/g, ' ');
  if (length(flat) <= limit) return [flat];
  const spaces = [...flat.matchAll(/ /g)].map(m => m.index);
  const choices = [];
  for (const i of spaces) {
    const left = flat.slice(0, i), right = flat.slice(i + 1);
    const longest = Math.max(length(left), length(right));
    let cost = Math.max(0, longest - limit) * 100 + Math.abs(length(left) - length(right));
    if (/[,;:.!?]$/.test(left)) cost -= 16;
    if (/\b(the|a|an|de|del|el|la|los|las|un|una|y|and|to|of)$/iu.test(left)) cost += 35;
    choices.push({ index:i, cost });
  }
  return choices.length ? choices.sort((a,b) => a.cost-b.cost).slice(0,maximumOptions).map(c => flat.slice(0,c.index)+'\n'+flat.slice(c.index+1)) : [text];
}
export const wrap = (text, limit = 42) => wrapOptions(text, limit, 1)[0];

export function generatedCues(words, durationMs) {
  if (!words.length) throw new Error('No speech was recognized. Choose another audio track or check the audio language.');
  return groupTimedWords(words, { durationMs, policy: { ...DEFAULT_TIMED_WORD_GROUPING_POLICY, targetCharactersPerCue: 64, maximumCharactersPerCue: 84, maximumCueDurationMs: 6500 } })
    .map((c,i) => ({ id: `generated-${i+1}`, start:c.startsAtMs, end:c.endsAtMs, text:c.textMarkdown, style:'', lineage:[`generated-${i+1}`] }));
}

export function cleanCues(input, { format='srt', language='auto', cleanup=true, generated=false, durationMs=Infinity, fps=0 }={}) {
  const cues = [], changes = [], warnings = [];
  const comparison = text => text.replace(format === 'ass' ? /\\N/g : /\n/g, ' ');
  for (const original of input) {
    const c = { ...original, lineage:[...(original.lineage ?? [original.id])] };
    const prev = cues.at(-1);
    const continuous = prev && c.start <= prev.end + 100 && c.start >= prev.start;
    const plain = !protectedText(c.text,format) && !/^\s*[-–—♪♫\[]/mu.test(c.text);
    if (cleanup && continuous && plain && comparison(c.text) === comparison(prev.text) && c.style === prev.style) {
      prev.end = Math.max(prev.end,c.end); prev.lineage.push(...c.lineage); prev.continuous = true;
      changes.push({type:'merge',ids:prev.lineage,reason:'Identical continuous caption; full interval retained'}); continue;
    }
    if (cleanup && !protectedText(c.text,format)) {
      const before = c.text;
      c.text = wrap(format==='ass' ? c.text.replace(/\\N/g,'\n') : c.text);
      if (format==='ass') c.text=c.text.replace(/\n/g,'\\N');
      if (before!==c.text) changes.push({type:'wrap',id:c.id});
    }
    cues.push(c);
  }
  const cps = language === 'en' ? 20 : 17, gap = fps>0 ? 2000/fps : 80;
  for (let i=0;i<cues.length;i++) {
    const c=cues[i];
    if (generated) {
      const count=length(visibleText(c.text,format).replace(/\n/g,' '));
      const ideal=Math.max(833, count/cps*1000);
      const nextBoundary=(cues[i+1]?.start ?? durationMs+gap)-gap;
      c.end=Math.min(nextBoundary, durationMs, Math.max(c.end,Math.min(c.end+500,c.start+ideal)));
      c.end=Math.max(c.start+1,c.end);
    }
  }
  const measurements = inspectCaptions(cues.map(({start,end,text}) =>
    ({start,end,text:visibleText(text,format)})), durationMs);
  for (const [i, m] of measurements.entries()) {
    const c=cues[i], issues=[];
    if (m.lines>2 || m.longestLine>42) issues.push('Long caption: no reliable word boundary available for further subdivision');
    if (m.charactersPerSecond>cps) issues.push(`Reading speed exceeds ${cps} characters/second`);
    if (c.end-c.start<833) issues.push('Short display duration');
    if (c.end-c.start>7000 && !c.continuous) issues.push('Long display duration');
    if (m.outOfOrder) issues.push('Starts before an earlier caption');
    if (m.overlaps && format==='srt') issues.push('Overlaps another caption');
    if (m.outside) issues.push('Outside video timeline');
    if (issues.length) warnings.push({id:c.id,issues, start:c.start, lines:m.lines, longestLine:m.longestLine, charactersPerSecond:Math.round(m.charactersPerSecond*10)/10});
  }
  return {cues,changes,warnings};
}
