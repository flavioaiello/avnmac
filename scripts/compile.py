#!/usr/bin/env python3
"""
compile.py – Compile shared baseline rules + tenant config + exceptions → .bicepparam

Reads:
  shared/baseline-rules.yaml          (corporate baseline rule collections)
  tenants/<tenant>/tenant.yaml        (tenant-specific settings)
  tenants/<tenant>/exceptions/*.yaml  (approved exception rule collections)

Produces:
  tenants/<tenant>/compiled.bicepparam  (ready for az deployment group create)

Usage:
  # Compile a single tenant
  python3 scripts/compile.py tenant-a

  # Compile all tenants
  python3 scripts/compile.py --all

  # Dry-run (print to stdout, don't write files)
  python3 scripts/compile.py --all --dry-run
"""

import argparse
import glob
import json
import os
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    print("ERROR: PyYAML is required. Install it with: pip install pyyaml", file=sys.stderr)
    sys.exit(1)

REPO_ROOT = Path(__file__).resolve().parent.parent
SHARED_DIR = REPO_ROOT / "shared"
TENANTS_DIR = REPO_ROOT / "tenants"
BICEP_DIR = REPO_ROOT / "infra" / "bicep"


def load_yaml(path: Path) -> dict:
    with open(path) as f:
        return yaml.safe_load(f) or {}


def load_baseline() -> dict:
    path = SHARED_DIR / "baseline-rules.yaml"
    if not path.exists():
        print(f"ERROR: Baseline rules not found at {path}", file=sys.stderr)
        sys.exit(1)
    return load_yaml(path)


def load_tenant(tenant: str) -> dict:
    path = TENANTS_DIR / tenant / "tenant.yaml"
    if not path.exists():
        print(f"ERROR: Tenant config not found at {path}", file=sys.stderr)
        sys.exit(1)
    config = load_yaml(path)

    # Merge environment-specific overrides from tenant.local.yaml (gitignored)
    local_path = TENANTS_DIR / tenant / "tenant.local.yaml"
    if local_path.exists():
        local_config = load_yaml(local_path) or {}
        config.update(local_config)
    else:
        print(
            f"  WARNING: {local_path.relative_to(REPO_ROOT)} not found – "
            f"environment-specific values will be empty. "
            f"Copy from tenants/tenant.local.yaml.example",
            file=sys.stderr,
        )

    return config


def load_exceptions(tenant: str) -> list[dict]:
    """Load all exception YAML files for a tenant, return merged rule collections."""
    exc_dir = TENANTS_DIR / tenant / "exceptions"
    if not exc_dir.exists():
        return []
    collections = []
    for exc_file in sorted(exc_dir.glob("*.yaml")):
        data = load_yaml(exc_file)
        if data and "ruleCollections" in data:
            for rc in data["ruleCollections"]:
                if rc.get("rules"):
                    collections.append(rc)
    return collections


def expand_rule(rule: dict) -> dict:
    """Expand a YAML rule into the full Bicep-compatible structure with defaults."""
    return {
        "name": rule["name"],
        "description": rule.get("description", ""),
        "priority": rule["priority"],
        "access": rule["access"],
        "direction": rule["direction"],
        "protocol": rule["protocol"],
        "sources": rule.get("sources", [{"addressPrefix": "*", "addressPrefixType": "IPPrefix"}]),
        "destinations": rule.get("destinations", [{"addressPrefix": "*", "addressPrefixType": "IPPrefix"}]),
        "sourcePortRanges": rule.get("sourcePortRanges", ["0-65535"]),
        "destinationPortRanges": rule.get("destinationPortRanges", ["0-65535"]),
    }


def expand_rule_collection(rc: dict) -> dict:
    """Expand a YAML rule collection into the full Bicep-compatible structure."""
    return {
        "name": rc["name"],
        "description": rc.get("description", ""),
        "networkGroupNames": rc["networkGroupNames"],
        "rules": [expand_rule(r) for r in rc["rules"]],
    }


def format_bicep_value(value, indent: int = 0) -> str:
    """Format a Python value as Bicep parameter syntax."""
    pad = "  " * indent
    inner = "  " * (indent + 1)

    if isinstance(value, str):
        # Escape single quotes
        escaped = value.replace("'", "''")
        return f"'{escaped}'"
    elif isinstance(value, bool):
        return "true" if value else "false"
    elif isinstance(value, int):
        return str(value)
    elif isinstance(value, list):
        if not value:
            return "[]"
        items = []
        for item in value:
            items.append(f"{inner}{format_bicep_value(item, indent + 1)}")
        return "[\n" + "\n".join(items) + f"\n{pad}]"
    elif isinstance(value, dict):
        if not value:
            return "{}"
        items = []
        for k, v in value.items():
            items.append(f"{inner}{k}: {format_bicep_value(v, indent + 1)}")
        return "{\n" + "\n".join(items) + f"\n{pad}}}"
    else:
        return str(value)


