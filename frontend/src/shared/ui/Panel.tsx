import type { PropsWithChildren } from 'react'

type PanelProps = PropsWithChildren<{ className?: string }>

export function Panel({ children, className = '' }: PanelProps) {
  return <section className={'panel ' + className}>{children}</section>
}
