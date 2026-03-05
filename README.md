# avnmac: Azure Virtual Network Manager (AVNM) Security Admin Rules as Code

> **Purpose**: Stand up a sandbox that manages **Security Admin Rules** in **Azure Virtual Network Manager (AVNM)** using repeatable, version-controlled "policy-as-code" workflows (IaC + review + deployment).  
> **Scale context**: Designed as a **scalable model** for a **multi-tenant** enterprise with **multiple Entra ID tenants** and Azure Landing Zones. A single repository holds **shared baseline rules** and **per-tenant exceptions**, compiled into Bicep deployments.

---

## 1. What this sandbox covers

AVNM lets you centrally manage network security at scale by applying a **Security Admin configuration** (with rule collections and rules) to **network groups** within a defined **scope** (subscriptions and/or management groups). Security Admin Rules are evaluated **before** NSG rules and support actions **Allow**, **Always Allow**, and **Deny**. See [Security Admin Rules overview](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-security-admins).

This sandbox validates:
- **Multi-tenant governance**: One repo with shared corporate baselines enforced across 3 Entra ID tenants, each with its own AVNM instance.
- **Exception framework**: Tenant teams submit exception YAMLs via PR; baseline rules cannot be overridden without approval.
- **Rule semantics**: How Allow vs AlwaysAllow vs Deny behave relative to NSGs (e.g., termination of evaluation on Deny/AlwaysAllow).
- **Deployment discipline**: One Security Admin configuration per region; multiple rule sets achieved via multiple **rule collections** in the configuration.
- **Data transfer security**: Baseline deny rules block insecure protocols (RDP, SSH, SMB, Telnet, FTP, HTTP) across all VNets.
- **Dynamic compliance**: Azure Policy automatically enrolls new VNets into the correct network groups based on tags.
- **Compilation pipeline**: YAML configs are compiled into `.bicepparam` files — tenant teams work with simple YAML, not Bicep syntax.

---

## 2. Non-goals (explicitly out of scope)