def generate_bicepparam(tenant_config: dict, rule_collections: list[dict]) -> str:
    """Generate the .bicepparam file content."""
    lines = [
        "using '../../infra/bicep/main.bicep'",
        "",
        "// ──────────────────────────────────────────────",
        f"// Auto-generated for tenant: {tenant_config['tenant']}",
        "// DO NOT EDIT – regenerate with: python3 scripts/compile.py " + tenant_config["tenant"],
        "// ──────────────────────────────────────────────",
        "",
    ]

    # Simple params
    lines.append(f"param location = {format_bicep_value(tenant_config['location'])}")
    lines.append(f"param networkManagerName = {format_bicep_value(tenant_config['networkManagerName'])}")
    lines.append(f"param securityAdminConfigName = {format_bicep_value(tenant_config['securityAdminConfigName'])}")
    lines.append("")

    # Tags
    lines.append(f"param tags = {format_bicep_value(tenant_config.get('tags', {}))}")
    lines.append("")

    # Scope MG IDs
    lines.append(f"param scopeManagementGroupIds = {format_bicep_value(tenant_config.get('scopeManagementGroupIds', []))}")
    lines.append("")

    # Scope Subscription IDs (alternative to MG scope)
    sub_ids = tenant_config.get("scopeSubscriptionIds", [])
    if sub_ids:
        lines.append(f"param scopeSubscriptionIds = {format_bicep_value(sub_ids)}")
        lines.append("")

    # Log Analytics
    la_id = tenant_config.get("logAnalyticsWorkspaceId", "")
    lines.append(f"param logAnalyticsWorkspaceId = {format_bicep_value(la_id)}")
    lines.append("")

    # Network groups (from baseline)
    baseline = load_baseline()
    ng_list = baseline.get("networkGroups", [])
    lines.append(f"param networkGroups = {format_bicep_value(ng_list)}")
    lines.append("")

    # Rule collections
    lines.append(f"param ruleCollections = {format_bicep_value(rule_collections)}")
    lines.append("")

    return "\n".join(lines)


def compile_tenant(tenant: str, dry_run: bool = False) -> Path | None:
    """Compile a single tenant's configuration."""
    print(f"── Compiling tenant: {tenant} ──")

    tenant_config = load_tenant(tenant)
    baseline = load_baseline()
    exceptions = load_exceptions(tenant)

    # Merge: baseline rule collections + exception rule collections
    all_collections = []
    for rc in baseline.get("ruleCollections", []):
        all_collections.append(expand_rule_collection(rc))
    for rc in exceptions:
        all_collections.append(expand_rule_collection(rc))

    # Check for priority collisions
    all_priorities = {}
    for rc in all_collections:
        for rule in rc["rules"]:
            key = (rule["direction"], rule["priority"])
            if key in all_priorities:
                print(
                    f"  WARNING: Priority collision – {rule['name']} and {all_priorities[key]} "
                    f"both use priority {rule['priority']} ({rule['direction']})",
                    file=sys.stderr,
                )
            all_priorities[key] = rule["name"]

    content = generate_bicepparam(tenant_config, all_collections)

    if dry_run:
        print(content)
        return None

    out_path = TENANTS_DIR / tenant / "compiled.bicepparam"
    out_path.write_text(content)
    print(f"  → {out_path.relative_to(REPO_ROOT)}")
    return out_path


def list_tenants() -> list[str]:
    """Discover all tenants from the tenants/ directory."""
    tenants = []
    if TENANTS_DIR.exists():
        for d in sorted(TENANTS_DIR.iterdir()):
            if d.is_dir() and (d / "tenant.yaml").exists():
                tenants.append(d.name)
    return tenants


def main():
    parser = argparse.ArgumentParser(description="Compile tenant YAML configs → .bicepparam files")
    parser.add_argument("tenant", nargs="?", help="Tenant name (directory under tenants/)")
    parser.add_argument("--all", action="store_true", help="Compile all tenants")
    parser.add_argument("--dry-run", action="store_true", help="Print output instead of writing files")
    args = parser.parse_args()

    if not args.tenant and not args.all:
        parser.print_help()
        sys.exit(1)

    if args.all:
        tenants = list_tenants()
        if not tenants:
            print("ERROR: No tenants found in tenants/", file=sys.stderr)
            sys.exit(1)
        print(f"Found {len(tenants)} tenant(s): {', '.join(tenants)}\n")
        for t in tenants:
            compile_tenant(t, dry_run=args.dry_run)
            print()
    else:
        compile_tenant(args.tenant, dry_run=args.dry_run)

    print("✔ Compilation complete.")


if __name__ == "__main__":
    main()
