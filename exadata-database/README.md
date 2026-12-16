# OCI Landing Zones Exadata Module
![Landing_Zone_Logo](../landing_zone_300.png)

This module manages Exadata Database Service resources on OCI Dedicated Infrastructure. It can create Cloud Exadata Infrastructure and Cloud VM Clusters, or manage DB Homes, CDBs, and PDBs on externally managed VM Clusters.

See the [module specification](./SPEC.md) for input types, resources, and outputs. The [examples](./examples/) show how to configure a deployment.

- [Features](#features)
- [Requirements](#requirements)
- [How to Invoke the Module](#invoke)
- [Module Functioning](#functioning)
  - [Cloud Exadata Infrastructures](#cloud-exadata-infrastructures)
  - [Cloud VM Clusters](#cloud-vm-clusters)
  - [Cloud DB Homes](#cloud-db-homes)
  - [Databases](#databases)
  - [Pluggable Databases](#pluggable-databases)
  - [Password Secrets](#password-secrets)
  - [External Dependencies](#external-dependencies)
- [Outputs](#outputs)
- [Upgrade from 1.1.0](#updating-from-110)
- [Related Documentation](#related)
- [Known Issues](#known-issues)

## <a name="features">Features</a>

The module supports:

- Exadata Infrastructure
- VM Clusters
- Database Home
- Container Database
- Pluggable Database
- Reference existing Exadata infrastructure, VM Clusters, DB Homes, CDBs, and PDBs from another stack.
- Direct management of DB Homes, CDBs, and PDBs on externally managed VM Clusters.
- Database passwords supplied as sensitive literals or retrieved from OCI Vault secrets.

## <a name="invoke">How to Invoke the Module</a>

For a new deployment, start with the [Exadata quickstart](./examples/quickstart-for-deploying-exadata-database-service-on-dedicated-infrastructure/README.md). Additional examples cover [existing VM Clusters with DB Homes, CDBs, and PDBs](./examples/creating-additional-dbhomes-with-multiple-cdb-pdb/README.md) and multi-environment deployments.

This root module uses the Git source for `v1.3.1` to create a standalone CDB on an existing DB Home. Use the [password secret example](#password-secrets) for the input values. Configure the OCI provider in the target region. For a local checkout, replace the Git source with the path to `exadata-database`.

```hcl
terraform {
  required_providers {
    oci = { source = "oracle/oci" }
  }
}

variable "databases_configuration" {
  type = any
}

variable "secrets_dependency" {
  type = map(object({ id = string }))
}

module "exadata_database" {
  source = "github.com/oci-landing-zones/terraform-oci-modules-oracle-database//exadata-database?ref=v1.3.1"

  databases_configuration = var.databases_configuration
  secrets_dependency      = var.secrets_dependency
}
```

For inputs that support dependency keys, you can supply the resource OCID directly or use the key from the producing stack. For example, a VM Cluster can use a client subnet key from `network_dependency.subnets`. Check the description of each input before substituting a key for an OCID. See [External Dependencies](#external-dependencies).

## <a name="requirements">Requirements</a>

Before deploying the Exadata Cloud Infrastructure, VM Cluster, Database Home, Database, and PDB resources, ensure the following prerequisites are met:

- The Terraform principal needs permissions for the database resources it manages and access to any existing network resources and password secrets referenced in the configuration. See [Exadata IAM policies](https://docs.oracle.com/en-us/iaas/exadatacloud/doc/ecs-policy-details.html).
- When authenticating with an OCI API key, configure the provider with the registered key fingerprint and the path to the matching private key. For a new VM Cluster, supply the **public SSH key** for access to the database servers in `ssh_public_keys`. See [OCI provider authentication](https://docs.oracle.com/en-us/iaas/Content/dev/terraform/tutorials/tf-provider.htm#prepare).

- [**Virtual Cloud Network (VCN)**](https://docs.oracle.com/en-us/iaas/Content/Network/Tasks/create_vcn.htm#top)  
  A VCN must be created in the target region where the Exadata Infrastructure will reside. 
  You can create the VCN and associated subnets in one of the following ways:

  1. **Using the OCI Core Landing Zone Template**  
     Visit the [OCI Core Landing Zone GitHub repository](https://github.com/oci-landing-zones/terraform-oci-core-landingzone/tree/main/templates/standalone-three-tier-vcn-custom).  
     - Scroll down to the **“Deploy to Oracle Cloud”** section.  
     - Click **Deploy to Oracle Cloud** to launch Resource Manager (RMS).  
     - In the RMS stack, select **Exadata VCN** to deploy the VCN configuration suitable for Exadata environments.

  2. **Using the OCI Console**  
     Follow the [VCN creation guide](https://docs.oracle.com/en-us/iaas/Content/Network/Tasks/create_vcn.htm#top) to manually create the network components.

- [**Subnets**](https://docs.oracle.com/en-us/iaas/Content/Network/Tasks/create_subnet.htm#top)  
  When creating a Cloud VM Cluster, supply its client subnet and backup subnet:
  - **Client Subnet:** For database client connections  
  - **Backup Subnet:** For Object Storage and backup operations  

  Subnets can be:
  - Private (recommended for Exadata)  
  - Created in the same Availability Domain as the Exadata infrastructure  

  Each subnet must have:
  - A valid Route Table  
  - Security Lists or Network Security Groups (NSGs) configured for required ingress/egress

- [**Route Tables and Gateways**](https://docs.oracle.com/en-us/iaas/Content/Network/Tasks/managingroutetables.htm)  
  Ensure that the subnet attached to the Exadata infrastructure can reach OCI Object Storage, required for backups and wallet access.  

  You can configure this using either:
  - [A **Service Gateway**](https://docs.oracle.com/en-us/iaas/Content/Network/Tasks/servicegateway.htm) — for private subnet access to Object Storage, or  
  - [An **Internet Gateway**](https://docs.oracle.com/en-us/iaas/Content/Network/Tasks/managingIGs.htm) — if using a public subnet.

When any password uses a `*_secret_id` attribute, the identity applying the module also needs permission to read the OCI Vault secret bundle, for example:

```
Allow group <GROUP-NAME> to read secret-bundles in compartment <SECRETS-COMPARTMENT-NAME>
```

## <a name="functioning">Module Functioning</a>
The module accepts the following input variables:

### General
- module_name: The module name. Defaults to "exadata-cloud-service".
- enable_output: Whether Terraform should enable module output. Defaults to true.
- compartments_dependency: A map of objects containing the externally managed compartments this module may depend on.
- subscription_dependency: A map of objects containing externally managed subscriptions this module may depend on.
- exadata_database_dependency: An object containing externally managed Exadata Database resources this module may depend on.
- kms_dependency: A map of objects containing externally managed encryption keys this module may depend on.
- network_dependency: A map of objects containing the externally managed network resources this module may depend on.
- recovery_service_dependency: A map of externally managed Autonomous Recovery Service protection policies this module may depend on. Pass either the ARS module `autonomous_recovery_service_protection_policies` output directly, or an object containing a `protection_policies` map.
- secrets_dependency: A map of externally managed OCI Vault secrets this module may depend on. Each entry contains an `id` with the secret OCID.
- default_compartment_id: Default compartment OCID, tenancy OCID for the root compartment, or `compartments_dependency` key for all resources.
- default_defined_tags: Default defined tags for all resources.
- default_freeform_tags: Default freeform tags for all resources.

### External Dependencies
The `exadata_database_dependency` input enables multi-stack deployments where Exadata infrastructure, VM clusters, DB homes, databases, or pluggable databases are created in a previous stack and referenced by logical key in a later stack. It accepts the same shape produced by the `exadata_database_resources` output:

- cloud_exadata_infrastructures
- cloud_vm_clusters
- database_homes
- databases
- pluggable_databases

Each map preserves the logical keys used by the producing stack and exposes at least the resource `id`. Compartment-scoped resources also expose `compartment_id` when available.
For PDB clone operations, `pdb_creation_type_details.source_pluggable_database_id` may reference a logical key from `exadata_database_dependency.pluggable_databases`.

### <a name="cloud-exadata-infrastructures">Cloud Exadata Infrastructures</a>
- cloud_exadata_infrastructures_configuration: Exadata infrastructure configuration. This is an object with the following attributes:
  - default_maintenance_window: Default maintenance window configuration. It supports `custom_action_timeout_in_mins`, `days_of_week`, `hours_of_day`, `is_custom_action_timeout_enabled`, `is_monthly_patching_enabled`, `lead_time_in_weeks`, `months`, `patching_mode`, `preference`, and `weeks_of_month`.
  - cloud_exadata_infrastructures: An optional map of Exadata infrastructure configurations, defaulting to an empty map.

Set `cloud_exadata_infrastructures_configuration` to `null` or `{}` when this stack creates no Exadata infrastructure. VM Clusters can still reference existing infrastructure through literal OCIDs or `exadata_database_dependency.cloud_exadata_infrastructures`.

Each Exadata infrastructure configuration object has the following attributes:

- display_name: Display name of the Exadata infrastructure.
- shape: Shape of the Exadata infrastructure. Accepted values are Exadata.X11MV, Exadata.X11M, Exadata.X9M, and Exadata.X8M.
- compartment_id: Compartment OCID, tenancy OCID for the root compartment, or `compartments_dependency` key for the Exadata infrastructure. Overrides the default compartment ID.
- availability_domain: Availability domain of the Exadata infrastructure. When omitted, the module selects the lexicographically first name from the availability domains discovered for the resolved compartment. The module ignores later changes to `availability_domain`, because OCI cannot move existing infrastructure to another Availability Domain. Set `availability_domain` explicitly for production infrastructure so that plans do not depend on the discovery lookup.
- compute_count: Compute count of the Exadata infrastructure.
- customer_contacts: Customer contact information.
- database_server_type: Database server type. Accepted values are X11MV, X11M-BASE, X11M, X11M-L, and X11M-XL.
- defined_tags: Defined tags for the Exadata infrastructure.
- freeform_tags: Freeform tags for the Exadata infrastructure.
- maintenance_window: Maintenance window configuration.
- storage_count: Storage count of the Exadata infrastructure.
- storage_server_type: Storage server type. Accepted values are X11MV-HC, X11M-BASE, and X11M-HC.
- subscription_id: Subscription ID of the Exadata infrastructure.

OCI provenance tags `Oracle-Tags.CreatedBy` and `Oracle-Tags.CreatedOn` are ignored. Other defined tags and all freeform tags remain managed by Terraform.

For more details on this resource, please see OCI Terraform Documentation for [oci_database_cloud_exadata_infrastructure](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/database_cloud_exadata_infrastructure)


### <a name="cloud-vm-clusters">Cloud VM Clusters</a>

Before enabling ODyS on an existing Terraform-managed cluster, **check that the module source used by your stack selects Exadata 1.3.1**. Orchestrator v2.4.2 pins Exadata to `v1.2.0`, which ignores the flag and can reset CPU to the configured value. Set `ignore_cpu_changes = true` and add the cluster's root `moved` block in the same plan. If ODyS has already resized the cluster, an intermediate apply with Terraform still managing CPU can undo that resize. [Migration examples](#external-cpu-management) · [Orchestrator v2.4.2 module source](https://github.com/oci-landing-zones/terraform-oci-modules-orchestrator/blob/v2.4.2/workloads.tf#L71)

- cloud_vm_clusters_configuration: OCI Database Cloud Exadata VM Cluster Configuration. This is a map of VM cluster configurations.

When adapting the examples, check that the specified GI and system image versions are available in the target region. For examples with a cloud automation freeze period, supply the start and end dates for the intended window. OCI limits the window to 45 days. [OCI VM Cluster documentation](https://docs.oracle.com/en-us/iaas/exadatacloud/doc/manage-vm-clusters.html)

Each Cloud VM cluster configuration object has the following attributes:
- backup_subnet_id: Backup subnet ID of the VM cluster.
- exadata_infrastructure_id: Exadata infrastructure ID of the VM cluster.
- compartment_id: Compartment OCID, tenancy OCID for the root compartment, or `compartments_dependency` key for the VM cluster. Overrides the default compartment ID.
- cpu_core_count: CPU core count of the VM cluster.
- display_name: Display name of the VM cluster.
- gi_version: GI version of the VM cluster.
- hostname: Hostname of the VM cluster.
- ssh_public_keys: SSH public keys for the VM cluster.
- subnet_id: Subnet ID of the VM cluster.
backup_network_nsg_ids: Backup network NSG IDs of the VM cluster.
- cloud_automation_update_details: Cloud automation update details for the VM cluster.
- cluster_name: Cluster name of the VM cluster.
- data_collection_options: Data collection options for the VM cluster.
- data_storage_percentage: Data storage percentage of the VM cluster.
- data_storage_size_in_tbs: Data storage size in TBs of the VM cluster.
- db_node_storage_size_in_gbs: DB node storage size in GBs of the VM cluster.
- db_servers: Optional list of DB server OCIDs or `["ALL"]` to discover the servers for the Exadata infrastructure. This list must be known at plan time to select discovery. If you use `["ALL"]`, the infrastructure and compartment OCIDs can be resolved during apply. The lookup uses the Exadata infrastructure compartment when it is known: infrastructure created by this module, or `compartment_id` in `exadata_database_dependency.cloud_exadata_infrastructures`. For infrastructure given only as a literal OCID, the lookup uses the VM Cluster compartment, so set `compartment_id` in the dependency entry when the infrastructure is in a different compartment.
- defined_tags: Defined tags for the VM cluster.
- freeform_tags: Freeform tags for the VM cluster.
- domain: Domain of the VM cluster.
- file_system_configuration_details: File system configuration details for the VM cluster.
- ignore_cpu_changes: Optional boolean, default `false`. Set to `true` when CPU scaling is managed outside Terraform, for example by Oracle Dynamic Scaling (ODyS). The value must be known at plan time. See the activation instructions below.
- is_local_backup_enabled: Whether local backup is enabled for the VM cluster.
- is_sparse_diskgroup_enabled: Whether sparse diskgroup is enabled for the VM cluster.
- license_model: License model of the VM cluster.
- memory_size_in_gbs: Memory size in GBs of the VM cluster.
- nsg_ids: NSG IDs of the VM cluster.
- ocpu_count: OCPU count of the VM cluster.
- private_zone_id: Private zone ID of the VM cluster.
- scan_listener_port_tcp: Scan listener port TCP of the VM cluster.
- scan_listener_port_tcp_ssl: Scan listener port TCP SSL of the VM cluster.
- security: Security attributes for the VM cluster.
- subscription_id: Subscription ID of the VM cluster.
- system_version: System version of the VM cluster.
- time_zone: Time zone of the VM cluster.
- timeouts: Optional object with `create`, `update`, and `delete` operation timeouts. Each duration must be at least `1s`. Examples include `"18h"` and `"1h30m"`. Omitted values use the OCI provider defaults. OCI provider 9.15.0 sets 12 hours for each operation ([provider source](https://github.com/oracle/terraform-provider-oci/blob/v9.15.0/internal/service/database/database_cloud_vm_cluster_resource.go)).
- vm_cluster_type: VM cluster type.

Timeouts control how long Terraform waits for OCI. A stalled work request still needs to be investigated in OCI.

OCI provider 9.15.0 uses the `create` timeout for internal work-request polling on some updates ([provider source](https://github.com/oracle/terraform-provider-oci/blob/v9.15.0/internal/service/database/database_cloud_vm_cluster_resource.go)). For a planned update that needs longer than both defaults, set both `create` and `update` to allow the required wait. A timeout-only edit on an existing cluster can produce a no-op. Deletion uses the timeout recorded in prior state, so set `delete` when creating the cluster or when applying an in-place update before removing the cluster.

For compatibility, the module does not manage later changes to:
- gi_version
- system_version
- any `defined_tags` on a VM Cluster
- `cpu_core_count` and `ocpu_count`, only when `ignore_cpu_changes = true`

Freeform tags remain managed by Terraform. This VM Cluster tag behavior is retained from 1.1.0.

#### External CPU management

With `ignore_cpu_changes` omitted, `null`, or `false`, upgrading this module retains the existing `oci_database_cloud_vm_cluster.these` resource addresses and CPU management. When `true`, both CPU inputs still supply creation values, but subsequent CPU changes are ignored, including edits to these inputs in Terraform configuration. Other attributes retain their existing management rules. The `cloud_vm_clusters` output keeps the same logical keys and reports the observed CPU values after refresh. The dependency output publishes cluster and compartment OCIDs. This option does not install or configure ODyS.

New clusters with `ignore_cpu_changes = true` start at `oci_database_cloud_vm_cluster.these_ignore_cpu_changes`. For an existing cluster, use its deployed module path and cluster key in one of the following root `moved` blocks.

For a direct module call named `exadata_database`:

```hcl
moved {
  from = module.exadata_database.oci_database_cloud_vm_cluster.these["VMC-KEY"]
  to   = module.exadata_database.oci_database_cloud_vm_cluster.these_ignore_cpu_changes["VMC-KEY"]
}
```

For the Orchestrator root, after its Exadata module source selects 1.3.1:

```hcl
moved {
  from = module.oci_lz_cloud_exadata_database[0].oci_database_cloud_vm_cluster.these["VMC-KEY"]
  to   = module.oci_lz_cloud_exadata_database[0].oci_database_cloud_vm_cluster.these_ignore_cpu_changes["VMC-KEY"]
}
```

For an RMS Facade root:

```hcl
moved {
  from = module.oci_lz_orchestrator.module.oci_lz_cloud_exadata_database[0].oci_database_cloud_vm_cluster.these["VMC-KEY"]
  to   = module.oci_lz_orchestrator.module.oci_lz_cloud_exadata_database[0].oci_database_cloud_vm_cluster.these_ignore_cpu_changes["VMC-KEY"]
}
```

If you can edit only JSON or YAML workload inputs, leave the flag off for an existing cluster until you can add its `moved` block to the root Terraform configuration. Without the move, Terraform plans to destroy the old cluster and create a new one. It can also replace dependent DB Homes, CDBs, and PDBs.

Keep each `moved` block until every workspace using that root has applied the move. A forward `moved` block only works where that cluster key has `ignore_cpu_changes = true`. In a workspace that still declares the key with the flag off, Terraform rejects the block with `Moved object still exists`. Use separate roots, or different cluster keys, when workspaces need different settings for the same key.

Run `terraform plan` with refresh enabled. Verify that the old address moves to the new address with the same cluster OCID and the CPU allocation OCI reports. **Stop if the plan proposes resizing, deleting, or replacing the cluster, or deleting or replacing a dependent DB Home, CDB, or PDB.**

To return CPU management to Terraform, set the flag to `false` and use the inverse `moved` block in place of the forward block once the forward migration has completed in every workspace using that configuration. Terraform can then propose reconciling CPU to the configured values. To transfer ownership without resizing, first set those values to match the cluster's current allocation and review the plan.

For more details on this resource, please see OCI Terraform Documentation for [oci_database_cloud_vm_cluster](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/database_cloud_vm_cluster)


### <a name="cloud-db-homes">Cloud DB Homes</a>
- cloud_db_homes_configuration: OCI Database Cloud Database Home Configuration. This is a map of DB Home configurations.

DB Home, CDB, and PDB input validation is performed by the Common Database child module; validation errors for these inputs are reported from that module.

Each DB Home object has the following attributes:
- database_software_image_id: The database software image OCID
- db_system_id: The OCID of the DB system.
- db_version: A valid Oracle Database version. For a list of supported versions, use the ListDbVersions operation.
- defined_tags: Defined tags for this resource. Each key is predefined and scoped to a namespace. For more information, see Resource Tags.
- display_name: The user-provided name of the Database Home.
- is_desupported_version: If true, the customer acknowledges that the specified Oracle Database software is an older release that is not currently supported by OCI.
- is_unified_auditing_enabled: Indicates whether unified autiding is enabled or not. Set to True to enable unified auditing on respective DBHome.
- kms_key_id: The OCID of the key container that is used as the master encryption key in database transparent data encryption (TDE) operations.
- kms_key_version_id: The OCID of the key container version that is used in database transparent data encryption (TDE) operations KMS Key can have multiple key versions. If none is specified, the current key version (latest) of the Key Id is used for the operation.
- freeform_tags: Free-form tags for this resource. Each tag is a simple key-value pair with no predefined name, type, or namespace. For more information, see Resource Tags. Example: {"Department": "Finance"}
- source: Creation method for the DB Home. A Cloud VM Cluster supports `VM_CLUSTER_NEW` (default), `VM_CLUSTER_DATABASE` and `VM_CLUSTER_BACKUP`. A DB System supports `NONE`, `DATABASE` and `DB_BACKUP`. Values are case-insensitive.
  - For a clone, specify the source database OCID in `database.<key>.database_id`.
  - For a restore, specify `database.<key>.backup_id` and, if required, `database.<key>.backup_tde_password`.
- vm_cluster_id: The OCID or key of the VM cluster.

Specify exactly one of `vm_cluster_id` and `db_system_id`. The module ignores changes to `source` after creation. The OCI provider reads an imported DB Home as `NONE`, so the default `VM_CLUSTER_NEW` no longer causes a replacement on import.

To create a CDB, add an entry to `databases_configuration` and reference its DB Home by configuration key or OCID. The DB Home can belong to the same stack or a separate stack.

### Updating from 1.1.0

Existing Exadata Database callers can upgrade to 1.3.1 while retaining their existing module configuration. For a version-only upgrade, keep the provider version from your lockfile and review the first plan for unexpected creation, replacement, or destruction of existing Exadata resources.

Exadata Database 1.1.0 accepted `custom_action_timeout_in_mins`, `is_custom_action_timeout_enabled`, `is_monthly_patching_enabled`, and `patching_mode` inside `default_maintenance_window`, but discarded them during input type conversion. Version 1.2.0 passes those declared values to OCI. If an unchanged 1.1.0 configuration already contains them, the upgrade plan can include an in-place maintenance-window update. Configurations that omit them do not receive new defaults.

The module does not manage later changes to DB Home software version or image. OCI provenance tags `Oracle-Tags.CreatedBy` and `Oracle-Tags.CreatedOn` are ignored; other defined tags and freeform tags remain managed. In the legacy inline CDB configuration, administration, backup TDE, and TDE wallet passwords are sensitive creation-time values.
- db_version
- database_software_image_id

For more details on this resource, please see OCI Terraform Documentation for [oci_database_db_home](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/database_db_home)


### <a name="databases">Databases</a>
- databases_configuration: OCI Container Database Configuration. This is a map of database configurations. 

Each Database Configuration object has the following attributes:
- database: Details for creating a database.
- Optional attribute `database.tde_wallet_password` passes the TDE wallet password for database creation or restore flows when OCI requires it. If omitted, the module passes null and does not default it from `database.admin_password`.
- db_home_id: The OCID or key of the Database Home.
- source: The source of the database: Use NONE for creating a new database. Use DB_BACKUP for creating a new database by restoring from a backup. Use DATAGUARD for creating a new STANDBY database for a Data Guard setup. The default is NONE.
- key_store_id: The OCID of the key store of Oracle Vault.
- db_version: A valid Oracle Database version. For a list of supported versions, use the ListDbVersions operation.
- kms_key_id: The OCID of the key container that is used as the master encryption key in database transparent data encryption (TDE) operations.
- kms_key_version_id: The OCID of the key container version that is used in database transparent data encryption (TDE) operations KMS Key can have multiple key versions. If none is specified, the current key version (latest) of the Key Id is used for the operation.
- database.db_backup_config.backup_destination_details.dbrs_policy_id: The Autonomous Recovery Service protection policy OCID, or a key in `recovery_service_dependency`.

`database.admin_password`, `database.backup_tde_password`, `database.source_tde_wallet_password`, and `database.tde_wallet_password` are sensitive creation-time values. `backup_tde_password` is used only for a `DB_BACKUP` restore and is not reapplied later.

The module does not manage later changes to `db_home_id`, `db_version`, or those creation-time credentials. Keeping `db_home_id` unchanged allows an out-of-place DB Home patch to remain in place. The OCI provenance tags `Oracle-Tags.CreatedBy` and `Oracle-Tags.CreatedOn` are ignored; other defined tags and freeform tags remain managed.

`source` selects the creation operation and is ignored after creation. The OCI provider cannot reconstruct it from a read, so a missing `source` in imported state no longer causes a replacement by itself. Other inputs still follow their OCI provider lifecycle rules. For example, adding a `backup_id` absent from the imported state can still require replacement. To adopt an existing CDB without requesting a restore or standby, use `source = "NONE"` and review the full import plan before applying.

With OCI provider 9.15.0, changing `kms_key_id`, `kms_key_version_id`, or `database.vault_id` of an existing CDB in Terraform plans a CDB replacement. If you need to rotate the key, use the OCI procedure for your database, update these inputs to the values OCI reports, and review a fresh plan. Stop if the plan proposes replacing the CDB. See [Known limitations](../RELEASE-NOTES.md#known-limitations).

OCI tag defaults can add tenancy-specific defined tags when a CDB is created. To manage one of those tags with Terraform, declare its key and value in `default_defined_tags` or `database.defined_tags`. Direct module callers that intentionally do not want Terraform to manage a particular tag can add its fully qualified key to the OCI provider's `ignore_defined_tags` setting:

```hcl
provider "oci" {
  # Authentication and region settings omitted.
  ignore_defined_tags = [
    "Default_Tags.AutoStop",
  ]
}
```

Do not ignore the complete `database.defined_tags` map: doing so would also hide changes to tags the customer expects Terraform to manage. OCI Landing Zones Orchestrator callers should keep tenancy tag defaults in the workload configuration; changing the Orchestrator provider-wide ignore list affects every resource that uses that provider.

For more details on this resource, please see OCI Terraform Documentation for [oci_database_database](https://docs.oracle.com/en-us/iaas/tools/terraform-provider-oci/7.20.0/docs/r/database_database.html)

### <a name="pluggable-databases">Pluggable Databases</a>
- pluggable_databases_configuration: OCI Pluggable Database Configuration. This is a map of PDB configurations.

Each PDB Configuration object has the following attributes:
- container_database_id: The OCID or key of the CDB.
- pdb_name: The name for the pluggable database (PDB). The name is unique in the context of a container database. The name must begin with an alphabetic character and can contain a maximum of thirty alphanumeric characters. Special characters are not permitted. The pluggable database name should not be same as the container database name.
- container_database_admin_password: The DB system administrator password of the Container Database.
- defined_tags: Defined tags for this resource. Each key is predefined and scoped to a namespace.
- freeform_tags: Free-form tags for this resource. Each tag is a simple key-value pair with no predefined name, type, or namespace.
- kms_key_version_id: OCID of the Master Encryption Key Version, if using Key Management Service (KMS) key rotation. 
- pdb_admin_password:  A strong password for PDB Admin. The password must be at least nine characters and contain at least two uppercase, two lowercase, two numbers, and two special characters. The special characters must be _, #, or -.
- pdb_creation_type_details: The Pluggable Database creation type. [See details](https://registry.terraform.io/providers/oracle/oci/latest/docs/resources/database_pluggable_database#pdb_creation_type_details-2)
- should_create_pdb_backup: Indicates whether to take Pluggable Database Backup after the operation.
- should_pdb_admin_account_be_locked: The locked mode of the pluggable database admin account. If false, the user needs to provide the PDB Admin Password to connect to it. If true, the pluggable database will be locked and user cannot login to it.
- tde_wallet_password: The existing TDE wallet password of the CDB.

`container_database_admin_password`, `pdb_admin_password`, and `tde_wallet_password` are sensitive creation-time values. OCI provenance tags are ignored; other defined tags and freeform tags remain managed. Changes to `container_database_id` remain visible in the Terraform plan.

`should_create_pdb_backup` and `should_pdb_admin_account_be_locked` apply when creating a PDB and are ignored after creation, including for imported PDBs. Changing them on an existing PDB does not take a backup or change the admin account lock status. `pdb_creation_type_details` also applies only at creation, including the clone passwords and their `*_secret_id` references. Rotating those Vault secrets, or importing a cloned PDB, does not replace the PDB.

### <a name="password-secrets">Password Secrets</a>

Every password consumed by the DB Home, CDB, and PDB resources has a matching `*_secret_id` attribute. A secret reference accepts either an OCI Vault secret OCID or a key from `secrets_dependency`. Store the password as nonempty UTF-8 text in the secret. The Common Database child module reads the `CURRENT` version, decodes the Base64 payload returned by OCI, and passes the password to the provider as a sensitive value.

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

## Outputs
The module keeps the raw resource outputs for direct module compatibility and also publishes `cloud_exadata_database_resources` for downstream dependency consumption. Raw DB Home, database, and pluggable database outputs are sensitive because they can include password-backed attributes. The `cloud_exadata_database_resources` output contains minimal maps for Exadata infrastructures, VM clusters, DB homes, databases, and pluggable databases.

The canonical Cloud Exadata Database dependency output is `cloud_exadata_database_resources`. The `cloud_exadata_database_dependency` output exposes the same minimal shape for Orchestrator dependency consumption. The shorter `exadata_database_resources` and `exadata_database_dependency` outputs are aliases for integrations that still read the shorter Exadata names instead of falling back to raw resource outputs.


## <a name="related">Related Documentation</a>
This repository is part of a broader collection of repositories containing modules that help customers deploy and manage various OCI resources:

- [Database modules in this repository](../README.md)
- [Identity & Access Management](https://github.com/oracle-quickstart/terraform-oci-cis-landing-zone-iam)
- [Networking](https://github.com/oracle-quickstart/terraform-oci-cis-landing-zone-networking)
- [Governance](https://github.com/oracle-quickstart/terraform-oci-cis-landing-zone-governance)
- [Security](https://github.com/oracle-quickstart/terraform-oci-cis-landing-zone-security)
- [Observability & Monitoring](https://github.com/oracle-quickstart/terraform-oci-cis-landing-zone-observability)
- [Secure Workloads](https://github.com/oracle-quickstart/terraform-oci-secure-workloads)

## <a name="contributing">Contributing</a>
See [CONTRIBUTING.md](../CONTRIBUTING.md).

## <a name="license">License</a>
Copyright (c) 2025, Oracle and/or its affiliates.

Licensed under the Universal Permissive License v 1.0 as shown at https://oss.oracle.com/licenses/upl.

See [LICENSE](../LICENSE.txt) for more details.

## <a name="known-issues">Known Issues</a>

OCI can reject a PDB create while its CDB is provisioning, or a DB Home create while another operation is updating the same VM Cluster. Check the work request in OCI and wait for the parent resource to return to `AVAILABLE` before planning the remaining changes.

If an apply is interrupted, first confirm that the original Terraform run has ended and check which operations completed in OCI. Generate a fresh plan with refresh enabled. If it proposes creating an object that already exists, or replacing or deleting a resource you intend to keep, stop and reconcile the discrepancy before applying.
