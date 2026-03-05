// Shared type definitions for avnmac – AVNM Security Admin Rules as Code

@export()
@description('A single security admin rule definition')
type adminRuleType = {
  @description('Rule name')
  name: string

  @description('Rule description (max 140 chars)')
  description: string?

  @minValue(1)
  @maxValue(4096)
  @description('Priority (1–4096, lower = higher priority)')
  priority: int

  @description('Access action')
  access: 'Allow' | 'Deny' | 'AlwaysAllow'

  @description('Traffic direction')
  direction: 'Inbound' | 'Outbound'

  @description('Network protocol')
  protocol: 'Tcp' | 'Udp' | 'Icmp' | 'Esp' | 'Any' | 'Ah'

  @description('Source address prefixes')
  sources: {
    addressPrefix: string
    addressPrefixType: 'IPPrefix' | 'ServiceTag'
  }[]?

  @description('Destination address prefixes')
  destinations: {
    addressPrefix: string
    addressPrefixType: 'IPPrefix' | 'ServiceTag'
  }[]?

  @description('Source port ranges')
  sourcePortRanges: string[]?

  @description('Destination port ranges')
  destinationPortRanges: string[]?
}

@export()
@description('A rule collection with its admin rules')
type ruleCollectionType = {
  @description('Rule collection name')
  name: string

  @description('Rule collection description')
  description: string?

  @description('Network group names this collection applies to (resolved to IDs at deployment time)')
  networkGroupNames: string[]

  @description('Admin rules in this collection')
  rules: adminRuleType[]
}
