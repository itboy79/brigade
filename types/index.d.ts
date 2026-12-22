export type Status = 'cooking' | 'at the pass' | 'refire' | 'ready' | "86'd" | 'served'

export type Ticket = {
  id: string
  title: string
  model: string
  risk: string
  status: Status
  refires: number
  startedAt: number
  /** When it was served or 86'd; null while it is still open. */
  endedAt: number | null
}

export type Service = {
  run: string
  tickets: Ticket[]
  /** Tokens per agent id: kept here because a finished agent leaves the list. */
  tokens: Record<string, { ticket: string; count: number }>
  now: number
}

declare module 'claude-code' {
  interface PluginState {
    brigade: { service: Shaped<Service | null> }
  }
}
