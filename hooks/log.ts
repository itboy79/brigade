import type { Status, Ticket } from '../types'

const STATUS: Record<string, Status> = {
  open: 'cooking',
  pass: 'at the pass',
  REFIRE: 'refire',
  APPROVE: 'ready',
  '86D': "86'd",
  merged: 'served',
}

export const isOpen = (ticket: Ticket) => ticket.endedAt === null

/** The tickets of the last run in .brigade/runs/log.csv, in opening order. */
export function lastRun(csv: string): { run: string; tickets: Ticket[] } | null {
  const rows = csv
    .split('\n')
    .map(line => line.split(','))
    .filter(row => row.length === 8 && Number.isFinite(Date.parse(row[0]!)))
  const run = rows.at(-1)?.[1]
  if (run === undefined) return null

  const tickets = new Map<string, Ticket>()
  const judged = new Map<string, string>()

  for (const [time, , id, event, sha, risk, model, title] of rows.filter(r => r[1] === run) as string[][]) {
    const status = STATUS[event!]
    // Reading again the diff of a commit already judged changes nothing.
    if (!status || (event === 'pass' && judged.get(id!) === sha)) continue
    if (event === 'APPROVE' || event === 'REFIRE' || event === '86D') judged.set(id!, sha!)

    const at = Date.parse(time!)
    const known = tickets.get(id!)
    tickets.set(id!, {
      id: id!,
      title: title || known?.title || '',
      model: model || known?.model || '',
      risk: risk || known?.risk || '',
      status,
      // Two passes saying REFIRE on one plate are one refire.
      refires: (known?.refires ?? 0) + (event === 'REFIRE' && known?.status !== 'refire' ? 1 : 0),
      startedAt: known?.startedAt ?? at,
      endedAt: status === 'served' || status === "86'd" ? at : null,
    })
  }

  return { run, tickets: [...tickets.values()] }
}

export function summary(tickets: Ticket[]): string {
  const count = (...of: Status[]) => tickets.filter(t => of.includes(t.status)).length
  const parts: [number, string][] = [
    [count('cooking', 'refire'), 'cooking'],
    [count('at the pass'), 'at the pass'],
    [count('ready'), 'ready'],
    [count('served'), 'served'],
    [count("86'd"), "86'd"],
  ]

  return parts.filter(([n]) => n > 0).map(([n, word]) => `${n} ${word}`).join(' · ')
}

export function duration(ms: number): string {
  const s = Math.max(0, Math.floor(ms / 1000))
  if (s < 60) return `${s}s`
  if (s < 3600) return `${Math.floor(s / 60)}m ${String(s % 60).padStart(2, '0')}s`

  return `${Math.floor(s / 3600)}h ${String(Math.floor((s % 3600) / 60)).padStart(2, '0')}m`
}

export const tokens = (n: number) => (n < 1000 ? `${n}` : `${Math.round(n / 1000)}k`)
