import { expect, mock, test } from 'claude-code/testing'

import { duration, lastRun, summary } from '../hooks/log'

const T0 = Date.parse('2026-12-22T10:00:00Z')
const at = (s: number) => new Date(T0 + s * 1000).toISOString().replace('.000', '')
const HEAD = 'time,run,ticket,event,sha,risk,model,title'
const OPEN = [HEAD, `${at(0)},r1,1,open,aaa,,haiku,Slug`, `${at(0)},r1,2,open,aaa,,haiku,Auth`]
const PANE = {
  plugin: 'brigade',
  component: 'Pane',
  requestId: 'brigade-pass',
  props: { title: 'The pass', isFocused: false, bodyColumns: 40, placement: 'dock', scroll: { offset: 0, bodyRows: 20 }, view: {} },
} as const
const SURFACES = ['terminal', 'desktop', 'vscode', 'mobile'] as const

test('the log becomes tickets', () => {
  const log = [
    `${at(0)},old,1,open,aaa,,opus,Old`,
    ...OPEN,
    `${at(60)},r1,1,pass,bbb,standard,,`,
    `${at(70)},r1,1,REFIRE,bbb,,,`,
    `${at(72)},r1,1,REFIRE,bbb,,,`, // the second pass on the same plate
    `${at(75)},r1,1,pass,bbb,standard,,`, // same commit read again: still a refire
    `${at(90)},r1,2,pass,ccc,high,,`,
    `${at(95)},r1,2,86D,ccc,,,`,
    'half a li',
  ].join('\n')
  const last = lastRun(log)
  expect(last?.run).toBe('r1')
  expect(last?.tickets.map(t => [t.id, t.title, t.model, t.risk, t.status, t.refires])).toEqual([
    ['1', 'Slug', 'haiku', 'standard', 'refire', 1],
    ['2', 'Auth', 'haiku', 'high', "86'd", 0],
  ])
  expect(summary(last!.tickets)).toBe("1 cooking · 1 86'd")
  expect(lastRun('')).toBe(null)
  expect(lastRun(HEAD)).toBe(null)
  expect([duration(59_999), duration(65_000), duration(3_720_000)]).toEqual(['59s', '1m 05s', '1h 02m'])
})

test('a run is followed from the first station to the last merge', async ($, on) => {
  let log = OPEN.join('\n')
  const opened: string[] = []
  const toasts: (string | undefined)[] = []
  const clock = mock.clock(on, { now: T0 + 65_000 })
  on('session.root', () => ({ value: '/repo/packages/web' }))
  on('fs.exists', (_, e) => ({ value: e.path === '/repo/.brigade/runs/log.csv' }))
  on('fs.read', () => ({ value: log }))
  on('agent.list', () => ({
    value: [
      { id: 'a', description: 'Cook ticket 1: slug', startTime: T0 + 1000, tokenCount: 12_000 },
      { id: 'b', description: 'Pass ticket 1', startTime: T0 + 50_000, tokenCount: 3_000 },
      { id: 'c', description: 'Cook ticket 1 of an earlier run', startTime: T0 - 9000, tokenCount: 90_000 },
    ] as never,
  }))
  on('ui.open', (_, e) => { opened.push(e.id); return { value: { isPlaced: true } } })
  on('ui.toast', (_, e) => { toasts.push(e.text); return { value: undefined } })
  on('tool.call', () => ({ result: {} }))
  on('ui.render', ($, e) => { const { Text } = $.ui.resolve(e); return <Text>engine</Text> })
  const station = () => $.tool.call({ tool: 'Bash', command: 'bash /x/scripts/station.sh open r1 1' })

  await $.tool.call({ tool: 'Bash', command: 'ls' })
  expect(opened).toEqual([])

  await station()
  await station()
  expect(opened).toEqual(['brigade-pass']) // once per run

  for (const surface of SURFACES) {
    const ui = await $.ui.mount({ ...PANE, surface })
    expect((await ui.find({ type: 'Text', text: /15k/ }))?.text).toBe('haiku · 1m 05s · 15k tokens')
    expect((await ui.find({ type: 'Text', text: /Auth/ }))?.text).toBe('2 Auth')
    await ui.unmount()
  }

  const BAND = { plugin: 'brigade', component: 'AbovePrompt', props: { hasSurvey: false, bodyColumns: 80 } } as never
  let band = await $.ui.mount({ ...(BAND as object), surface: 'desktop' } as never)
  expect((await band.find({ type: 'Text', text: /cooking/ }))?.text).toBe('Brigade: 2 cooking')
  await band.press({ key: 'open' })
  expect(opened.length).toBe(2)
  await band.unmount()

  // The chef's CLI cooks raise no event here: the timer sees the log move.
  log += `\n${at(80)},r1,1,pass,bbb,standard,,\n${at(90)},r1,1,merged,bbb,,,\n${at(95)},r1,2,86D,ccc,,,`
  await clock.advance(5000)
  expect(toasts).toEqual(["Ticket 2 is 86'd: it needs you", "Service complete: 1 served · 1 86'd"])
  await clock.advance(20_000)
  expect(toasts.length).toBe(2)
  band = await $.ui.mount({ ...(BAND as object), surface: 'desktop' } as never)
  expect((await band.find({ type: 'Text' }))?.text).toBe('engine') // nothing open, no line
  await band.unmount()
})

test('a failure in the pane leaves the call alone', async ($, on) => {
  on('session.root', () => ({ value: '/repo' }))
  on('fs.exists', () => ({ value: true }))
  on('fs.read', () => ({ deny: 'no' }))
  on('tool.call', () => ({ result: { stdout: 'ok' } as never }))
  const ran = await $.tool.call({ tool: 'Bash', command: 'station.sh diff r1 1' })
  expect(ran.deny).toBe(undefined)
  expect(ran.result).toEqual({ stdout: 'ok' })
})