- Replacing all existing NSGs or redesigning the entire network topology.
- Production rollout or formal change-management; this repository is a **sandbox**.
- Creating organization-wide routing or connectivity topologies (mesh / hub-spoke) beyond what is needed to validate Security Admin Rules. See [AVNM overview](https://learn.microsoft.com/en-us/azure/virtual-network-manager/overview).
- Identity and access lifecycle management (Entra ID, PIM, JML).
- Backup, patching, or vulnerability scanning — these are platform-level concerns.

---

## 3. Key AVNM concepts (glossary)

- **Network Manager**: AVNM instance created in a region with a defined scope; it can deploy configurations (Connectivity, SecurityAdmin, Routing) across grouped resources within that scope. See [Network Manager scope](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-network-manager-scope).
- **Network Groups**: Logical containers of VNets (static membership or dynamic via Azure Policy). See [Azure Policy integration](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-azure-policy-integration).
- **Security Admin Configuration**: Container for rule collections and rules that can be deployed to target regions. See [Security Admin Rules overview](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-security-admins).
- **Rule Collection**: Binds one set of admin rules to one or more network groups. See [Rule Collections template reference](https://learn.microsoft.com/en-us/azure/templates/microsoft.network/networkmanagers/securityadminconfigurations/rulecollections).
- **Security Admin Rule**: A single allow/deny policy evaluated at VNet level, higher priority than NSG rules. See [Security Admin Rules overview](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-security-admins).

---

## 4. Architecture (sandbox reference design)

**High-level flow**
1. Create an **AVNM Network Manager** with SecurityAdmin enabled, scoped to the **landing-zone management group** (scalable model). See [Network Manager scope](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-network-manager-scope).
2. Create **Network Groups** for logical segments (e.g., "All-VNets", "Prod", "NonProd"). Membership is **dynamic** via Azure Policy (`Microsoft.Network.Data` mode) with distinct conditions per group:
   - **ng-all-vnets**: all VNets (type match)
   - **ng-prod**: VNets tagged `environment=prod`
   - **ng-nonprod**: VNets tagged `environment≠prod`
   See [Azure Policy integration](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-azure-policy-integration).
3. Create a **Security Admin Configuration** and one or more **Rule Collections** applied to those groups.
4. Add **Security Admin Rules** in each collection to enforce baseline guardrails (deny RDP, SSH, SMB, Telnet, FTP, HTTP inbound; deny outbound Internet for prod). See [Block high-risk ports](https://learn.microsoft.com/en-us/azure/virtual-network-manager/how-to-block-high-risk-ports).
5. **Commit** the configuration to one or more target regions. AVNM uses an eventual consistency model; rules apply after a short propagation delay. See [Deployments in AVNM](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-deployments).

**Rule evaluation model**
- Security Admin Rules are evaluated **before** NSGs.
- **Allow** continues evaluation to NSGs; **Always Allow** or **Deny** terminates evaluation at the Security Admin layer.

See [Security Admin Rules overview](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-security-admins) for the full evaluation flow.

---

## 5. Success criteria

A. **Central guardrail works at scale**
- A single Security Admin rule can be applied to all VNets in the sandbox network group ("baseline"). See [Use cases](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-use-cases).

B. **Exception pattern validated**
- Demonstrate blocking a high‑risk port broadly, and implementing an exception where required for approved management flows.

C. **Prod/NonProd differentiation**
- Production VNets have stricter rules (e.g., deny outbound Internet) that do not apply to non-prod.
- Dynamic group membership via Azure Policy correctly separates environments using tags.

D. **Operational visibility**
- Show how to view applied Security Admin configurations/rules on a VNet and verify expected enforcement. See [View applied configurations](https://learn.microsoft.com/en-us/azure/virtual-network-manager/how-to-view-applied-configurations).

E. **Deployments are reproducible**
- Re-apply the same configuration from code without manual drift.
- What-if preview available before every deployment (`deploy.sh -w`).

F. **Audit trail**
- All changes go through GitHub PRs with required reviewers (CI/CD pipeline enforces this).
- Diagnostic settings forward Network Manager logs to Log Analytics.

---

## 6. Repo structure

```
/README.md
/.github/
  /workflows/
    deploy.yml                # Orchestrator – fans out to deploy-tenant.yml per tenant
    deploy-tenant.yml         # Reusable workflow: compile → lint → what-if → deploy
/shared/
  baseline-rules.yaml        # Corporate baseline rules (enforced on ALL tenants)
  exception-schema.yaml       # Schema docs for exception request YAMLs
/tenants/
  /tenant-a/
    tenant.yaml               # Tenant A settings (MG, region, OIDC, tags)
    compiled.bicepparam        # Auto-generated – do not edit
    /exceptions/
      mgmt-ssh.yaml           # Exception: SSH from management subnet
  /tenant-b/
    tenant.yaml
    compiled.bicepparam
    /exceptions/
      mgmt-ssh.yaml
  /tenant-c/
    tenant.yaml
    compiled.bicepparam
    /exceptions/
      jumpbox-rdp.yaml        # Exception: RDP from jumpbox subnet (non-prod only)
/infra/
  /bicep/
    main.bicep               # Orchestration – calls modules, builds name→ID map
    types.bicep              # Shared type definitions (adminRuleType, ruleCollectionType)
    /modules/
      networkManager.bicep     # Network Manager + network groups (MG-scoped)
      securityConfig.bicep     # Security Admin Configuration + rule collection loop
      ruleCollection.bicep     # Single rule collection + its admin rules
      dynamicGroupPolicy.bicep # Azure Policy for dynamic VNet membership
      diagnostics.bicep        # Diagnostic settings → Log Analytics
      rbacRole.bicep           # Custom RBAC role for AVNM operators
/scripts/
  compile.py                  # YAML → .bicepparam compiler
  deploy.sh                  # Deploy Bicep + optional policy + multi-region commit
```

### Volume structure design

The repo follows a **three-volume, policy-as-code** layout that separates concerns into distinct directories:

#### `shared/` — Corporate baseline (enforced everywhere)
- `baseline-rules.yaml` defines security rules applied to **all tenants** uniformly (deny RDP, SSH, SMB, Telnet, FTP, HTTP inbound; deny outbound Internet for prod). Priorities 1–999 are reserved for baseline rules.
- `exception-schema.yaml` documents the contract and schema for tenant exception requests.

A single source of truth for corporate security guardrails. No tenant can modify or skip baseline rules — they can only *add* exceptions through the governed PR process.

#### `tenants/<tenant>/` — Per-tenant configuration & exceptions
Each tenant folder contains:
- **`tenant.yaml`** — identity, region, resource group, AVNM instance name, tags. Defines *where* and *how* this tenant deploys.
- **`tenant.local.yaml`** (gitignored) — environment-specific secrets (subscription IDs, management group IDs, Log Analytics workspace). Kept out of version control.
- **`exceptions/*.yaml`** — approved rule overrides (e.g., `AlwaysAllow` SSH from a management subnet). Each exception carries an `approval` reference and uses priorities ≥ 1000 to avoid collisions with the baseline.
- **`compiled.bicepparam`** (auto-generated) — the compilation output. Never hand-edited.

This structure provides **multi-tenant isolation** (each tenant has its own AVNM instance, OIDC credentials, and GitHub environment gate), a **governed exception flow** (tenant teams self-serve exceptions via YAML + PR with required security review), and **secrets separation** (`tenant.local.yaml` keeps environment-specific values out of the repo).

#### `infra/bicep/` — Infrastructure modules
- `main.bicep` orchestrates all modules and resolves network group names → resource IDs.
- `types.bicep` defines shared Bicep user-defined types.
- `modules/` contains single-responsibility modules mirroring the Azure resource hierarchy (Network Manager → Security Config → Rule Collection → Rule).

Rules are completely **data-driven** — the Bicep code never changes when rules change. Adding a rule is a YAML edit, not a code change.

#### `scripts/` — Compilation & deployment glue
- `compile.py` merges `shared/baseline-rules.yaml` + `tenant.yaml` + `exceptions/*.yaml` → `compiled.bicepparam`.
- `deploy.sh` wraps `az deployment` with what-if preview, multi-region commit, and AVNM-specific steps.

### Design rationale

| Goal | How the structure achieves it |
|------|-------------------------------|
| **Enforce corporate baseline everywhere** | Baseline lives in `shared/`, compiled into every tenant automatically — impossible to skip. |
| **Tenant self-service with guardrails** | Exception YAMLs are schema-validated, priority-banded (≥ 1000), and require PR approval. |
| **Multi-tenant isolation** | Separate folders, OIDC credentials, and GitHub environments — no cross-tenant blast radius. |
| **Developer ergonomics** | Tenant teams author simple YAML, never touching Bicep. `compile.py` translates to Bicep params. |
| **Separation of code vs. data** | `infra/bicep/` is stable code; `shared/` and `tenants/` are data that flows through it. |
| **Auditability** | Every change is a PR with diff; compiled output is deterministic and committed for traceability. |
| **Secret hygiene** | `tenant.local.yaml` (gitignored) isolates environment-specific values from version-controlled config. |

In summary, the volume structure implements a **layered policy merge** pattern — shared baseline ∪ tenant config ∪ tenant exceptions → deterministic IaC deployment — designed as a scalable model for multi-tenant governance.

### Domain model

The following entities and relationships define the system's domain. YAML config files and Bicep modules map directly onto these concepts.

#### Entities

| Entity | Description | Source |
|--------|-------------|--------|
| **Tenant** | An Entra ID tenant with its own landing zone, AVNM instance, OIDC credentials, and deployment target (region, resource group). Owns exactly one Network Manager. | `tenants/<tenant>/tenant.yaml` + `tenant.local.yaml` |
| **Baseline** | Singleton set of corporate security rule collections and network group definitions enforced on every tenant. Priorities 1–999. | `shared/baseline-rules.yaml` |
| **Exception** | A tenant-scoped rule override approved via PR. Contains one or more rule collections with priorities ≥ 1000. Carries an approval reference. | `tenants/<tenant>/exceptions/*.yaml` |
| **Compiled Params** | The deployment artifact produced by merging Baseline + Tenant config + Exceptions. Expressed as a `.bicepparam` file. | `tenants/<tenant>/compiled.bicepparam` |
| **Network Manager** | Azure AVNM instance scoped to a management group (or subscription list). Has `SecurityAdmin` scope access. | `modules/networkManager.bicep` |
| **Network Group** | Logical container of VNets within AVNM. Membership is dynamic (Azure Policy) or static. | `modules/networkManager.bicep` |
| **Security Admin Configuration** | Container deployed to target regions. Holds one or more rule collections. Only one per region. | `modules/securityConfig.bicep` |
| **Rule Collection** | Binds a set of admin rules to one or more network groups. References groups by name; IDs resolved at deploy time. | `modules/ruleCollection.bicep` |
| **Security Admin Rule** | A single network policy (Allow / Deny / AlwaysAllow) evaluated before NSGs. Defined by priority, direction, protocol, sources, destinations, and port ranges. | `types.bicep` → `adminRuleType` |
| **Dynamic Group Policy** | Azure Policy (`Microsoft.Network.Data` mode) that auto-enrols matching VNets into a network group based on tag conditions. | `modules/dynamicGroupPolicy.bicep` |
| **RBAC Role** | Custom least-privilege role (`AVNM Security Admin Operator`) assigned to a per-tenant Entra ID group. | `modules/rbacRole.bicep` |
| **Diagnostics** | Log Analytics integration — forwards Network Manager logs for audit and troubleshooting. | `modules/diagnostics.bicep` |

#### Relationships

```
Baseline 1────* Network Group (definition)
Baseline 1────* Rule Collection (template)
Exception 1────* Rule Collection (template)

Tenant 1────1 Network Manager
Network Manager 1────* Network Group
Network Manager 1────1 Security Admin Configuration
Security Admin Configuration 1────* Rule Collection
Rule Collection *────* Network Group  (via networkGroupNames → ID resolution)
Rule Collection 1────* Security Admin Rule

Network Group 1────0..1 Dynamic Group Policy
Network Manager 1────0..1 Diagnostics
Network Manager 1────0..1 RBAC Role

Compilation:  Baseline ∪ Tenant ∪ Exceptions  ──►  Compiled Params
Deployment:   Compiled Params  ──►  Network Manager + Security Admin Configuration
```

#### Compilation pipeline (data flow)

```
┌──────────────────────┐   ┌──────────────────────┐   ┌──────────────────────┐
│  shared/             │   │  tenants/<t>/         │   │  tenants/<t>/        │
│  baseline-rules.yaml │   │  tenant.yaml          │   │  exceptions/*.yaml   │
│  (rule collections,  │   │  tenant.local.yaml    │   │  (AlwaysAllow rules, │
│   network groups)    │   │  (region, MG, OIDC,   │   │   priorities ≥ 1000, │
│  priorities 1–999    │   │   Log Analytics)      │   │   approval ref)      │
└─────────┬────────────┘   └─────────┬────────────┘   └─────────┬────────────┘
          │                          │                          │
          └──────────────────────────┼──────────────────────────┘
                                     │
                              compile.py
                        (merge, expand defaults,
                       check priority collisions)
                                     │
                                     ▼
                     ┌──────────────────────────────┐
                     │  compiled.bicepparam          │
                     │  (data-driven Bicep params)   │
                     └──────────────┬───────────────┘
                                    │
                               deploy.sh
                        (az deployment, what-if,
                         AVNM commit to regions)
                                    │
                                    ▼
                      ┌─────────────────────────────┐
                      │  Azure AVNM                  │
                      │  Network Manager              │
                      │   └─ Security Admin Config    │
                      │       └─ Rule Collections     │
                      │           └─ Admin Rules      │
                      └─────────────────────────────┘
```

#### Key domain invariants

1. **Priority band separation** — Baseline rules use priorities 1–999; exceptions use ≥ 1000. `compile.py` warns on collisions.
2. **Baseline immutability** — Tenants cannot modify `shared/baseline-rules.yaml`; they can only add exception files via PR.
3. **Name-based binding** — Rule collections reference network groups by **name** (e.g., `ng-all-vnets`), not resource ID. The `main.bicep` orchestration resolves names → IDs at deploy time via a `networkGroupMap`.
4. **One Security Admin Configuration per region** — Multiple policy sets are expressed as multiple rule collections within the single configuration.
5. **AlwaysAllow overrides Deny** — Exceptions use `AlwaysAllow` to punch through baseline `Deny` rules; evaluation terminates at the Security Admin layer (does not fall through to NSGs).
6. **Tenant isolation** — Each tenant deploys to its own Network Manager instance, resource group, and management group scope. No shared Azure state across tenants.

---

## 7. Deployment (Bicep)

This sandbox uses **Bicep** as the single IaC toolchain. The relevant ARM resource types are:

- [`Microsoft.Network/networkManagers/securityAdminConfigurations`](https://learn.microsoft.com/en-us/azure/templates/microsoft.network/networkmanagers/securityadminconfigurations)
- [`Microsoft.Network/networkManagers/securityAdminConfigurations/ruleCollections`](https://learn.microsoft.com/en-us/azure/templates/microsoft.network/networkmanagers/securityadminconfigurations/rulecollections)
- [`.../ruleCollections/rules`](https://learn.microsoft.com/en-us/azure/templates/microsoft.network/networkmanagers/securityadminconfigurations/rulecollections/rules)

**Key design decisions**:
- Rule collections reference network groups by **name**, not hardcoded resource IDs. The deployment resolves names → IDs automatically via module outputs.
- All rules are **data-driven** in `main.bicepparam` — adding or modifying a rule is a parameter change, not a code change.
- All resources are **tagged** for asset inventory and cost allocation.

For ad-hoc operations or troubleshooting, Azure CLI and PowerShell can also be used:
- CLI: [`az network manager security-admin-config rule-collection rule`](https://learn.microsoft.com/en-us/cli/azure/network/manager/security-admin-config/rule-collection/rule)
- PowerShell: [`New-AzNetworkManagerSecurityAdminRule`](https://learn.microsoft.com/en-us/powershell/module/az.network/new-aznetworkmanagersecurityadminrule)

### Deploy script usage

```bash
# Step 1: Compile tenant configs (YAML → .bicepparam)
python3 scripts/compile.py --all             # all tenants
python3 scripts/compile.py tenant-a          # single tenant
python3 scripts/compile.py tenant-a --dry-run # preview without writing

# Step 2: Deploy a specific tenant
./scripts/deploy.sh -t tenant-a -g rg-avnm-tenant-a -l switzerlandnorth -m tenant-a-landingzones

# What-if preview (no changes deployed)
./scripts/deploy.sh -t tenant-a -g rg-avnm-tenant-a -l switzerlandnorth -w

# Multi-region commit
./scripts/deploy.sh -t tenant-a -g rg-avnm-tenant-a -l switzerlandnorth -r "westeurope" -m tenant-a-landingzones

# Legacy single-tenant mode (without -t flag)
./scripts/deploy.sh -g rg-avnm -l switzerlandnorth -p infra/bicep/main.bicepparam
```

---

## 8. Governance & controls

| Concern | Implementation |
|---------|---------------|
| **Multi-tenant isolation** | Each tenant has its own AVNM instance, OIDC credentials, and GitHub environment gate. Tenants share baseline rules but deploy independently. |
| **Change control** | GitHub Actions pipeline: compile → lint → what-if on PR, deploy on merge to `main` with required reviewers and per-tenant `environment` gate. |
| **Exception governance** | Tenant teams add YAML files to `tenants/<tenant>/exceptions/`. Exceptions require PR approval and are compiled into the tenant's `.bicepparam`. |
| **Segregation of duties** | Custom RBAC role (`rbacRole.bicep`) scoped to Network Manager operations only. Assigned to a dedicated Entra ID group per tenant. |
| **Scoping** | Network Manager scoped to each tenant's landing-zone management group. For initial rollout, target a canary MG branch to limit blast radius. See [Network Manager scope](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-network-manager-scope). |
| **Dynamic membership** | VNets auto-enrolled via Azure Policy (`Microsoft.Network.Data` mode) with **distinct conditions per group** (tag-based prod/nonprod separation). |
| **Impact assessment** | `deploy.sh -w` runs `az deployment group what-if` before any changes. Also runs automatically in CI on every PR. |
| **Logging** | Diagnostic settings (`diagnostics.bicep`) forward Network Manager logs to Log Analytics. Management plane operations captured in Activity Log. |
| **Asset inventory** | All resources tagged with `project`, `environment`, `managedBy`, and `tenant` tags. |
| **Region rule** | Only one Security Admin configuration per region; use multiple rule collections for multiple policy sets. |

---

## 9. Multi-tenant architecture

This sandbox manages **3 Entra ID tenants** from a single repository. Each tenant has:
- Its own **AVNM Network Manager** instance in a dedicated resource group and region.
- Its own **management group scope** (e.g., `tenant-a-landingzones`).
- Its own **OIDC credentials** stored as GitHub secrets, referenced by the tenant YAML config.
- A **GitHub environment** (e.g., `tenant-a`) with approval gates for production deployments.

**How it works:**

1. **Shared baseline** (`shared/baseline-rules.yaml`): Corporate-wide deny rules applied to all tenants. Priorities 1–999 are reserved.
2. **Tenant config** (`tenants/<tenant>/tenant.yaml`): Per-tenant settings — region, management group, OIDC secrets, tags.
3. **Exceptions** (`tenants/<tenant>/exceptions/*.yaml`): Tenant-specific rule overrides. Use priorities ≥ 1000.
4. **Compile** (`scripts/compile.py`): Merges baseline + tenant config + exceptions → `compiled.bicepparam`.
5. **Deploy** (`scripts/deploy.sh -t <tenant>`): Deploys the compiled params to the tenant's Azure environment.

**Exception request flow:**
1. A tenant team creates a YAML file in `tenants/<tenant>/exceptions/` following the schema in `shared/exception-schema.yaml`.
2. They submit a PR. CI compiles the YAML and runs a what-if preview against the tenant's Azure environment.
3. Security reviewers approve or reject the PR.
4. On merge to `main`, the exception is deployed alongside the baseline.

---

## 10. Baseline rules (default)

| Rule | Direction | Protocol | Port(s) | Action | Scope |
|------|-----------|----------|---------|--------|-------|
| deny-inbound-rdp | Inbound | TCP | 3389 | Deny | All VNets |
| deny-inbound-ssh | Inbound | TCP | 22 | Deny | All VNets |
| deny-inbound-smb | Inbound | TCP | 445 | Deny | All VNets |
| deny-inbound-telnet | Inbound | TCP | 23 | Deny | All VNets |
| deny-inbound-ftp | Inbound | TCP | 21 | Deny | All VNets |
| deny-inbound-http | Inbound | TCP | 80 | Deny | All VNets |
| allow-ssh-from-mgmt | Inbound | TCP | 22 | AlwaysAllow | All VNets (from 10.0.255.0/24 only) |
| deny-outbound-internet | Outbound | Any | All | Deny | Prod VNets only |

---

## 11. Known limitations to test explicitly

- **Non-application cases**: Some services can cause Security Admin rules to be skipped (e.g., Azure SQL Managed Instance, Azure Databricks) unless configured to apply Allow-only behavior; this sandbox should document whether such VNets exist in scope. See [AVNM FAQ](https://learn.microsoft.com/en-us/azure/virtual-network-manager/faq).
- **Private endpoints**: Security Admin rules have limitations with private endpoints. See [Security Admin Rules overview](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-security-admins).

---

## 12. Validation / troubleshooting

- Confirm network group membership and that VNets are **in scope**, and that you **deployed** the configuration to the VNet's region. See [AVNM FAQ](https://learn.microsoft.com/en-us/azure/virtual-network-manager/faq) and [Deployments in AVNM](https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-deployments).
- View "applied configurations" and the Security Admin tab on a VNet to confirm the rule set in effect. See [View applied configurations](https://learn.microsoft.com/en-us/azure/virtual-network-manager/how-to-view-applied-configurations).
- Run what-if before deploying: `./scripts/deploy.sh -g rg-avnm -l switzerlandnorth -w`

---

## 13. References

| Topic | Link |
|-------|------|
| AVNM overview | https://learn.microsoft.com/en-us/azure/virtual-network-manager/overview |
| Security Admin Rules overview | https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-security-admins |
| Network Manager scope | https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-network-manager-scope |
| Azure Policy integration (dynamic groups) | https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-azure-policy-integration |
| Deployments in AVNM | https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-deployments |
| Use cases | https://learn.microsoft.com/en-us/azure/virtual-network-manager/concept-use-cases |
| Block high-risk ports | https://learn.microsoft.com/en-us/azure/virtual-network-manager/how-to-block-high-risk-ports |
| View applied configurations | https://learn.microsoft.com/en-us/azure/virtual-network-manager/how-to-view-applied-configurations |
| FAQ | https://learn.microsoft.com/en-us/azure/virtual-network-manager/faq |
| Bicep: securityAdminConfigurations | https://learn.microsoft.com/en-us/azure/templates/microsoft.network/networkmanagers/securityadminconfigurations |
| Bicep: ruleCollections | https://learn.microsoft.com/en-us/azure/templates/microsoft.network/networkmanagers/securityadminconfigurations/rulecollections |
| Bicep: rules | https://learn.microsoft.com/en-us/azure/templates/microsoft.network/networkmanagers/securityadminconfigurations/rulecollections/rules |


