import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register, Timer } from 'claude-code'

import type { Service, Status, Ticket } from '../types'
import { duration, isOpen, lastRun, summary, tokens } from './log'

const PANE = { id: 'brigade-pass', title: 'The pass' }
const COLOR: Partial<Record<Status, string>> = {
  'at the pass': 'warning',
  refire: 'warning',
  ready: 'success',
  "86'd": 'error',
}

const service = atom({ plugin: 'brigade', key: 'service' } as const, null, { shape: 'service-1' })

/** The log of the repo the session is in, also when it started in a subfolder. */
async function readLog($: EngineInterface): Promise<string | null> {
  let dir = await $.session.root()
  for (;;) {
    const path = `${dir}/.brigade/runs/log.csv`
    if (await $.fs.exists(path)) return $.fs.read(path)
    const up = dir.slice(0, dir.lastIndexOf('/'))
    if (up === dir || up === '') return null
    dir = up
  }
}

/** Reads log and agents, stores what the drawings show, answers before and after. */
async function refresh($: EngineInterface): Promise<{ before: Service | null; after: Service | null }> {
  const before = await read($, service)
  const last = lastRun((await readLog($)) ?? '')
  if (last === null) return { before, after: null }

  const counted: Service['tokens'] = before?.run === last.run ? { ...before.tokens } : {}
  for (const agent of await $.agent.list()) {
    const id = /\bticket\s+#?([\w-]+)/i.exec(agent.description)?.[1]
    const ticket = last.tickets.find(t => t.id === id)
    // The same ticket number in an earlier run is another ticket. The log counts whole seconds.
    if (ticket && agent.startTime >= ticket.startedAt) {
      counted[agent.id] = { ticket: ticket.id, count: agent.tokenCount }
    }
  }
  const after: Service = { ...last, tokens: counted, now: await $.clock.now() }
  await update($, service, () => after)

  return { before, after }
}

let timer: Timer | undefined

/** Follows the run until every ticket is served or 86'd. */
async function follow($: EngineInterface) {
  const { before, after } = await refresh($)
  if (after === null) return

  const was = new Map(before?.run === after.run ? before.tickets.map(t => [t.id, t.status]) : [])
  for (const ticket of after.tickets) {
    if (ticket.status === "86'd" && was.get(ticket.id) !== "86'd") {
      $.ui.toast(`Ticket ${ticket.id} is 86'd: it needs you`, { timeoutMs: 10_000 })
    }
  }
  if (after.tickets.some(isOpen)) {
    timer ??= $.clock.every(5000, () => void follow($).catch(() => {}))

    return
  }
  timer?.cancel()
  timer = undefined
  if (before?.run === after.run && before.tickets.some(isOpen)) {
    $.ui.toast(`Service complete: ${summary(after.tickets)}`)
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({ name: 'brigade-pane', description: 'Show the tickets of the last brigade run' })
    // After a reload the timer is gone: pick up a run this session was following.
    if ((await read($, service))?.tickets.some(isOpen)) await follow($).catch(() => {})

    return next(e)
  })

  on('command.run', { command: 'brigade-pane' }, async $ => {
    await follow($)
    const after = await read($, service)
    if (after === null) return { text: 'No brigade run in this repo yet.' }
    await $.ui.open(PANE)

    return { text: `Run ${after.run}: ${summary(after.tickets)}` }
  })

  on('tool.call', { tool: 'Bash' }, async ($, e, next) => {
    const ran = await next(e)
    if (!e.command.includes('station.sh')) return ran

    // The pane is a view: whatever goes wrong here, the call's result stands.
    try {
      const before = await read($, service)
      await follow($)
      const after = await read($, service)
      // Once per run, so a pane the person closed stays closed.
      if (after && after.run !== before?.run) await $.ui.open(PANE)
    } catch (err) {
      $.ui.log(`pane: ${err}`, { to: 'debug' })
    }

    return ran
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const now = await read($, service)
    if (e.props.hasSurvey || !now?.tickets.some(isOpen)) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)

    return (
      <Box gap="sm">
        <Text dimColor>Brigade: {summary(now.tickets)}</Text>
        <Button key="open" label="Show" onPress={() => $.ui.open(PANE)} />
      </Box>
    )
  })

  on('ui.render', { component: 'Pane', requestId: PANE.id }, async ($, e) => {
    const { Box, Text } = $.ui.resolve(e)
    const now = await read($, service)
    if (now === null) return <Text dimColor>No brigade run yet.</Text>

    const details = (ticket: Ticket) => {
      const used = Object.values(now.tokens)
        .filter(t => t.ticket === ticket.id)
        .reduce((sum, t) => sum + t.count, 0)

      return [
        ticket.model,
        ticket.risk === 'high' && 'high risk',
        ticket.refires > 0 && `${ticket.refires} ${ticket.refires === 1 ? 'refire' : 'refires'}`,
        duration((ticket.endedAt ?? now.now) - ticket.startedAt),
        used > 0 && `${tokens(used)} tokens`,
      ].filter(Boolean).join(' · ')
    }

    return (
      <Box flexDirection="column" gap="sm">
        <Text dimColor>{now.run}: {summary(now.tickets)}</Text>
        {now.tickets.map(ticket => (
          <Box key={ticket.id} flexDirection="column">
            <Box justifyContent="space-between" gap="sm">
              <Text bold wrap="truncate">{ticket.id}{ticket.title && ` ${ticket.title}`}</Text>
              <Text color={COLOR[ticket.status]} dimColor={ticket.status === 'served'}>{ticket.status}</Text>
            </Box>
            <Text dimColor>{details(ticket)}</Text>
          </Box>
        ))}
      </Box>
    )
  })
}
