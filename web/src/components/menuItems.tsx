import type { ResolvedLink } from '../lib/services'
import type { MenuItem } from './Menu'
import { ServiceBadge } from './ServiceBadge'

/** Menu entries that open an item in each music service. */
export function linkMenuItems(links: ResolvedLink[]): MenuItem[] {
  return links.map((l) => ({
    id: l.serviceId,
    label: l.name,
    href: l.url,
    icon: <ServiceBadge color={l.color} short={l.short} size={18} />,
    hint: l.exact ? 'Direct' : undefined,
  }))
}
