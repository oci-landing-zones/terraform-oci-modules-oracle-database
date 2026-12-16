# OCI Landing Zones Common Database Module

![Landing Zone logo](../landing_zone_300.png)

This module manages OCI Database Homes, Container Databases (CDBs), and Pluggable Databases (PDBs). Use it when the target Cloud VM Cluster or DB System already exists and is managed by another stack or module. It does not create Cloud Exadata Infrastructure, Cloud VM Clusters, or DB Systems.

Resource references accept literal OCIDs or logical keys resolved through dependency inputs. The module can target either a Cloud VM Cluster or a DB System; each DB Home must select exactly one target.

See the [module specification](./SPEC.md) for input types, resources, and outputs. The [examples](./examples/) show how to configure a deployment.

- [Features](#features)
- [Requirements](#requirements)
- [How to Invoke the Module](#invoke)
- [Module Functioning](#functioning)
  - [Database Homes](#database-homes)
  - [Container Databases](#container-databases)
  - [Pluggable Databases](#pluggable-databases)
  - [Password Secrets](#password-secrets)
  - [External Dependencies](#external-dependencies)
  - [Outputs](#outputs)
- [Related Documentation](#related)
- [Known Issues](#issues)

## <a name="features">Features</a>

The module supports:

- Database Homes on existing Cloud VM Clusters or DB Systems.
- Standalone Container Databases and additional Pluggable Databases.
- Logical-key or literal-OCID references to locally managed and external DB Homes, CDBs, PDBs, VM Clusters, DB Systems, KMS keys, and Recovery Service protection policies.
- Database passwords supplied as sensitive literals or retrieved from OCI Vault secrets.
- Default and per-resource defined and freeform tags.
- Sensitive raw resource outputs and minimal ID-only dependency outputs for downstream stacks.

## <a name="requirements">Requirements</a>

### Terraform version >= 1.3.0

The module requires Terraform 1.3.0 or later and the default `oci` provider configuration. The identity applying the module needs OCI permissions to manage the selected Database Service resources and to use the referenced VM Cluster, DB System, encryption keys, and Recovery Service protection policies. When any password uses a `*_secret_id` attribute, the identity also needs permission to read the secret bundle, for example:

```
Allow group <GROUP-NAME> to read secret-bundles in compartment <SECRETS-COMPARTMENT-NAME>
```

## <a name="invoke">How to Invoke the Module</a>

Choose one of the following module calls. Declare the referenced variables in your root module and set unused optional inputs to `null`. For a complete local deployment, see [Common Database with an external VM Cluster](./examples/using-external-vm-cluster/README.md).

For local use, set `source` to the module path:

```hcl
module "common_database" {
  source = "../common-database"

  cloud_db_homes_configuration      = var.cloud_db_homes_configuration
  databases_configuration           = var.databases_configuration
  pluggable_databases_configuration = var.pluggable_databases_configuration
  vm_cluster_dependency             = var.vm_cluster_dependency
  secrets_dependency                = var.secrets_dependency
}
```

For remote use, refer to this module directory in the repository:

```hcl
module "common_database" {
  source = "github.com/oci-landing-zones/terraform-oci-modules-oracle-database//common-database?ref=v1.3.1"

  cloud_db_homes_configuration      = var.cloud_db_homes_configuration
  databases_configuration           = var.databases_configuration
  pluggable_databases_configuration = var.pluggable_databases_configuration
  vm_cluster_dependency             = var.vm_cluster_dependency
  secrets_dependency                = var.secrets_dependency
}
```

For a DB System target, use `db_system_dependency` and `db_system_id` instead of `vm_cluster_dependency` and `vm_cluster_id`, and select the OCI-supported DB Home `source` for that target.

## <a name="functioning">Module Functioning</a>

The module manages three optional configuration maps. Map keys identify resources and can be used by later entries in the same stack.

- `cloud_db_homes_configuration`: Database Homes to create.
- `databases_configuration`: Container Databases to create.
- `pluggable_databases_configuration`: Additional PDBs to create.

### <a name="database-homes">Database Homes</a>

Each Database Home requires either `vm_cluster_id` or `db_system_id`. Specify an OCID or a key from `vm_cluster_dependency` or `db_system_dependency`. The supported `source` values depend on the target.

- Cloud VM Cluster (`vm_cluster_id`) supports `VM_CLUSTER_NEW` (default), `VM_CLUSTER_DATABASE` and `VM_CLUSTER_BACKUP`.
- DB System (`db_system_id`) supports `NONE`, `DATABASE` and `DB_BACKUP`.

The `source` value is case-insensitive. For a clone, specify the source database OCID in `database.<key>.database_id`. For a restore, specify `database.<key>.backup_id` and, if required, `database.<key>.backup_tde_password`.

The legacy inline `cloud_db_homes_configuration[*].database` block is retained only for Exadata Database 1.1.0 upgrade compatibility. New CDB configurations must use `databases_configuration`.

The module does not manage later DB Home software version or image changes. OCI provenance tags `Oracle-Tags.CreatedBy` and `Oracle-Tags.CreatedOn` are ignored on the DB Home and its legacy inline CDB; other defined tags and all freeform tags remain managed by Terraform. Administration, backup TDE, and TDE wallet passwords in the legacy inline CDB are sensitive creation-time values. The DB Home `source` is used only at creation and is ignored afterwards. The OCI provider reads an imported DB Home as `NONE`, so an import no longer plans a replacement because of the default `VM_CLUSTER_NEW`.

### <a name="container-databases">Container Databases</a>

Each `databases_configuration` entry creates a standalone CDB. Its `db_home_id` accepts a Database Home key created in this module, a key from `database_dependency.database_homes`, or a DB Home OCID. The `source` attribute supports `NONE`, `DB_BACKUP`, and `DATAGUARD`; the module validates source-specific required inputs before creation.

`source` selects the creation operation and is ignored after creation. The OCI provider cannot reconstruct it from a read, so a missing `source` in imported state no longer causes a replacement by itself. Other inputs still follow their OCI provider lifecycle rules. For example, adding a `backup_id` absent from the imported state can still require replacement. To adopt an existing CDB without requesting a restore or standby, use `source = "NONE"` and review the full import plan before applying.

With OCI provider 9.15.0, changing `kms_key_id`, `kms_key_version_id`, or `database.vault_id` of an existing CDB in Terraform plans a CDB replacement. If you need to rotate the key, use the OCI procedure for your database, update these inputs to the values OCI reports, and review a fresh plan. Stop if the plan proposes replacing the CDB. See [Known limitations](../RELEASE-NOTES.md#known-limitations).

`database.admin_password`, `database.backup_tde_password`, `database.source_tde_wallet_password`, and `database.tde_wallet_password` are sensitive creation-time values. In particular, `backup_tde_password` is used only for a `DB_BACKUP` restore and is not reapplied later. The module does not manage later CDB DB Home changes, which allows an out-of-place DB Home patch to remain in place. The OCI provenance tags `Oracle-Tags.CreatedBy` and `Oracle-Tags.CreatedOn` are ignored; customer-defined and freeform tags remain managed.

OCI tag defaults can add tenancy-specific defined tags when a CDB is created. Declare those tags in `default_defined_tags` or `database.defined_tags` when Terraform should manage them. Direct callers can instead list selected fully qualified keys in the OCI provider's `ignore_defined_tags` setting when Terraform should intentionally ignore them. Do not ignore the complete `database.defined_tags` map, because that would also hide customer-managed tag changes.

### <a name="pluggable-databases">Pluggable Databases</a>

Each `pluggable_databases_configuration` entry creates a PDB. Its `container_database_id` accepts a CDB key created in this module, a key from `database_dependency.databases`, or a CDB OCID. Changes that move a PDB to a different CDB remain visible in the Terraform plan.

`container_database_admin_password`, `pdb_admin_password`, and `tde_wallet_password` are sensitive creation-time values. OCI provenance tags are ignored, while customer-defined and freeform tags remain managed.

`should_create_pdb_backup` and `should_pdb_admin_account_be_locked` apply when creating a PDB and are ignored after creation, including for imported PDBs. Changing them on an existing PDB does not take a backup or change the admin account lock status. `pdb_creation_type_details` also applies only at creation, including the clone passwords and their `*_secret_id` references. Rotating those Vault secrets, or importing a cloned PDB, does not replace the PDB.

### <a name="password-secrets">Password Secrets</a>

Every password consumed by the managed DB Home, CDB, and PDB resources has a matching `*_secret_id` attribute. A secret reference accepts either an OCI Vault secret OCID or a key from `secrets_dependency`. Store the password as nonempty UTF-8 text in the secret. The module reads the `CURRENT` version, decodes the Base64 payload returned by OCI, and passes the password to the provider as a sensitive value.

If Terraform creates the secret in the same plan, set the `*_secret_id` attribute to a known key in `secrets_dependency` and assign the pending OCID to that entry’s `id`. Passing an unknown OCID directly prevents Terraform from determining which secret bundles to read.

The supported pairs cover legacy inline CDB administration, backup TDE, encryption HSM, and TDE wallet passwords; standalone CDB administration, backup TDE, Data Guard administration, backup-destination VPC, encryption HSM, source TDE wallet, source-encryption HSM, and TDE wallet passwords; and PDB container administration, PDB administration, database-link, source-container administration, and TDE wallet passwords. In each case, append `_secret_id` to the literal password attribute name.

The deprecated legacy inline `source_encryption_key_location_details` block remains accepted only for 1.1.0 input compatibility and is not consumed by the DB Home provider path; its fields therefore remain unmanaged.

For every legacy inline CDB and standalone CDB, define exactly one of `admin_password` or `admin_password_secret_id`. When a standalone CDB uses `source = "DATAGUARD"`, also define exactly one of `database_admin_password` or `database_admin_password_secret_id`, and exactly one of `source_tde_wallet_password` or `source_tde_wallet_password_secret_id`. For all other password pairs, define at most one. An empty literal is treated as absent. Password-policy validation applies equally to literal and Vault-backed administration and TDE wallet passwords.

Password attributes can receive values from variables declared with `sensitive = true` or from `sensitive(...)` expressions. Keep the configuration map and its resource keys non-sensitive; mark the password values as sensitive rather than the entire configuration.

Prefer the `*_secret_id` attributes to avoid committing literal passwords to Git and to centralize rotation and audit activity in OCI Vault. Regardless of the source, Terraform retrieves the password and stores it in the Terraform state file. Treat the state as sensitive data and protect it with an encrypted backend and appropriately restricted access.

The following `terraform.tfvars` fragment creates one standalone CDB on an existing DB Home. Replace both placeholders. The root module must declare and pass `secrets_dependency` and `databases_configuration`. The plan should add the CDB and leave the DB Home and its parent unchanged.

```hcl
secrets_dependency = {
  DATABASE-ADMIN = {
    id = "<vault-secret-ocid>"
  }
}

databases_configuration = {
  application = {
    db_home_id = "<db-home-ocid>"
    source     = "NONE"
    database = {
      admin_password_secret_id = "DATABASE-ADMIN"
      db_name                  = "APPCDB"
    }
  }
}
```

### <a name="external-dependencies">External Dependencies</a>

External dependencies let configuration values use stable map keys instead of literal OCIDs.

- `database_dependency`: External DB Homes, CDBs, and PDBs.
- `vm_cluster_dependency`: External Cloud VM Clusters.
- `db_system_dependency`: External DB Systems.
- `kms_dependency`: External encryption keys.
- `recovery_service_dependency`: Recovery Service protection policies, supplied as a direct map or under `protection_policies`.
- `secrets_dependency`: External OCI Vault secrets. Each entry contains an `id` with the secret OCID.

Use `database_resources` or `database_dependency` from a producing Common Database module as the corresponding `database_dependency` input of a downstream module.

### <a name="outputs">Outputs</a>

When `enable_output` is `true` (the default), the module returns:

- `database_homes`, `databases`, and `pluggable_databases`: sensitive raw resource maps.
- `database_resources`: resource IDs grouped by resource type and configuration key.
- `database_dependency`: alias of `database_resources` for downstream consumption.

Setting `enable_output` to `false` sets the outputs to `null`.

## <a name="related">Related Documentation</a>

- [OCI Database Service](https://docs.oracle.com/en-us/iaas/Content/Database/Concepts/overview.htm)
- [Common Database module specification](./SPEC.md)

## <a name="issues">Known Issues</a>

Changing the customer-managed key or Vault of an existing standalone CDB can cause Terraform to replace it. See the [release notes](../RELEASE-NOTES.md#known-limitations).
