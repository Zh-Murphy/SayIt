import type { Sample } from './learning'
export type Table = { fields: string[]; rows: Record<string, string>[]; source: string; target: string }
function csv(text: string, sep: string) {
  const rows: string[][] = []
  let row: string[] = [],
    v = '',
    inside = false
  const flush = () => {
    row.push(v.trim())
    v = ''
  }
  for (let i = 0; i < text.length; i++) {
    const c = text[i]
    if (c === '"') {
      if (inside && text[i + 1] === '"') {
        v += '"'
        i++
      } else if (inside || !v) inside = !inside
      else v += c
    } else if (!inside && c === sep) flush()
    else if (!inside && c === '\n') {
      flush()
      if (row.some(Boolean)) rows.push(row)
      row = []
    } else v += c
  }
  if (inside) throw Error('CSV')
  flush()
  if (row.some(Boolean)) rows.push(row)
  const fields = (rows.shift() ?? []).map((x, i) => x || 'column' + (i + 1))
  if (new Set(fields).size !== fields.length) throw Error('columns')
  return rows.map((r) => Object.fromEntries(fields.map((f, i) => [f, r[i] ?? ''])))
}
export function parseFile(name: string, input: string): Table {
  const text = input
    .replace(/^\uFEFF/, '')
    .replace(/\r\n?/g, '\n')
    .trim()
  const ext = name.split('.').pop()?.toLowerCase()
  let rows: Record<string, string>[] = []
  if (ext === 'csv' || ext === 'tsv') {
    rows = csv(text, ext === 'tsv' ? '\t' : ',')
  } else if (ext === 'json' || ext === 'jsonl' || ext === 'ndjson') {
    const json =
      ext === 'json'
        ? JSON.parse(text)
        : text
            .split('\n')
            .filter((l) => l.trim())
            .map((l) => JSON.parse(l))
    const data = Array.isArray(json) ? json : (Object.values(json ?? {}).find(Array.isArray) ?? [json])
    for (const o of data) {
      if (typeof o === 'string') rows.push({ text: o })
      else if (o && typeof o === 'object') {
        const fields = Object.entries(o).filter(([, v]) => typeof v === 'string') as [string, string][]
        if (fields.length) rows.push(Object.fromEntries(fields))
      }
    }
  } else if (ext === 'srt' || ext === 'vtt') {
    rows = text
      .split(/\n[ \t]*\n/)
      .map((block) => {
        const lines = block.split('\n'),
          i = lines.findIndex((l) => l.includes('-->'))
        return {
          text:
            i < 0
              ? ''
              : lines
                  .slice(i + 1)
                  .join(' ')
                  .replace(/<[^>]*>/g, '')
                  .trim(),
        }
      })
      .filter((r) => r.text)
  } else
    rows = text
      .split('\n')
      .map((t) => ({ text: t.trim() }))
      .filter((r) => r.text)
  const fields = [...new Set(rows.flatMap((row) => Object.keys(row)))]
  const pick = (list: string[]) =>
    list.map((f) => fields.find((k) => k.toLowerCase() === f)).find(Boolean) ?? ''
  const source =
    pick([
      'asrtext',
      'original',
      'transcript',
      'text',
      'content',
      '原文',
      '文本',
      '识别原文',
      '转写',
      '文字',
      '原始文本',
      '内容',
    ]) ||
    fields[0] ||
    ''
  const target = pick([
    'asrcorrectedtext',
    'corrected',
    'correction',
    'correctedtext',
    '修正',
    '纠正',
    '正确文本',
    '修订后',
  ])
  return { rows, fields, source, target: source === target ? '' : target }
}
export function examples(table: Table): Sample[] {
  const seen = new Map<string, number>()
  const out: Sample[] = []
  for (const row of table.rows) {
    const original = row[table.source]?.trim()
    if (!original) continue
    const corrected = table.target ? (row[table.target]?.trim() ?? '') : ''
    const k = JSON.stringify([original, corrected])
    const occurrence = 1 + (seen.get(k) ?? 0)
    seen.set(k, occurrence)
    out.push({ original, corrected, occurrence })
  }
  return out
}
